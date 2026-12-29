-- What a church pays for: live listening, events, plans, clips, branches and
-- the media desk. Sermon writing, the Bible, preaching and everything members
-- do stay free. Payment happens outside the app with our payments partner;
-- this only records until when a church's plan runs.

-- ── Settings the PulpitFlow team can change without an app update ───────────
CREATE TABLE IF NOT EXISTS public.plan_settings (
  id           BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (id),
  trial_days   INTEGER NOT NULL DEFAULT 30 CHECK (trial_days BETWEEN 0 AND 365),
  -- Days everything keeps working after a plan ends, so it never stops on
  -- a Sunday morning.
  grace_days   INTEGER NOT NULL DEFAULT 7 CHECK (grace_days BETWEEN 0 AND 60),
  price        TEXT    CHECK (price IS NULL OR length(price) <= 80),
  checkout_url TEXT    CHECK (checkout_url IS NULL
                              OR (checkout_url ~* '^https://[^\s]+$' AND length(checkout_url) <= 300))
);
INSERT INTO public.plan_settings (id) VALUES (TRUE) ON CONFLICT DO NOTHING;

ALTER TABLE public.plan_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.plan_settings FROM anon, authenticated;
GRANT SELECT ON public.plan_settings TO authenticated;
GRANT UPDATE (trial_days, grace_days, price, checkout_url) ON public.plan_settings TO authenticated;

DROP POLICY IF EXISTS "Signed-in people read plan settings" ON public.plan_settings;
DROP POLICY IF EXISTS "The team changes plan settings" ON public.plan_settings;
CREATE POLICY "Signed-in people read plan settings"
  ON public.plan_settings FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY "The team changes plan settings"
  ON public.plan_settings FOR UPDATE TO authenticated
  USING ((SELECT public.is_app_reviewer()))
  WITH CHECK ((SELECT public.is_app_reviewer()));

-- ── One row per church ──────────────────────────────────────────────────────
-- No access from the app at all: it asks through the functions below.
CREATE TABLE IF NOT EXISTS public.church_subscriptions (
  church_id     UUID        PRIMARY KEY REFERENCES public.churches(id) ON DELETE CASCADE,
  trial_ends_at TIMESTAMPTZ NOT NULL,
  paid_until    TIMESTAMPTZ,
  updated_by    UUID        REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS church_subscriptions_updater_idx
  ON public.church_subscriptions (updated_by);
ALTER TABLE public.church_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.church_subscriptions FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.start_church_trial()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.church_subscriptions (church_id, trial_ends_at)
  SELECT NEW.id, NOW() + make_interval(days => s.trial_days)
  FROM public.plan_settings s
  ON CONFLICT DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_church_created_trial ON public.churches;
CREATE TRIGGER on_church_created_trial
  AFTER INSERT ON public.churches
  FOR EACH ROW EXECUTE FUNCTION public.start_church_trial();

-- Churches already here get a full trial from today.
INSERT INTO public.church_subscriptions (church_id, trial_ends_at)
SELECT c.id, NOW() + make_interval(days => s.trial_days)
FROM public.churches c CROSS JOIN public.plan_settings s
ON CONFLICT DO NOTHING;

-- ── Asking ──────────────────────────────────────────────────────────────────
-- Nothing switches off until there's a payment page: a church can't be locked
-- out with no way to renew.
CREATE OR REPLACE FUNCTION public.church_has_plan(p_church UUID)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.church_subscriptions c CROSS JOIN public.plan_settings s
    WHERE c.church_id = p_church
      AND (s.checkout_url IS NULL
           OR greatest(c.trial_ends_at, c.paid_until)
              + make_interval(days => s.grace_days) > NOW())
  );
$$;

-- The team sees whether it's on; only leaders see the dates.
CREATE OR REPLACE FUNCTION public.church_plan(p_church UUID)
RETURNS TABLE (active BOOLEAN, trial_ends_at TIMESTAMPTZ, paid_until TIMESTAMPTZ)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.church_has_plan(p_church),
    CASE WHEN r.role IN ('owner', 'preacher') THEN c.trial_ends_at END,
    CASE WHEN r.role IN ('owner', 'preacher') THEN c.paid_until END
  FROM public.church_subscriptions c
  CROSS JOIN (SELECT public.church_role(p_church) AS role) r
  WHERE c.church_id = p_church AND r.role IS NOT NULL;
$$;

-- ── The PulpitFlow team ─────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.church_plan_list()
RETURNS TABLE (
  church_id UUID, name TEXT, city TEXT, country TEXT, members INTEGER,
  trial_ends_at TIMESTAMPTZ, paid_until TIMESTAMPTZ
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.id, c.name, c.city, c.country,
    (SELECT count(*)::INT FROM public.church_members m WHERE m.church_id = c.id),
    s.trial_ends_at, s.paid_until
  FROM public.churches c
  JOIN public.church_subscriptions s ON s.church_id = c.id
  WHERE public.is_app_reviewer()
  ORDER BY greatest(s.trial_ends_at, s.paid_until), c.name
  LIMIT 500;
$$;

-- Records a payment, or takes it back with NULL.
CREATE OR REPLACE FUNCTION public.set_church_plan(p_church UUID, p_paid_until TIMESTAMPTZ)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.is_app_reviewer() THEN
    RAISE EXCEPTION 'not_reviewer';
  END IF;
  UPDATE public.church_subscriptions
    SET paid_until = p_paid_until, updated_by = auth.uid(), updated_at = NOW()
    WHERE church_id = p_church;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'church_missing';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.start_church_trial() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.church_has_plan(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.church_plan(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.church_plan_list() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_church_plan(UUID, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.church_has_plan(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.church_plan(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.church_plan_list() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_church_plan(UUID, TIMESTAMPTZ) TO authenticated;

-- ── What needs a plan ───────────────────────────────────────────────────────
-- Restrictive: added on top of the who-can-post rules already there. Nothing
-- already posted is hidden or locked when a plan ends.
DROP POLICY IF EXISTS "New events need a plan" ON public.church_events;
CREATE POLICY "New events need a plan" ON public.church_events
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (public.church_has_plan(church_id));

DROP POLICY IF EXISTS "New reading plans need a plan" ON public.church_plans;
CREATE POLICY "New reading plans need a plan" ON public.church_plans
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (public.church_has_plan(church_id));

DROP POLICY IF EXISTS "New clips need a plan" ON public.church_clips;
CREATE POLICY "New clips need a plan" ON public.church_clips
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (public.church_has_plan(church_id));

DROP POLICY IF EXISTS "Clip files need a plan" ON storage.objects;
CREATE POLICY "Clip files need a plan" ON storage.objects
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id <> 'church-clips' OR public.church_has_plan(public.clip_church(name))
  );

DROP POLICY IF EXISTS "Going live needs a plan" ON public.church_live_sessions;
DROP POLICY IF EXISTS "Staying live needs a plan" ON public.church_live_sessions;
CREATE POLICY "Going live needs a plan" ON public.church_live_sessions
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (public.church_has_plan(church_id));
CREATE POLICY "Staying live needs a plan" ON public.church_live_sessions
  AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (TRUE)
  WITH CHECK (public.church_has_plan(church_id));
