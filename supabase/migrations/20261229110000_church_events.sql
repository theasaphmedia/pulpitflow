-- Church events and who is coming. People give a name and phone number so
-- the church can follow up; only that church's lead pastor and preachers
-- can read them. No tickets and no money.

CREATE TABLE IF NOT EXISTS public.church_events (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  church_id    UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  title        TEXT        NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 100),
  starts_at    TIMESTAMPTZ NOT NULL,
  place        TEXT        CHECK (place IS NULL OR length(place) <= 200),
  about        TEXT        CHECK (about IS NULL OR length(about) <= 1000),
  registration BOOLEAN     NOT NULL DEFAULT TRUE,
  -- NULL means there is no limit.
  capacity     INTEGER     CHECK (capacity IS NULL OR capacity BETWEEN 1 AND 100000),
  created_by   UUID        DEFAULT auth.uid()
                           REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (id, church_id)
);

CREATE INDEX IF NOT EXISTS church_events_church_idx
  ON public.church_events (church_id, starts_at);
CREATE INDEX IF NOT EXISTS church_events_author_idx
  ON public.church_events (created_by);

-- Leaving the church removes a person's name and number from its events.
CREATE TABLE IF NOT EXISTS public.church_event_people (
  event_id   UUID        NOT NULL,
  church_id  UUID        NOT NULL,
  user_id    UUID        NOT NULL,
  name       TEXT        NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 120),
  phone      TEXT        NOT NULL CHECK (phone ~ '^[0-9+() -]{6,24}$'),
  party      INTEGER     NOT NULL DEFAULT 1 CHECK (party BETWEEN 1 AND 10),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (event_id, user_id),
  FOREIGN KEY (event_id, church_id)
    REFERENCES public.church_events (id, church_id) ON DELETE CASCADE,
  FOREIGN KEY (church_id, user_id)
    REFERENCES public.church_members (church_id, user_id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS church_event_people_member_idx
  ON public.church_event_people (church_id, user_id);

-- ── Who can do what ─────────────────────────────────────────────────────────
ALTER TABLE public.church_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.church_event_people ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people see events" ON public.church_events;
DROP POLICY IF EXISTS "Leaders add events" ON public.church_events;
DROP POLICY IF EXISTS "Leaders edit events" ON public.church_events;
DROP POLICY IF EXISTS "Leaders remove events" ON public.church_events;
DROP POLICY IF EXISTS "People see their place, leaders see everyone" ON public.church_event_people;
DROP POLICY IF EXISTS "People give up their place" ON public.church_event_people;

CREATE POLICY "Church people see events"
  ON public.church_events FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

CREATE POLICY "Leaders add events"
  ON public.church_events FOR INSERT TO authenticated
  WITH CHECK (
    created_by = auth.uid()
    AND public.church_role(church_id) IN ('owner', 'preacher')
  );

CREATE POLICY "Leaders edit events"
  ON public.church_events FOR UPDATE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'))
  WITH CHECK (public.church_role(church_id) IN ('owner', 'preacher'));

CREATE POLICY "Leaders remove events"
  ON public.church_events FOR DELETE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'));

CREATE POLICY "People see their place, leaders see everyone"
  ON public.church_event_people FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR public.church_role(church_id) IN ('owner', 'preacher')
  );

CREATE POLICY "People give up their place"
  ON public.church_event_people FOR DELETE TO authenticated
  USING (user_id = auth.uid());

REVOKE ALL ON public.church_events FROM anon, authenticated;
REVOKE ALL ON public.church_event_people FROM anon, authenticated;
GRANT SELECT, DELETE ON public.church_events TO authenticated;
GRANT INSERT (church_id, title, starts_at, place, about, registration, capacity)
  ON public.church_events TO authenticated;
GRANT UPDATE (title, starts_at, place, about, registration, capacity)
  ON public.church_events TO authenticated;
-- No INSERT: places are taken through join_church_event, which counts them.
GRANT SELECT, DELETE ON public.church_event_people TO authenticated;

-- Takes a place, or changes one already taken. The event row is locked, so
-- two people can't both get the last seat.
CREATE OR REPLACE FUNCTION public.join_church_event(
  p_event UUID, p_name TEXT, p_phone TEXT, p_party INTEGER DEFAULT 1
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_event public.church_events%ROWTYPE;
  v_taken INTEGER;
BEGIN
  SELECT * INTO v_event FROM public.church_events
  WHERE id = p_event FOR UPDATE;
  IF NOT FOUND OR public.church_role(v_event.church_id) IS NULL THEN
    RAISE EXCEPTION 'event_missing';
  END IF;
  IF NOT v_event.registration OR v_event.starts_at < NOW() THEN
    RAISE EXCEPTION 'event_closed';
  END IF;
  IF v_event.capacity IS NOT NULL THEN
    SELECT coalesce(sum(party), 0) INTO v_taken
    FROM public.church_event_people
    WHERE event_id = p_event AND user_id <> auth.uid();
    IF v_taken + p_party > v_event.capacity THEN
      RAISE EXCEPTION 'event_full';
    END IF;
  END IF;
  INSERT INTO public.church_event_people (event_id, church_id, user_id, name, phone, party)
  VALUES (p_event, v_event.church_id, auth.uid(), trim(p_name), trim(p_phone), p_party)
  ON CONFLICT (event_id, user_id) DO UPDATE
    SET name = EXCLUDED.name, phone = EXCLUDED.phone, party = EXCLUDED.party;
END;
$$;

REVOKE ALL ON FUNCTION public.join_church_event(UUID, TEXT, TEXT, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.join_church_event(UUID, TEXT, TEXT, INTEGER) TO authenticated;

-- How many places are taken, without saying by whom.
CREATE OR REPLACE FUNCTION public.church_event_places(p_church UUID)
RETURNS TABLE (event_id UUID, taken INTEGER)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.event_id, sum(p.party)::INT
  FROM public.church_event_people p
  WHERE p.church_id = p_church AND public.church_role(p_church) IS NOT NULL
  GROUP BY p.event_id;
$$;

REVOKE ALL ON FUNCTION public.church_event_places(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.church_event_places(UUID) TO authenticated;
