-- Branches: a church can belong to a main church. Every branch stays a
-- church of its own, with its own code, people, giving and events. The branch
-- asks with the main church's code and the main church's lead pastor accepts.
-- One level only: a branch has no branches.

ALTER TABLE public.churches
  ADD COLUMN IF NOT EXISTS parent_id UUID REFERENCES public.churches(id) ON DELETE SET NULL;
ALTER TABLE public.churches DROP CONSTRAINT IF EXISTS churches_not_own_parent;
ALTER TABLE public.churches ADD CONSTRAINT churches_not_own_parent CHECK (parent_id <> id);
CREATE INDEX IF NOT EXISTS churches_parent_idx ON public.churches (parent_id);

-- Waiting requests only; the row goes once it's answered.
CREATE TABLE IF NOT EXISTS public.church_branch_requests (
  church_id    UUID        PRIMARY KEY REFERENCES public.churches(id) ON DELETE CASCADE,
  parent_id    UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (parent_id <> church_id)
);
CREATE INDEX IF NOT EXISTS church_branch_requests_parent_idx
  ON public.church_branch_requests (parent_id);

ALTER TABLE public.church_branch_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.church_branch_requests FROM anon, authenticated;
GRANT SELECT ON public.church_branch_requests TO authenticated;

DROP POLICY IF EXISTS "Both churches' leaders see a request" ON public.church_branch_requests;
CREATE POLICY "Both churches' leaders see a request"
  ON public.church_branch_requests FOR SELECT TO authenticated
  USING (
    public.church_role(church_id) IN ('owner', 'preacher')
    OR public.church_role(parent_id) IN ('owner', 'preacher')
  );

-- Asks to become a branch of the church with this code.
CREATE OR REPLACE FUNCTION public.request_church_branch(p_church UUID, p_code TEXT)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_main UUID;
BEGIN
  IF public.church_role(p_church) IS DISTINCT FROM 'owner' THEN
    RAISE EXCEPTION 'not_owner';
  END IF;
  SELECT id INTO v_main FROM public.churches WHERE join_code = upper(trim(p_code));
  IF v_main IS NULL THEN
    RAISE EXCEPTION 'code_unknown';
  END IF;
  IF v_main = p_church THEN
    RAISE EXCEPTION 'own_code';
  END IF;
  -- Always in the same order, so two requests can't wait on each other.
  PERFORM 1 FROM public.churches WHERE id IN (p_church, v_main) ORDER BY id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.churches WHERE id = p_church AND parent_id IS NOT NULL) THEN
    RAISE EXCEPTION 'already_branch';
  END IF;
  IF EXISTS (SELECT 1 FROM public.churches WHERE parent_id = p_church) THEN
    RAISE EXCEPTION 'has_branches';
  END IF;
  IF EXISTS (SELECT 1 FROM public.churches WHERE id = v_main AND parent_id IS NOT NULL) THEN
    RAISE EXCEPTION 'main_is_branch';
  END IF;
  INSERT INTO public.church_branch_requests (church_id, parent_id)
  VALUES (p_church, v_main)
  ON CONFLICT (church_id) DO UPDATE
    SET parent_id = EXCLUDED.parent_id, requested_at = NOW();
END;
$$;

-- The main church's lead pastor accepts or turns down a request. p_main is
-- the church they were looking at, in case the request has moved elsewhere.
CREATE OR REPLACE FUNCTION public.answer_church_branch(
  p_church UUID, p_main UUID, p_accept BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF public.church_role(p_main) IS DISTINCT FROM 'owner' THEN
    RAISE EXCEPTION 'not_owner';
  END IF;
  PERFORM 1 FROM public.churches WHERE id IN (p_church, p_main) ORDER BY id FOR UPDATE;
  IF p_accept AND NOT public.church_has_plan(p_main) THEN
    RAISE EXCEPTION 'needs_plan';
  END IF;
  DELETE FROM public.church_branch_requests
    WHERE church_id = p_church AND parent_id = p_main;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'request_gone';
  END IF;
  IF p_accept THEN
    -- Either church may have changed since the request was made.
    IF EXISTS (SELECT 1 FROM public.churches WHERE id = p_main AND parent_id IS NOT NULL)
       OR EXISTS (SELECT 1 FROM public.churches WHERE parent_id = p_church)
       OR EXISTS (SELECT 1 FROM public.churches WHERE id = p_church AND parent_id IS NOT NULL)
    THEN
      RAISE EXCEPTION 'request_gone';
    END IF;
    UPDATE public.churches SET parent_id = p_main WHERE id = p_church;
  END IF;
END;
$$;

-- Takes back a request, or ends the link. Either lead pastor can.
CREATE OR REPLACE FUNCTION public.end_church_branch(p_church UUID)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_main UUID;
BEGIN
  SELECT parent_id INTO v_main FROM public.churches WHERE id = p_church FOR UPDATE;
  IF public.church_role(p_church) IS NOT DISTINCT FROM 'owner' THEN
    DELETE FROM public.church_branch_requests WHERE church_id = p_church;
  ELSIF v_main IS NULL OR public.church_role(v_main) IS DISTINCT FROM 'owner' THEN
    RAISE EXCEPTION 'not_owner';
  END IF;
  UPDATE public.churches SET parent_id = NULL WHERE id = p_church AND parent_id IS NOT NULL;
END;
$$;

-- One notice into Announcements at the main church and every branch. Returns
-- how many churches it reached.
CREATE OR REPLACE FUNCTION public.post_to_branches(p_church UUID, p_body TEXT)
RETURNS INTEGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  IF coalesce(public.church_role(p_church), '') NOT IN ('owner', 'preacher') THEN
    RAISE EXCEPTION 'not_leader';
  END IF;
  IF NOT public.church_has_plan(p_church) THEN
    RAISE EXCEPTION 'needs_plan';
  END IF;
  INSERT INTO public.church_messages (group_id, church_id, user_id, display_name, body)
  SELECT DISTINCT ON (g.church_id) g.id, g.church_id, auth.uid(),
    left(concat_ws(' · ',
      (SELECT nullif(trim(m.display_name), '') FROM public.church_members m
        WHERE m.church_id = p_church AND m.user_id = auth.uid()),
      main.name), 120),
    trim(p_body)
  FROM public.churches main
  JOIN public.churches c ON c.id = main.id OR c.parent_id = main.id
  JOIN public.church_groups g ON g.church_id = c.id AND g.kind = 'announcements'
  WHERE main.id = p_church
  ORDER BY g.church_id, g.sort, g.created_at;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.request_church_branch(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.answer_church_branch(UUID, UUID, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.end_church_branch(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.post_to_branches(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_church_branch(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.answer_church_branch(UUID, UUID, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.end_church_branch(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.post_to_branches(UUID, TEXT) TO authenticated;
