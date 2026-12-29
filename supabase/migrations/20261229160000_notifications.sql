-- Notifications: an inbox in the app, and the same thing sent to phones once
-- Firebase is set up. The database writes them as things happen, so nobody can
-- send one by hand. A notification that fails never stops the post itself.

CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

CREATE TABLE IF NOT EXISTS public.notifications (
  id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  church_id  UUID        REFERENCES public.churches(id) ON DELETE CASCADE,
  kind       TEXT        NOT NULL,
  title      TEXT        NOT NULL,
  body       TEXT        NOT NULL DEFAULT '',
  -- The page in the app it opens.
  link       TEXT        NOT NULL,
  -- The chat group, for messages.
  group_id   UUID,
  -- The message, event, plan or clip it's about. When that goes, so does this.
  source_id  UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  read_at    TIMESTAMPTZ,
  pushed_at  TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS notifications_user_idx
  ON public.notifications (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS notifications_church_idx
  ON public.notifications (church_id);
CREATE INDEX IF NOT EXISTS notifications_unsent_idx
  ON public.notifications (created_at) WHERE pushed_at IS NULL;
-- One unread notification per chat group, however much is said in it.
CREATE UNIQUE INDEX IF NOT EXISTS notifications_one_per_chat_idx
  ON public.notifications (user_id, group_id) WHERE kind = 'chat' AND read_at IS NULL;

CREATE INDEX IF NOT EXISTS notifications_source_idx
  ON public.notifications (source_id) WHERE source_id IS NOT NULL;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notifications FROM anon, authenticated;
GRANT SELECT, DELETE ON public.notifications TO authenticated;
GRANT UPDATE (read_at) ON public.notifications TO authenticated;

DROP POLICY IF EXISTS "People see their notifications" ON public.notifications;
DROP POLICY IF EXISTS "People mark theirs read" ON public.notifications;
DROP POLICY IF EXISTS "People clear theirs" ON public.notifications;
CREATE POLICY "People see their notifications"
  ON public.notifications FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY "People mark theirs read"
  ON public.notifications FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid())) WITH CHECK (user_id = (SELECT auth.uid()));
CREATE POLICY "People clear theirs"
  ON public.notifications FOR DELETE TO authenticated
  USING (user_id = (SELECT auth.uid()));

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
      AND tablename = 'notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
  END IF;
END $$;

-- ── What each person has turned off ─────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.notification_settings (
  user_id UUID   PRIMARY KEY DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  off     TEXT[] NOT NULL DEFAULT '{}'
                 CHECK (off <@ ARRAY['live', 'notice', 'chat', 'event', 'plan', 'clip'])
);
ALTER TABLE public.notification_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notification_settings FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.notification_settings TO authenticated;
DROP POLICY IF EXISTS "People choose their notifications" ON public.notification_settings;
CREATE POLICY "People choose their notifications"
  ON public.notification_settings FOR ALL TO authenticated
  USING (user_id = (SELECT auth.uid())) WITH CHECK (user_id = (SELECT auth.uid()));

