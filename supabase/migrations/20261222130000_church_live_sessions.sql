-- Listening mode: while a preacher is live, their church can follow along.
-- One row per church, present only while a sermon is being preached. It
-- carries the projection session code so members' phones join the same
-- Realtime broadcast the projector uses, without typing anything.

CREATE TABLE IF NOT EXISTS public.church_live_sessions (
  church_id     UUID        PRIMARY KEY
                            REFERENCES public.churches(id) ON DELETE CASCADE,
  code          TEXT        NOT NULL CHECK (code ~ '^[A-Z0-9]{6}$'),
  sermon_title  TEXT        CHECK (sermon_title IS NULL OR length(sermon_title) <= 200),
  series_name   TEXT        CHECK (series_name IS NULL OR length(series_name) <= 200),
  started_by    UUID        NOT NULL DEFAULT auth.uid()
                            REFERENCES auth.users(id) ON DELETE CASCADE,
  started_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.church_live_sessions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people see their live sermon" ON public.church_live_sessions;
DROP POLICY IF EXISTS "Preachers go live" ON public.church_live_sessions;
DROP POLICY IF EXISTS "Preachers update their live sermon" ON public.church_live_sessions;
DROP POLICY IF EXISTS "Preachers end their live sermon" ON public.church_live_sessions;

CREATE POLICY "Church people see their live sermon"
  ON public.church_live_sessions FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

CREATE POLICY "Preachers go live"
  ON public.church_live_sessions FOR INSERT TO authenticated
  WITH CHECK (
    started_by = auth.uid()
    AND public.church_role(church_id) IN ('owner', 'preacher')
  );

CREATE POLICY "Preachers update their live sermon"
  ON public.church_live_sessions FOR UPDATE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'))
  WITH CHECK (
    started_by = auth.uid()
    AND public.church_role(church_id) IN ('owner', 'preacher')
  );

CREATE POLICY "Preachers end their live sermon"
  ON public.church_live_sessions FOR DELETE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'));

-- Members' phones learn the moment a sermon starts or ends.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'church_live_sessions'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.church_live_sessions;
  END IF;
END $$;
