-- Churches near me, and PulpitFlow's partners.

-- ── Where a church meets ────────────────────────────────────────────────────
-- Set by its leaders while standing in the church. It's the church's public
-- address, so anyone signed in can see it. Where a member is standing is
-- never stored: it's sent with the search and forgotten.
ALTER TABLE public.churches
  ADD COLUMN IF NOT EXISTS latitude  DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS longitude DOUBLE PRECISION;
ALTER TABLE public.churches DROP CONSTRAINT IF EXISTS churches_location_whole;
ALTER TABLE public.churches ADD CONSTRAINT churches_location_whole CHECK (
  (latitude IS NULL AND longitude IS NULL)
  OR (latitude IS NOT NULL AND longitude IS NOT NULL
      AND latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180)
);
CREATE INDEX IF NOT EXISTS churches_latitude_idx
  ON public.churches (latitude) WHERE latitude IS NOT NULL;
GRANT UPDATE (latitude, longitude) ON public.churches TO authenticated;

-- Up to 30 churches within 100 km, nearest first.
CREATE OR REPLACE FUNCTION public.churches_near(p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION)
RETURNS TABLE (church JSONB, distance_km DOUBLE PRECISION, members INTEGER)
LANGUAGE sql STABLE
SET search_path = ''
AS $$
  SELECT to_jsonb(c), d.km, public.church_member_count(c.id)
  FROM public.churches c
  CROSS JOIN LATERAL (
    SELECT 2 * 6371 * asin(least(1, sqrt(
      power(sin(radians(c.latitude - p_lat) / 2), 2)
      + cos(radians(p_lat)) * cos(radians(c.latitude))
        * power(sin(radians(c.longitude - p_lng) / 2), 2)
    ))) AS km
  ) d
  WHERE c.latitude BETWEEN p_lat - 1 AND p_lat + 1 AND d.km <= 100
  ORDER BY d.km
  LIMIT 30;
$$;
REVOKE ALL ON FUNCTION public.churches_near(DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.churches_near(DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

-- ── Partners ────────────────────────────────────────────────────────────────
-- Kept by the PulpitFlow team. Starts empty: add a partner once they've agreed.
CREATE TABLE IF NOT EXISTS public.partners (
  id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  name       TEXT        NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 100),
  about      TEXT        NOT NULL CHECK (length(trim(about)) BETWEEN 2 AND 400),
  website    TEXT        CHECK (website IS NULL
                                OR (website ~* '^https://[^\s]+$' AND length(website) <= 300)),
  sort       INTEGER     NOT NULL DEFAULT 10,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.partners ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.partners FROM anon, authenticated;
GRANT SELECT, DELETE ON public.partners TO authenticated;
GRANT INSERT (name, about, website, sort) ON public.partners TO authenticated;
GRANT UPDATE (name, about, website, sort) ON public.partners TO authenticated;

DROP POLICY IF EXISTS "Signed-in people see partners" ON public.partners;
DROP POLICY IF EXISTS "The team adds partners" ON public.partners;
DROP POLICY IF EXISTS "The team edits partners" ON public.partners;
DROP POLICY IF EXISTS "The team removes partners" ON public.partners;
CREATE POLICY "Signed-in people see partners"
  ON public.partners FOR SELECT TO authenticated USING (TRUE);
CREATE POLICY "The team adds partners"
  ON public.partners FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_app_reviewer()));
CREATE POLICY "The team edits partners"
  ON public.partners FOR UPDATE TO authenticated
  USING ((SELECT public.is_app_reviewer()))
  WITH CHECK ((SELECT public.is_app_reviewer()));
CREATE POLICY "The team removes partners"
  ON public.partners FOR DELETE TO authenticated
  USING ((SELECT public.is_app_reviewer()));
