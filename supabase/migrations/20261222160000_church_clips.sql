-- Short videos ("clips"): sermon moments, testimonies and notices that a
-- church's lead pastor, preachers and media team post for its members.
-- Files live in a private storage bucket under <church_id>/; the app plays
-- them through short-lived signed links, so only the church's own people
-- can watch.

CREATE TABLE IF NOT EXISTS public.church_clips (
  id               UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  church_id        UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  posted_by        UUID        NOT NULL DEFAULT auth.uid()
                               REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name     TEXT        CHECK (display_name IS NULL OR length(display_name) <= 120),
  caption          TEXT        CHECK (caption IS NULL OR length(caption) <= 300),
  scripture_ref    TEXT        CHECK (scripture_ref IS NULL OR length(scripture_ref) <= 60),
  video_path       TEXT        NOT NULL UNIQUE CHECK (length(video_path) <= 200),
  duration_seconds INTEGER     NOT NULL CHECK (duration_seconds BETWEEN 1 AND 180),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  -- The file must sit in this church's folder.
  CHECK (video_path LIKE church_id::text || '/%')
);

CREATE INDEX IF NOT EXISTS church_clips_church_idx
  ON public.church_clips (church_id, created_at DESC);

ALTER TABLE public.church_clips ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people watch clips" ON public.church_clips;
DROP POLICY IF EXISTS "Leaders and media post clips" ON public.church_clips;
DROP POLICY IF EXISTS "Posters and leaders remove clips" ON public.church_clips;

CREATE POLICY "Church people watch clips"
  ON public.church_clips FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

CREATE POLICY "Leaders and media post clips"
  ON public.church_clips FOR INSERT TO authenticated
  WITH CHECK (
    posted_by = auth.uid()
    AND public.church_role(church_id) IN ('owner', 'preacher', 'media')
  );

CREATE POLICY "Posters and leaders remove clips"
  ON public.church_clips FOR DELETE TO authenticated
  USING (
    posted_by = auth.uid()
    OR public.church_role(church_id) IN ('owner', 'preacher')
  );

-- ── Storage ─────────────────────────────────────────────────────────────────
-- 50 MB per file (the free plan's upload limit), video types only.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'church-clips', 'church-clips', false, 52428800,
  ARRAY['video/mp4', 'video/quicktime', 'video/webm', 'video/3gpp']
)
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- The church a clip file belongs to, from its "<church_id>/..." path, or
-- NULL when the folder isn't a church id (CASE keeps the cast safe).
CREATE OR REPLACE FUNCTION public.clip_church(object_name TEXT)
RETURNS UUID
LANGUAGE sql IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN split_part(object_name, '/', 1)
         ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    THEN split_part(object_name, '/', 1)::uuid
  END;
$$;

DROP POLICY IF EXISTS "Church people watch clip files" ON storage.objects;
DROP POLICY IF EXISTS "Leaders and media upload clip files" ON storage.objects;
DROP POLICY IF EXISTS "Leaders and media remove clip files" ON storage.objects;

CREATE POLICY "Church people watch clip files"
  ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'church-clips'
    AND public.church_role(public.clip_church(name)) IS NOT NULL
  );

CREATE POLICY "Leaders and media upload clip files"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'church-clips'
    AND public.church_role(public.clip_church(name)) IN ('owner', 'preacher', 'media')
  );

CREATE POLICY "Leaders and media remove clip files"
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'church-clips'
    AND (
      owner_id = auth.uid()::text
      OR public.church_role(public.clip_church(name)) IN ('owner', 'preacher')
    )
  );
