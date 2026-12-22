-- Lets signed-in people use the church tables. This project gives new tables
-- no access by default, so the row-level policies alone let nobody in. The
-- policies still decide which rows; these grants only open the door, and only
-- for what the app does. anon gets nothing.

GRANT SELECT, DELETE ON public.churches TO authenticated;
-- Not created_by or join_code: a preacher can edit the church's details but
-- can't change who leads it.
GRANT INSERT (name, city, country, denomination, about, service_times)
  ON public.churches TO authenticated;
GRANT UPDATE (name, city, country, denomination, about, service_times, updated_at)
  ON public.churches TO authenticated;

GRANT SELECT, DELETE ON public.church_members TO authenticated;
GRANT INSERT (church_id, display_name) ON public.church_members TO authenticated;
GRANT UPDATE (role) ON public.church_members TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.church_live_sessions TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.church_giving TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.church_groups TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.church_messages TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.church_clips TO authenticated;
