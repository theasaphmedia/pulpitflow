-- Giving: the ways a church receives tithes and offerings. PulpitFlow never
-- holds or moves money; it shows members the church's own bank details or
-- its own online giving page. A payment partner can later be one more kind.
--
-- Only the lead pastor (owner) can change these: a wrong account number is
-- the one mistake here that costs members real money.

CREATE TABLE IF NOT EXISTS public.church_giving (
  id             UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  church_id      UUID        NOT NULL REFERENCES public.churches(id) ON DELETE CASCADE,
  label          TEXT        NOT NULL CHECK (length(trim(label)) BETWEEN 2 AND 60),
  kind           TEXT        NOT NULL CHECK (kind IN ('bank', 'link')),
  bank_name      TEXT        CHECK (bank_name IS NULL OR length(bank_name) <= 80),
  account_name   TEXT        CHECK (account_name IS NULL OR length(account_name) <= 120),
  account_number TEXT        CHECK (account_number IS NULL OR account_number ~ '^[0-9A-Za-z -]{4,40}$'),
  url            TEXT        CHECK (url IS NULL OR (url ~ '^https://' AND length(url) <= 500)),
  note           TEXT        CHECK (note IS NULL OR length(note) <= 200),
  sort           INTEGER     NOT NULL DEFAULT 0,
  updated_by     UUID        NOT NULL DEFAULT auth.uid()
                             REFERENCES auth.users(id) ON DELETE CASCADE,
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (
    (kind = 'bank' AND account_number IS NOT NULL AND account_name IS NOT NULL)
    OR (kind = 'link' AND url IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS church_giving_church_idx
  ON public.church_giving (church_id, sort);

-- Every change is stamped with who made it and when, so members can see it.
CREATE OR REPLACE FUNCTION public.stamp_church_giving()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_by := auth.uid();
  NEW.updated_at := NOW();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_church_giving_change ON public.church_giving;
CREATE TRIGGER on_church_giving_change
  BEFORE INSERT OR UPDATE ON public.church_giving
  FOR EACH ROW EXECUTE FUNCTION public.stamp_church_giving();

REVOKE ALL ON FUNCTION public.stamp_church_giving() FROM PUBLIC, anon, authenticated;

ALTER TABLE public.church_giving ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Church people see how to give" ON public.church_giving;
DROP POLICY IF EXISTS "Lead pastor adds giving" ON public.church_giving;
DROP POLICY IF EXISTS "Lead pastor edits giving" ON public.church_giving;
DROP POLICY IF EXISTS "Lead pastor removes giving" ON public.church_giving;

CREATE POLICY "Church people see how to give"
  ON public.church_giving FOR SELECT TO authenticated
  USING (public.church_role(church_id) IS NOT NULL);

CREATE POLICY "Lead pastor adds giving"
  ON public.church_giving FOR INSERT TO authenticated
  WITH CHECK (public.church_role(church_id) = 'owner');

CREATE POLICY "Lead pastor edits giving"
  ON public.church_giving FOR UPDATE TO authenticated
  USING (public.church_role(church_id) = 'owner')
  WITH CHECK (public.church_role(church_id) = 'owner');

CREATE POLICY "Lead pastor removes giving"
  ON public.church_giving FOR DELETE TO authenticated
  USING (public.church_role(church_id) = 'owner');
