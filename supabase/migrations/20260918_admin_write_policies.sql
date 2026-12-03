-- Fix confirmed admin RLS write permissions
-- Ensures an authenticated admin user (auth.uid() in public.profiles with is_admin = true) can:
--   - INSERT / UPDATE / DELETE on public.properties
--   - DELETE on public.notifications
--
-- This migration grants NO public/client-wide write access.
-- SELECT policies (already working), the notifications INSERT policy, and
-- profiles policies are left untouched.
--
-- Applied last (2026-09-18), after 20260517_rls_admin_policy.sql, so it
-- deterministically overrides the deny-by-default write blocker.

-- Remove the deny-by-default write blocker on properties and the previous
-- catch-all admin policy so the rules below are the single, explicit source
-- of truth for admin write access on properties.
DROP POLICY IF EXISTS "Deny client write on properties" ON properties;
DROP POLICY IF EXISTS "Allow admin writes on properties" ON properties;

-- Allow admin INSERT on properties
DROP POLICY IF EXISTS "Allow admin insert on properties" ON properties;
CREATE POLICY "Allow admin insert on properties" ON properties
  FOR INSERT
  WITH CHECK (exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin = true));

-- Allow admin UPDATE on properties
DROP POLICY IF EXISTS "Allow admin update on properties" ON properties;
CREATE POLICY "Allow admin update on properties" ON properties
  FOR UPDATE
  USING (exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin = true))
  WITH CHECK (exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin = true));

-- Allow admin DELETE on properties
DROP POLICY IF EXISTS "Allow admin delete on properties" ON properties;
CREATE POLICY "Allow admin delete on properties" ON properties
  FOR DELETE
  USING (exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin = true));

-- Allow admin DELETE on notifications
-- (INSERT is intentionally untouched; SELECT already works.)
DROP POLICY IF EXISTS "Allow admin delete on notifications" ON notifications;
CREATE POLICY "Allow admin delete on notifications" ON notifications
  FOR DELETE
  USING (exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin = true));