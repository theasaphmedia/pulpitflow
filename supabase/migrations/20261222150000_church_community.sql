-- Communities and chat inside a church. Every church gets Announcements
-- (only the lead pastor and preachers post) and Church Family (everyone
-- talks). Leaders can add more groups. Only the church's own people can
-- read or write anything here.

CREATE TABLE IF NOT EXISTS public.church_groups (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  church_id   UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  name        TEXT        NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 60),
  about       TEXT        CHECK (about IS NULL OR length(about) <= 200),
  -- 'announcements': leaders post, everyone reads. 'open': everyone posts.
  kind        TEXT        NOT NULL DEFAULT 'open'
                          CHECK (kind IN ('announcements', 'open')),
  sort        INTEGER     NOT NULL DEFAULT 10,
  created_by  UUID        DEFAULT auth.uid()
                          REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS church_groups_church_idx
  ON public.church_groups (church_id, sort);

CREATE TABLE IF NOT EXISTS public.church_messages (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id     UUID        NOT NULL REFERENCES public.church_groups(id) ON DELETE CASCADE,
  church_id    UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  user_id      UUID        NOT NULL DEFAULT auth.uid()
                           REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT        CHECK (display_name IS NULL OR length(display_name) <= 120),
  body         TEXT        NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 2000),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS church_messages_group_idx
  ON public.church_messages (group_id, created_at DESC);

-- ── Starter groups for every church ─────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.create_starter_groups()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.church_groups (church_id, name, about, kind, sort, created_by)
  VALUES
    (NEW.id, 'Announcements', 'News and notices from the church leaders.',
     'announcements', 0, NEW.created_by),
    (NEW.id, 'Church Family', 'Everyone at ' || NEW.name || '. Say hello.',
     'open', 1, NEW.created_by);
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.create_starter_groups() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_church_created_groups ON public.churches;
CREATE TRIGGER on_church_created_groups
  AFTER INSERT ON public.churches
  FOR EACH ROW EXECUTE FUNCTION public.create_starter_groups();

-- Churches set up before this migration get the same two groups.
INSERT INTO public.church_groups (church_id, name, about, kind, sort, created_by)
SELECT c.id, 'Announcements', 'News and notices from the church leaders.',
       'announcements', 0, c.created_by
FROM public.churches c
WHERE NOT EXISTS (
  SELECT 1 FROM public.church_groups g
  WHERE g.church_id = c.id AND g.kind = 'announcements'
);

INSERT INTO public.church_groups (church_id, name, about, kind, sort, created_by)
SELECT c.id, 'Church Family', 'Everyone at ' || c.name || '. Say hello.',
       'open', 1, c.created_by
FROM public.churches c
WHERE NOT EXISTS (
  SELECT 1 FROM public.church_groups g
  WHERE g.church_id = c.id AND g.name = 'Church Family'
);

-- ── RLS: groups ─────────────────────────────────────────────────────────────
ALTER TABLE public.church_groups ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people see their groups" ON public.church_groups;
DROP POLICY IF EXISTS "Leaders add groups" ON public.church_groups;
DROP POLICY IF EXISTS "Leaders edit groups" ON public.church_groups;
DROP POLICY IF EXISTS "Leaders remove groups" ON public.church_groups;

CREATE POLICY "Church people see their groups"
  ON public.church_groups FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

CREATE POLICY "Leaders add groups"
  ON public.church_groups FOR INSERT TO authenticated
  WITH CHECK (public.church_role(church_id) IN ('owner', 'preacher'));

CREATE POLICY "Leaders edit groups"
  ON public.church_groups FOR UPDATE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'))
  WITH CHECK (public.church_role(church_id) IN ('owner', 'preacher'));

CREATE POLICY "Leaders remove groups"
  ON public.church_groups FOR DELETE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'));

-- ── RLS: messages ───────────────────────────────────────────────────────────
ALTER TABLE public.church_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people read messages" ON public.church_messages;
DROP POLICY IF EXISTS "Church people post where allowed" ON public.church_messages;
DROP POLICY IF EXISTS "Authors and leaders delete messages" ON public.church_messages;

CREATE POLICY "Church people read messages"
  ON public.church_messages FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

-- The group must belong to the same church, and announcements take a leader.
CREATE POLICY "Church people post where allowed"
  ON public.church_messages FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND public.church_role(church_id) IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.church_groups g
      WHERE g.id = group_id
        AND g.church_id = church_messages.church_id
        AND (
          g.kind = 'open'
          OR public.church_role(g.church_id) IN ('owner', 'preacher')
        )
    )
  );

CREATE POLICY "Authors and leaders delete messages"
  ON public.church_messages FOR DELETE TO authenticated
  USING (
    user_id = auth.uid()
    OR public.church_role(church_id) IN ('owner', 'preacher')
  );

-- New messages reach open chats straight away.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'church_messages'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.church_messages;
  END IF;
END $$;
