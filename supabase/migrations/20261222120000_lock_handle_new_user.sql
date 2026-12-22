-- The sign-up trigger only runs from auth.users inserts: pin its search
-- path and keep it off the public API.
ALTER FUNCTION public.handle_new_user() SET search_path = '';
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
