-- Church verification, so nobody can pass themselves off as a church.
-- A lead pastor asks and leaves contact details; a PulpitFlow reviewer checks
-- them and decides. Nobody can set the badge from the app: verified_at is
-- never granted, and only decide_church_verification writes it.

ALTER TABLE public.churches
  ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ;

-- A tick typed into the name would look like the badge.
ALTER TABLE public.churches DROP CONSTRAINT IF EXISTS churches_name_no_tick;
ALTER TABLE public.churches ADD CONSTRAINT churches_name_no_tick
  CHECK (name !~ '[✓✔☑✅🗸🗹]');

-- ── Reviewers ───────────────────────────────────────────────────────────────
-- Filled in by hand in the database. The app can only ask "am I one?".
CREATE TABLE IF NOT EXISTS public.app_reviewers (
  user_id  UUID        PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  added_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.app_reviewers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_reviewers FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.is_app_reviewer()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.app_reviewers WHERE user_id = auth.uid()
  );
$$;

-- ── Requests ────────────────────────────────────────────────────────────────
-- One per church, holding the latest request and its answer. It goes with the
-- account that sent it, because the name and number are that person's.
CREATE TABLE IF NOT EXISTS public.church_verifications (
  church_id    UUID        PRIMARY KEY REFERENCES public.churches(id) ON DELETE CASCADE,
  -- 'changed': the church was verified, then changed its name or place.
  status       TEXT        NOT NULL DEFAULT 'pending'
                           CHECK (status IN ('pending', 'approved', 'declined', 'changed')),
  -- Goes up whenever there is something new to check, so an answer can't
  -- land on details the reviewer never saw.
  version      INTEGER     NOT NULL DEFAULT 1,
  contact_name TEXT        NOT NULL CHECK (length(trim(contact_name)) BETWEEN 2 AND 120),
  phone        TEXT        NOT NULL CHECK (phone ~ '^[0-9+() -]{6,24}$'),
  link         TEXT        CHECK (link IS NULL OR (link ~* '^https?://[^\s]+$' AND length(link) <= 300)),
  note         TEXT        CHECK (note IS NULL OR length(note) <= 600),
  reason       TEXT        CHECK (reason IS NULL OR length(reason) <= 400),
  requested_by UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  decided_by   UUID        REFERENCES auth.users(id) ON DELETE SET NULL,
  decided_at   TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS church_verifications_requester_idx
  ON public.church_verifications (requested_by);
CREATE INDEX IF NOT EXISTS church_verifications_decider_idx
  ON public.church_verifications (decided_by);

ALTER TABLE public.church_verifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.church_verifications FROM anon, authenticated;
GRANT SELECT (church_id, status, contact_name, phone, link, note, reason, requested_at)
  ON public.church_verifications TO authenticated;

DROP POLICY IF EXISTS "Lead pastors see their request" ON public.church_verifications;
CREATE POLICY "Lead pastors see their request"
  ON public.church_verifications FOR SELECT TO authenticated
  USING (public.church_role(church_id) = 'owner');

-- Sends a request, or changes one that hasn't been answered yet.
CREATE OR REPLACE FUNCTION public.request_church_verification(
  p_church UUID, p_contact TEXT, p_phone TEXT,
  p_link TEXT DEFAULT NULL, p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_verified TIMESTAMPTZ;
BEGIN
  IF public.church_role(p_church) IS DISTINCT FROM 'owner' THEN
    RAISE EXCEPTION 'not_owner';
  END IF;
  SELECT verified_at INTO v_verified FROM public.churches
  WHERE id = p_church FOR UPDATE;
  IF v_verified IS NOT NULL THEN
    RAISE EXCEPTION 'already_verified';
  END IF;
  INSERT INTO public.church_verifications AS v
    (church_id, contact_name, phone, link, note, requested_by)
  VALUES
    (p_church, trim(p_contact), trim(p_phone), nullif(trim(p_link), ''),
     nullif(trim(p_note), ''), auth.uid())
  ON CONFLICT (church_id) DO UPDATE SET
    status = 'pending', version = v.version + 1,
    contact_name = EXCLUDED.contact_name, phone = EXCLUDED.phone,
    link = EXCLUDED.link, note = EXCLUDED.note, reason = NULL,
    requested_by = EXCLUDED.requested_by, requested_at = NOW(),
    decided_by = NULL, decided_at = NULL;
END;
$$;

-- ── A new name or place needs a new check ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.recheck_church_identity()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- Capitals and spacing aren't a new name.
  IF lower(regexp_replace(trim(concat_ws('|', NEW.name, coalesce(NEW.city, ''), coalesce(NEW.country, ''))), '\s+', ' ', 'g'))
   = lower(regexp_replace(trim(concat_ws('|', OLD.name, coalesce(OLD.city, ''), coalesce(OLD.country, ''))), '\s+', ' ', 'g'))
  THEN
    RETURN NEW;
  END IF;
  NEW.verified_at := NULL;
  UPDATE public.church_verifications SET
    status = CASE WHEN status = 'approved' THEN 'changed' ELSE status END,
    version = version + 1
  WHERE church_id = NEW.id;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_church_identity_change ON public.churches;
CREATE TRIGGER on_church_identity_change
  BEFORE UPDATE OF name, city, country ON public.churches
  FOR EACH ROW EXECUTE FUNCTION public.recheck_church_identity();

-- ── Reviewing ───────────────────────────────────────────────────────────────
-- Requests waiting (oldest first), then churches with the badge. namesakes
-- counts other churches with the same name: a reason to look twice.
CREATE OR REPLACE FUNCTION public.church_review_list()
RETURNS TABLE (
  church_id UUID, name TEXT, city TEXT, country TEXT, denomination TEXT,
  members INTEGER, created_at TIMESTAMPTZ, verified_at TIMESTAMPTZ,
  namesakes INTEGER, version INTEGER, contact_name TEXT, phone TEXT,
  link TEXT, note TEXT, requested_at TIMESTAMPTZ
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.id, c.name, c.city, c.country, c.denomination,
    (SELECT count(*)::INT FROM public.church_members m WHERE m.church_id = c.id),
    c.created_at, c.verified_at,
    (SELECT count(*)::INT FROM public.churches o
      WHERE o.id <> c.id AND lower(trim(o.name)) = lower(trim(c.name))),
    coalesce(v.version, 0), v.contact_name, v.phone, v.link, v.note, v.requested_at
  FROM public.churches c
  LEFT JOIN public.church_verifications v ON v.church_id = c.id
  WHERE public.is_app_reviewer()
    AND (v.status = 'pending' OR c.verified_at IS NOT NULL)
  ORDER BY (c.verified_at IS NOT NULL), v.requested_at, c.name
  LIMIT 200;
$$;

-- Approves or declines a request, or takes a badge back. p_version is the one
-- the reviewer was looking at.
CREATE OR REPLACE FUNCTION public.decide_church_verification(
  p_church UUID, p_version INTEGER, p_approve BOOLEAN, p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_verified TIMESTAMPTZ;
  v_status   TEXT;
  v_version  INTEGER;
BEGIN
  IF NOT public.is_app_reviewer() THEN
    RAISE EXCEPTION 'not_reviewer';
  END IF;
  SELECT verified_at INTO v_verified FROM public.churches
  WHERE id = p_church FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'church_missing';
  END IF;
  SELECT status, version INTO v_status, v_version
  FROM public.church_verifications WHERE church_id = p_church FOR UPDATE;
  IF coalesce(v_version, 0) IS DISTINCT FROM p_version
     OR (v_status IS DISTINCT FROM 'pending' AND (v_verified IS NULL OR p_approve))
  THEN
    RAISE EXCEPTION 'request_changed';
  END IF;
  IF p_approve IS NULL OR (NOT p_approve AND nullif(trim(p_reason), '') IS NULL) THEN
    RAISE EXCEPTION 'reason_needed';
  END IF;

  UPDATE public.churches
    SET verified_at = CASE WHEN p_approve THEN NOW() END
    WHERE id = p_church;
  UPDATE public.church_verifications SET
    status = CASE WHEN p_approve THEN 'approved' ELSE 'declined' END,
    reason = CASE WHEN p_approve THEN NULL ELSE trim(p_reason) END,
    version = version + 1, decided_by = auth.uid(), decided_at = NOW()
  WHERE church_id = p_church;
END;
$$;

REVOKE ALL ON FUNCTION public.recheck_church_identity() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.is_app_reviewer() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.request_church_verification(UUID, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.church_review_list() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.decide_church_verification(UUID, INTEGER, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_app_reviewer() TO authenticated;
GRANT EXECUTE ON FUNCTION public.request_church_verification(UUID, TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.church_review_list() TO authenticated;
GRANT EXECUTE ON FUNCTION public.decide_church_verification(UUID, INTEGER, BOOLEAN, TEXT) TO authenticated;