-- ── Phones ──────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.device_tokens (
  token      TEXT        PRIMARY KEY CHECK (length(token) BETWEEN 20 AND 4096),
  user_id    UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS device_tokens_user_idx ON public.device_tokens (user_id);
ALTER TABLE public.device_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.device_tokens FROM anon, authenticated;

-- A phone belongs to whoever signed in on it last.
CREATE OR REPLACE FUNCTION public.register_device(p_token TEXT)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'signed_out';
  END IF;
  INSERT INTO public.device_tokens (token, user_id) VALUES (p_token, auth.uid())
  ON CONFLICT (token) DO UPDATE SET user_id = EXCLUDED.user_id, updated_at = NOW();
END;
$$;

CREATE OR REPLACE FUNCTION public.forget_device(p_token TEXT)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER
SET search_path = ''
AS $$
  DELETE FROM public.device_tokens WHERE token = p_token AND user_id = auth.uid();
$$;

-- ── Writing notifications ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.notify_people(
  p_users UUID[], p_from UUID, p_church UUID, p_kind TEXT,
  p_title TEXT, p_body TEXT, p_link TEXT, p_source UUID DEFAULT NULL, p_group UUID DEFAULT NULL
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.notifications (user_id, church_id, kind, title, body, link, source_id, group_id)
  SELECT DISTINCT u.id, p_church, p_kind, left(trim(p_title), 120),
    left(coalesce(trim(p_body), ''), 200), p_link, p_source, p_group
  FROM unnest(p_users) AS u(id)
  LEFT JOIN public.notification_settings s ON s.user_id = u.id
  WHERE u.id IS NOT NULL
    AND u.id IS DISTINCT FROM p_from
    AND NOT (p_kind = ANY (coalesce(s.off, '{}')))
    AND NOT (p_kind IN ('chat', 'notice', 'clip') AND EXISTS (
      SELECT 1 FROM public.user_blocks b
      WHERE b.blocker_id = u.id AND b.blocked_id = p_from
    ))
  ON CONFLICT DO NOTHING;
$$;

CREATE OR REPLACE FUNCTION public.church_people(p_church UUID, p_roles TEXT[] DEFAULT NULL)
RETURNS UUID[]
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT array_agg(user_id) FROM public.church_members
  WHERE church_id = p_church AND (p_roles IS NULL OR role = ANY (p_roles));
$$;

CREATE OR REPLACE FUNCTION public.notify_on_change()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_church TEXT;
  v_group  public.church_groups%ROWTYPE;
  v_other  TEXT;
BEGIN
  IF TG_TABLE_NAME = 'churches' THEN
    v_church := NEW.name;
  ELSE
    SELECT name INTO v_church FROM public.churches WHERE id = NEW.church_id;
  END IF;

  CASE TG_TABLE_NAME
  WHEN 'church_live_sessions' THEN
    -- Going off and on again in one service is one notification.
    IF (TG_OP = 'INSERT' OR NEW.code IS DISTINCT FROM OLD.code) AND NOT EXISTS (
      SELECT 1 FROM public.notifications
      WHERE church_id = NEW.church_id AND kind = 'live'
        AND created_at > NOW() - INTERVAL '30 minutes'
    ) THEN
      PERFORM public.notify_people(
        public.church_people(NEW.church_id), NEW.started_by, NEW.church_id, 'live',
        v_church || ' is live', coalesce(NEW.sermon_title, 'Follow along on your phone'),
        '/church');
    END IF;

  WHEN 'church_messages' THEN
    SELECT * INTO v_group FROM public.church_groups WHERE id = NEW.group_id;
    IF v_group.kind = 'announcements' THEN
      PERFORM public.notify_people(
        public.church_people(NEW.church_id), NEW.user_id, NEW.church_id, 'notice',
        v_church, NEW.body, '/church/community/' || NEW.group_id, NEW.id);
    ELSE
      PERFORM public.notify_people(
        public.church_people(NEW.church_id), NEW.user_id, NEW.church_id, 'chat',
        v_group.name, coalesce(NEW.display_name, 'A member') || ': ' || NEW.body,
        '/church/community/' || NEW.group_id, NEW.id, NEW.group_id);
    END IF;

  WHEN 'church_events' THEN
    IF TG_OP = 'INSERT' THEN
      IF NEW.starts_at > NOW() THEN
        PERFORM public.notify_people(
          public.church_people(NEW.church_id), NEW.created_by, NEW.church_id, 'event',
          'New event at ' || v_church, NEW.title, '/church/events/' || NEW.id, NEW.id);
      END IF;
    ELSIF NEW.starts_at > NOW()
      AND (NEW.starts_at, NEW.place) IS DISTINCT FROM (OLD.starts_at, OLD.place)
    THEN
      PERFORM public.notify_people(
        ARRAY(SELECT user_id FROM public.church_event_people WHERE event_id = NEW.id),
        auth.uid(), NEW.church_id, 'event',
        NEW.title || ' has changed', 'Check the new time and place.',
        '/church/events/' || NEW.id, NEW.id);
    END IF;

  WHEN 'church_plans' THEN
    PERFORM public.notify_people(
      public.church_people(NEW.church_id), NEW.created_by, NEW.church_id, 'plan',
      'New reading plan at ' || v_church, NEW.title, '/church/plans/' || NEW.id, NEW.id);

  WHEN 'church_clips' THEN
    PERFORM public.notify_people(
      public.church_people(NEW.church_id), NEW.posted_by, NEW.church_id, 'clip',
      'New clip from ' || v_church, NEW.caption, '/church/clips?clip=' || NEW.id, NEW.id);

  WHEN 'church_reports' THEN
    PERFORM public.notify_people(
      array_remove(public.church_people(NEW.church_id, ARRAY['owner', 'preacher']), NEW.reported_user),
      NULL, NEW.church_id, 'report',
      'A member reported a post', 'Look at it soon.', '/church/reports');

  WHEN 'church_verifications' THEN
    IF NEW.status = 'pending' AND (TG_OP = 'INSERT' OR OLD.status <> 'pending') THEN
      PERFORM public.notify_people(
        ARRAY(SELECT user_id FROM public.app_reviewers), NULL, NULL, 'team',
        v_church || ' asked to be verified', '', '/settings/church-reviews');
    ELSIF TG_OP = 'UPDATE' AND NEW.status <> OLD.status THEN
      PERFORM public.notify_people(
        public.church_people(NEW.church_id, ARRAY['owner']), NULL, NEW.church_id, 'team',
        CASE NEW.status
          WHEN 'approved' THEN v_church || ' is verified'
          WHEN 'declined' THEN 'We couldn’t verify ' || v_church
          ELSE v_church || ' needs a new check' END,
        CASE NEW.status
          WHEN 'approved' THEN 'Everyone can see its badge.'
          WHEN 'declined' THEN NEW.reason
          ELSE 'Its name or place changed.' END,
        '/church/verify');
    END IF;

  WHEN 'church_branch_requests' THEN
    PERFORM public.notify_people(
      public.church_people(NEW.parent_id, ARRAY['owner']), NULL, NEW.parent_id, 'team',
      v_church || ' wants to join as a branch', 'Accept it or turn it down.',
      '/church/branches');

  WHEN 'churches' THEN
    IF NEW.parent_id IS DISTINCT FROM OLD.parent_id THEN
      SELECT name INTO v_other FROM public.churches
        WHERE id = coalesce(NEW.parent_id, OLD.parent_id);
      IF v_other IS NOT NULL THEN
        PERFORM public.notify_people(
          public.church_people(NEW.id, ARRAY['owner']), auth.uid(), NEW.id, 'team',
          CASE WHEN NEW.parent_id IS NULL
            THEN v_church || ' is no longer a branch of ' || v_other
            ELSE v_church || ' is now a branch of ' || v_other END,
          '', '/church/branches');
      END IF;
    END IF;
  ELSE
    NULL;
  END CASE;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'notification not written (%): %', TG_TABLE_NAME, SQLERRM;
  RETURN NULL;
END;
$$;

-- A removed message must not live on in people's lists.
CREATE OR REPLACE FUNCTION public.forget_notifications()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  DELETE FROM public.notifications WHERE source_id = OLD.id;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS forget_message ON public.church_messages;
CREATE TRIGGER forget_message AFTER DELETE ON public.church_messages
  FOR EACH ROW EXECUTE FUNCTION public.forget_notifications();
DROP TRIGGER IF EXISTS forget_event ON public.church_events;
CREATE TRIGGER forget_event AFTER DELETE ON public.church_events
  FOR EACH ROW EXECUTE FUNCTION public.forget_notifications();
DROP TRIGGER IF EXISTS forget_plan ON public.church_plans;
CREATE TRIGGER forget_plan AFTER DELETE ON public.church_plans
  FOR EACH ROW EXECUTE FUNCTION public.forget_notifications();
DROP TRIGGER IF EXISTS forget_clip ON public.church_clips;
CREATE TRIGGER forget_clip AFTER DELETE ON public.church_clips
  FOR EACH ROW EXECUTE FUNCTION public.forget_notifications();

DROP TRIGGER IF EXISTS notify_live ON public.church_live_sessions;
CREATE TRIGGER notify_live AFTER INSERT OR UPDATE OF code ON public.church_live_sessions
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_message ON public.church_messages;
CREATE TRIGGER notify_message AFTER INSERT ON public.church_messages
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_event ON public.church_events;
CREATE TRIGGER notify_event AFTER INSERT OR UPDATE OF starts_at, place ON public.church_events
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_plan ON public.church_plans;
CREATE TRIGGER notify_plan AFTER INSERT ON public.church_plans
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_clip ON public.church_clips;
CREATE TRIGGER notify_clip AFTER INSERT ON public.church_clips
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_report ON public.church_reports;
CREATE TRIGGER notify_report AFTER INSERT ON public.church_reports
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_verification ON public.church_verifications;
CREATE TRIGGER notify_verification AFTER INSERT OR UPDATE OF status ON public.church_verifications
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_branch_request ON public.church_branch_requests;
CREATE TRIGGER notify_branch_request AFTER INSERT OR UPDATE OF parent_id ON public.church_branch_requests
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();
DROP TRIGGER IF EXISTS notify_branch ON public.churches;
CREATE TRIGGER notify_branch AFTER UPDATE OF parent_id ON public.churches
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_change();

-- ── Sending to phones ───────────────────────────────────────────────────────
-- Wakes the send-push function, with nothing private in the call: it reads
-- what's waiting for itself.
CREATE OR REPLACE FUNCTION public.wake_push()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM fresh f JOIN public.device_tokens d ON d.user_id = f.user_id
  ) THEN
    PERFORM net.http_post(
      url := 'https://irhdanmpcmrowoqobufw.supabase.co/functions/v1/send-push',
      body := '{}'::jsonb
    );
  END IF;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'push not started: %', SQLERRM;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS wake_push ON public.notifications;
CREATE TRIGGER wake_push AFTER INSERT ON public.notifications
  REFERENCING NEW TABLE AS fresh
  FOR EACH STATEMENT EXECUTE FUNCTION public.wake_push();

-- Hands a batch to send-push, each notification once only. Anything over an
-- hour old stays in the inbox and isn't sent late.
CREATE OR REPLACE FUNCTION public.claim_pushes()
RETURNS TABLE (title TEXT, body TEXT, link TEXT, kind TEXT, church_id UUID, token TEXT)
LANGUAGE sql SECURITY DEFINER
SET search_path = ''
AS $$
  WITH picked AS (
    SELECT n.id FROM public.notifications n
    WHERE n.pushed_at IS NULL AND n.read_at IS NULL
      AND n.created_at > NOW() - INTERVAL '1 hour'
      AND EXISTS (SELECT 1 FROM public.device_tokens d WHERE d.user_id = n.user_id)
    ORDER BY n.created_at
    LIMIT 200
    FOR UPDATE SKIP LOCKED
  ), taken AS (
    UPDATE public.notifications n SET pushed_at = NOW()
    FROM picked WHERE n.id = picked.id
    RETURNING n.*
  )
  SELECT t.title, t.body, t.link, t.kind, t.church_id, d.token
  FROM taken t JOIN public.device_tokens d ON d.user_id = t.user_id;
$$;

REVOKE ALL ON FUNCTION public.register_device(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.forget_device(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_device(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.forget_device(TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.notify_people(UUID[], UUID, UUID, TEXT, TEXT, TEXT, TEXT, UUID, UUID)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.church_people(UUID, TEXT[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.forget_notifications() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.wake_push() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.claim_pushes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_pushes() TO service_role;
GRANT SELECT, DELETE ON public.device_tokens TO service_role;
