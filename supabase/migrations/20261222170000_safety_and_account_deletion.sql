-- Reporting and blocking for chat and clips, and what account deletion needs.

-- ── Reports ─────────────────────────────────────────────────────────────────
-- What was said is copied in when it's reported, so the report still makes
-- sense if the author deletes the original.
CREATE TABLE IF NOT EXISTS public.church_reports (
  id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  church_id     UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  kind          TEXT        NOT NULL CHECK (kind IN ('message', 'clip')),
  content_id    UUID        NOT NULL,
  reported_user UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  reported_name TEXT,
  excerpt       TEXT,
  reason        TEXT        NOT NULL
                            CHECK (reason IN ('abuse', 'sexual', 'violence', 'scam', 'other')),
  note          TEXT        CHECK (note IS NULL OR length(note) <= 500),
  reporter_id   UUID        REFERENCES auth.users(id) ON DELETE SET NULL,
  status        TEXT        NOT NULL DEFAULT 'open'
                            CHECK (status IN ('open', 'removed', 'kept')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (reporter_id, content_id)
);

CREATE INDEX IF NOT EXISTS church_reports_church_idx
  ON public.church_reports (church_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS church_reports_user_idx
  ON public.church_reports (reported_user);

ALTER TABLE public.church_reports ENABLE ROW LEVEL SECURITY;

-- Leaders never see who sent a report (reporter_id isn't granted), and the
-- only thing they can change is the outcome.
REVOKE ALL ON public.church_reports FROM anon, authenticated;
GRANT SELECT (id, church_id, kind, content_id, reported_user, reported_name,
              excerpt, reason, note, status, created_at)
  ON public.church_reports TO authenticated;
GRANT UPDATE (status) ON public.church_reports TO authenticated;

DROP POLICY IF EXISTS "Leaders read reports" ON public.church_reports;
DROP POLICY IF EXISTS "Leaders settle reports" ON public.church_reports;

-- A leader can't see or settle a report about themselves.
CREATE POLICY "Leaders read reports"
  ON public.church_reports FOR SELECT TO authenticated
  USING (
    public.church_role(church_id) IN ('owner', 'preacher')
    AND reported_user <> auth.uid()
  );

CREATE POLICY "Leaders settle reports"
  ON public.church_reports FOR UPDATE TO authenticated
  USING (
    public.church_role(church_id) IN ('owner', 'preacher')
    AND reported_user <> auth.uid()
  )
  WITH CHECK (
    public.church_role(church_id) IN ('owner', 'preacher')
    AND reported_user <> auth.uid()
  );

-- The only way in: the author and words come from the real post, never from
-- the person reporting it.
CREATE OR REPLACE FUNCTION public.report_content(
  p_kind TEXT, p_content UUID, p_reason TEXT, p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_church UUID;
  v_author UUID;
  v_name   TEXT;
  v_text   TEXT;
BEGIN
  IF p_kind = 'message' THEN
    SELECT church_id, user_id, display_name, body
      INTO v_church, v_author, v_name, v_text
      FROM public.church_messages WHERE id = p_content;
  ELSIF p_kind = 'clip' THEN
    SELECT church_id, posted_by, display_name, caption
      INTO v_church, v_author, v_name, v_text
      FROM public.church_clips WHERE id = p_content;
  END IF;

  IF v_church IS NULL OR public.church_role(v_church) IS NULL THEN
    RAISE EXCEPTION 'not_found';
  END IF;
  IF v_author = auth.uid() THEN
    RAISE EXCEPTION 'own_content';
  END IF;

  INSERT INTO public.church_reports
    (church_id, kind, content_id, reported_user, reported_name, excerpt,
     reason, note, reporter_id)
  VALUES
    (v_church, p_kind, p_content, v_author, v_name, v_text,
     p_reason, NULLIF(trim(p_note), ''), auth.uid())
  ON CONFLICT (reporter_id, content_id) DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION public.report_content(TEXT, UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_content(TEXT, UUID, TEXT, TEXT) TO authenticated;

-- ── Blocks ──────────────────────────────────────────────────────────────────
-- Private to the person blocking. The app hides the blocked person's posts.
CREATE TABLE IF NOT EXISTS public.user_blocks (
  blocker_id   UUID        NOT NULL DEFAULT auth.uid()
                           REFERENCES auth.users(id) ON DELETE CASCADE,
  blocked_id   UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT        CHECK (display_name IS NULL OR length(display_name) <= 120),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (blocker_id, blocked_id),
  CHECK (blocker_id <> blocked_id)
);

CREATE INDEX IF NOT EXISTS user_blocks_blocked_idx
  ON public.user_blocks (blocked_id);

ALTER TABLE public.user_blocks ENABLE ROW LEVEL SECURITY;

-- New tables here start with no access at all, so it has to be granted.
REVOKE ALL ON public.user_blocks FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.user_blocks TO authenticated;

DROP POLICY IF EXISTS "Users manage their own blocks" ON public.user_blocks;
CREATE POLICY "Users manage their own blocks"
  ON public.user_blocks FOR ALL TO authenticated
  USING (blocker_id = (SELECT auth.uid()))
  WITH CHECK (blocker_id = (SELECT auth.uid()));

-- ── Giving details outlive whoever last edited them ─────────────────────────
ALTER TABLE public.church_giving ALTER COLUMN updated_by DROP NOT NULL;
ALTER TABLE public.church_giving
  DROP CONSTRAINT IF EXISTS church_giving_updated_by_fkey;
ALTER TABLE public.church_giving
  ADD CONSTRAINT church_giving_updated_by_fkey
  FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL;

-- Clearing a deleted editor isn't an edit, so it keeps the old date.
CREATE OR REPLACE FUNCTION public.stamp_church_giving()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    NEW.updated_by := auth.uid();
    NEW.updated_at := NOW();
  END IF;
  RETURN NEW;
END;
$$;

-- ── Account deletion ────────────────────────────────────────────────────────
-- Called only by the delete-account Edge Function, just before it removes
-- the sign-in itself. In one transaction: hands over or deletes any church
-- the person leads, deletes their sermons and highlights (everything else
-- cascades from the account), and returns the video files to remove.
CREATE OR REPLACE FUNCTION public.prepare_account_deletion(
  p_user UUID, p_successor UUID DEFAULT NULL, p_delete_church BOOLEAN DEFAULT FALSE
)
RETURNS TEXT[]
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_church UUID;
  v_files  TEXT[];
  v_more   TEXT[];
BEGIN
  SELECT coalesce(array_agg(o.name), '{}') INTO v_files
  FROM storage.objects o
  WHERE o.bucket_id = 'church-clips' AND o.owner_id = p_user::text;

  FOR v_church IN
    SELECT c.id FROM public.churches c
    WHERE c.created_by = p_user
       OR EXISTS (
         SELECT 1 FROM public.church_members m
         WHERE m.church_id = c.id AND m.user_id = p_user AND m.role = 'owner'
       )
    FOR UPDATE
  LOOP
    IF p_successor IS NOT NULL AND p_successor <> p_user AND EXISTS (
      SELECT 1 FROM public.church_members
      WHERE church_id = v_church AND user_id = p_successor
    ) THEN
      UPDATE public.church_members SET role = 'owner'
        WHERE church_id = v_church AND user_id = p_successor;
      UPDATE public.church_members SET role = 'preacher'
        WHERE church_id = v_church AND user_id = p_user;
      UPDATE public.churches SET created_by = p_successor WHERE id = v_church;
    ELSIF NOT p_delete_church AND EXISTS (
      SELECT 1 FROM public.church_members
      WHERE church_id = v_church AND user_id <> p_user
    ) THEN
      -- Never take a church away from its people without being told to.
      RAISE EXCEPTION 'church_choice';
    ELSE
      SELECT coalesce(array_agg(o.name), '{}') INTO v_more
      FROM storage.objects o
      WHERE o.bucket_id = 'church-clips'
        AND public.clip_church(o.name) = v_church;
      v_files := v_files || v_more;
      DELETE FROM public.churches WHERE id = v_church;
    END IF;
  END LOOP;

  DELETE FROM public.highlights WHERE user_id = p_user;
  DELETE FROM public.sermons WHERE user_id = p_user;

  RETURN ARRAY(SELECT DISTINCT unnest(v_files));
END;
$$;

REVOKE ALL ON FUNCTION public.prepare_account_deletion(UUID, UUID, BOOLEAN)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.prepare_account_deletion(UUID, UUID, BOOLEAN)
  TO service_role;
