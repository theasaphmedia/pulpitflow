-- Churches, membership and account types.
-- A preacher sets up a church; members find it by name, city or its
-- six-letter code and join it. Everything later (listening mode, giving,
-- communities) hangs off church_members.

-- ── Account type on profiles ────────────────────────────────────────────────
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS account_type TEXT NOT NULL DEFAULT 'preacher'
  CHECK (account_type IN ('preacher', 'member'));

-- ── Join codes ──────────────────────────────────────────────────────────────
-- Six characters, no look-alikes (0/O, 1/I/L), easy to read out from a pulpit.
CREATE OR REPLACE FUNCTION public.new_church_code()
RETURNS TEXT
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  alphabet CONSTANT TEXT := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  code TEXT;
BEGIN
  LOOP
    code := '';
    FOR i IN 1..6 LOOP
      code := code || substr(alphabet, 1 + floor(random() * length(alphabet))::INT, 1);
    END LOOP;
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.churches WHERE join_code = code);
  END LOOP;
  RETURN code;
END;
$$;

-- ── churches ────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.churches (
  id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  name          TEXT        NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 120),
  join_code     TEXT        NOT NULL UNIQUE,
  city          TEXT,
  country       TEXT,
  denomination  TEXT,
  about         TEXT        CHECK (about IS NULL OR length(about) <= 1000),
  service_times TEXT        CHECK (service_times IS NULL OR length(service_times) <= 300),
  created_by    UUID        NOT NULL DEFAULT auth.uid()
                            REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.churches
  ALTER COLUMN join_code SET DEFAULT public.new_church_code();

CREATE INDEX IF NOT EXISTS churches_name_idx ON public.churches (lower(name));

-- ── church_members ──────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.church_members (
  church_id    UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  user_id      UUID        NOT NULL DEFAULT auth.uid()
                           REFERENCES auth.users(id) ON DELETE CASCADE,
  role         TEXT        NOT NULL DEFAULT 'member'
                           CHECK (role IN ('owner', 'preacher', 'media', 'member')),
  -- Copied at join time so the hub can list people without opening up
  -- the profiles table to other users.
  display_name TEXT        CHECK (display_name IS NULL OR length(display_name) <= 120),
  joined_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (church_id, user_id)
);

CREATE INDEX IF NOT EXISTS church_members_user_idx ON public.church_members (user_id);

-- ── Helpers (SECURITY DEFINER so policies don't recurse) ────────────────────
CREATE OR REPLACE FUNCTION public.church_role(p_church UUID)
RETURNS TEXT
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role FROM public.church_members
  WHERE church_id = p_church AND user_id = auth.uid();
$$;

-- Member count is shown on search results to people who haven't joined.
CREATE OR REPLACE FUNCTION public.church_member_count(p_church UUID)
RETURNS INTEGER
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT count(*)::INT FROM public.church_members WHERE church_id = p_church;
$$;

REVOKE ALL ON FUNCTION public.church_role(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.church_member_count(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.church_role(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.church_member_count(UUID) TO authenticated;

-- Whoever sets up a church becomes its owner.
CREATE OR REPLACE FUNCTION public.handle_new_church()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.church_members (church_id, user_id, role, display_name)
  VALUES (
    NEW.id,
    NEW.created_by,
    'owner',
    (SELECT full_name FROM public.profiles WHERE id = NEW.created_by)
  )
  ON CONFLICT (church_id, user_id) DO UPDATE SET role = 'owner';
  RETURN NEW;
END;
$$;

-- Runs only as a trigger; keep it off the public API.
REVOKE ALL ON FUNCTION public.handle_new_church() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_church_created ON public.churches;
CREATE TRIGGER on_church_created
  AFTER INSERT ON public.churches
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_church();

-- ── RLS: churches ───────────────────────────────────────────────────────────
ALTER TABLE public.churches ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Signed-in users can find churches" ON public.churches;
DROP POLICY IF EXISTS "Signed-in users can set up a church" ON public.churches;
DROP POLICY IF EXISTS "Owners and preachers can edit their church" ON public.churches;
DROP POLICY IF EXISTS "Owners can delete their church" ON public.churches;

CREATE POLICY "Signed-in users can find churches"
  ON public.churches FOR SELECT TO authenticated
  USING (true);

CREATE POLICY "Signed-in users can set up a church"
  ON public.churches FOR INSERT TO authenticated
  WITH CHECK (created_by = auth.uid());

CREATE POLICY "Owners and preachers can edit their church"
  ON public.churches FOR UPDATE TO authenticated
  USING (public.church_role(id) IN ('owner', 'preacher'))
  WITH CHECK (public.church_role(id) IN ('owner', 'preacher'));

CREATE POLICY "Owners can delete their church"
  ON public.churches FOR DELETE TO authenticated
  USING (public.church_role(id) = 'owner');

-- ── RLS: church_members ─────────────────────────────────────────────────────
ALTER TABLE public.church_members ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Members see their church's people" ON public.church_members;
DROP POLICY IF EXISTS "Users join a church as a member" ON public.church_members;
DROP POLICY IF EXISTS "Owners manage roles" ON public.church_members;
DROP POLICY IF EXISTS "Users leave, owners remove" ON public.church_members;

CREATE POLICY "Members see their church's people"
  ON public.church_members FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.church_role(church_id) IS NOT NULL);

-- Anyone signed in may join as a plain member; higher roles are granted
-- by the owner (UPDATE below) or the setup trigger.
CREATE POLICY "Users join a church as a member"
  ON public.church_members FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND role = 'member');

CREATE POLICY "Owners manage roles"
  ON public.church_members FOR UPDATE TO authenticated
  USING (public.church_role(church_id) = 'owner' AND user_id <> auth.uid())
  WITH CHECK (public.church_role(church_id) = 'owner' AND role <> 'owner');

CREATE POLICY "Users leave, owners remove"
  ON public.church_members FOR DELETE TO authenticated
  USING (
    (user_id = auth.uid() AND role <> 'owner')
    OR (public.church_role(church_id) = 'owner' AND user_id <> auth.uid())
  );
