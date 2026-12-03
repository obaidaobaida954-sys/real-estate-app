-- Harden public.notifications table privileges and INSERT RLS.
-- PROPOSAL / REPO FILE ONLY until applied: this migration is not executed by creating it.
--
-- Intent:
--   - Drop the misleading permissive INSERT policy "Deny client insert on notifications"
--   - Allow INSERT only for authenticated admins (profiles.is_admin)
--   - Revoke client INSERT/DELETE/UPDATE/TRUNCATE from anon
--   - Revoke UPDATE/TRUNCATE from authenticated (Admin.tsx still needs INSERT + DELETE)
--   - Leave SELECT (public) and service_role policies/privileges unchanged
--
-- Idempotent: DROP POLICY IF EXISTS + REVOKE (no-op if already revoked).

BEGIN;

DROP POLICY IF EXISTS "Deny client insert on notifications" ON public.notifications;

DROP POLICY IF EXISTS "Allow admin insert on notifications" ON public.notifications;
CREATE POLICY "Allow admin insert on notifications"
  ON public.notifications
  FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.profiles AS p
      WHERE p.id = auth.uid()
        AND p.is_admin = true
    )
  );

REVOKE INSERT, DELETE, UPDATE, TRUNCATE ON TABLE public.notifications FROM anon;
REVOKE UPDATE, TRUNCATE ON TABLE public.notifications FROM authenticated;

COMMIT;
