-- Reading plans a pastor makes from a sermon (or from scratch) for the
-- church. Each day holds passages and a short thought. Progress is private
-- to the reader: leaders only ever see how many people are reading.

CREATE TABLE IF NOT EXISTS public.church_plans (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  church_id   UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  title       TEXT        NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 100),
  intro       TEXT        CHECK (intro IS NULL OR length(intro) <= 600),
  author_name TEXT        CHECK (author_name IS NULL OR length(author_name) <= 120),
  -- [{"title": "...", "passages": ["Romans 8:1-4"], "thought": "..."}]
  days        JSONB       NOT NULL
                          CHECK (CASE WHEN jsonb_typeof(days) = 'array'
                                 THEN jsonb_array_length(days) BETWEEN 1 AND 31
                                 ELSE FALSE END)
                          CHECK (length(days::text) <= 80000),
  -- The plan stays with the church if its author's account goes.
  created_by  UUID        DEFAULT auth.uid()
                          REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (id, church_id)
);

CREATE INDEX IF NOT EXISTS church_plans_church_idx
  ON public.church_plans (church_id, created_at DESC);
CREATE INDEX IF NOT EXISTS church_plans_author_idx
  ON public.church_plans (created_by);

-- One row per finished day. Leaving the church clears a person's rows.
CREATE TABLE IF NOT EXISTS public.church_plan_progress (
  plan_id   UUID        NOT NULL,
  church_id UUID        NOT NULL,
  user_id   UUID        NOT NULL DEFAULT auth.uid(),
  day       INTEGER     NOT NULL CHECK (day BETWEEN 1 AND 31),
  done_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (plan_id, user_id, day),
  FOREIGN KEY (plan_id, church_id)
    REFERENCES public.church_plans (id, church_id) ON DELETE CASCADE,
  FOREIGN KEY (church_id, user_id)
    REFERENCES public.church_members (church_id, user_id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS church_plan_progress_member_idx
  ON public.church_plan_progress (church_id, user_id);

-- ── Who can do what ─────────────────────────────────────────────────────────
ALTER TABLE public.church_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.church_plan_progress ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people read plans" ON public.church_plans;
DROP POLICY IF EXISTS "Leaders add plans" ON public.church_plans;
DROP POLICY IF EXISTS "Leaders edit plans" ON public.church_plans;
DROP POLICY IF EXISTS "Leaders remove plans" ON public.church_plans;
DROP POLICY IF EXISTS "Readers see their own progress" ON public.church_plan_progress;
DROP POLICY IF EXISTS "Readers mark days" ON public.church_plan_progress;
DROP POLICY IF EXISTS "Readers unmark days" ON public.church_plan_progress;

CREATE POLICY "Church people read plans"
  ON public.church_plans FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

CREATE POLICY "Leaders add plans"
  ON public.church_plans FOR INSERT TO authenticated
  WITH CHECK (
    created_by = auth.uid()
    AND public.church_role(church_id) IN ('owner', 'preacher')
  );

CREATE POLICY "Leaders edit plans"
  ON public.church_plans FOR UPDATE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'))
  WITH CHECK (public.church_role(church_id) IN ('owner', 'preacher'));

CREATE POLICY "Leaders remove plans"
  ON public.church_plans FOR DELETE TO authenticated
  USING (public.church_role(church_id) IN ('owner', 'preacher'));

CREATE POLICY "Readers see their own progress"
  ON public.church_plan_progress FOR SELECT TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY "Readers mark days"
  ON public.church_plan_progress FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid() AND public.church_role(church_id) IS NOT NULL
  );

CREATE POLICY "Readers unmark days"
  ON public.church_plan_progress FOR DELETE TO authenticated
  USING (user_id = auth.uid());

REVOKE ALL ON public.church_plans FROM anon, authenticated;
REVOKE ALL ON public.church_plan_progress FROM anon, authenticated;
GRANT SELECT, DELETE ON public.church_plans TO authenticated;
GRANT INSERT (church_id, title, intro, author_name, days)
  ON public.church_plans TO authenticated;
GRANT UPDATE (title, intro, days) ON public.church_plans TO authenticated;
GRANT SELECT, DELETE ON public.church_plan_progress TO authenticated;
GRANT INSERT (plan_id, church_id, day)
  ON public.church_plan_progress TO authenticated;

-- How many people have started each plan: a number, never names.
CREATE OR REPLACE FUNCTION public.church_plan_readers(p_church UUID)
RETURNS TABLE (plan_id UUID, readers INTEGER)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.plan_id, count(DISTINCT p.user_id)::INT
  FROM public.church_plan_progress p
  WHERE p.church_id = p_church
    AND public.church_role(p_church) IN ('owner', 'preacher')
  GROUP BY p.plan_id;
$$;

REVOKE ALL ON FUNCTION public.church_plan_readers(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.church_plan_readers(UUID) TO authenticated;
