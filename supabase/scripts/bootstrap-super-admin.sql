-- =============================================================================
-- Bootstrap First super_admin (Runbook §1)
-- Execute via `psql` or Supabase SQL Editor (service_role) AFTER creating the
-- founder user in Authentication -> Users.
--
-- Example:
--   psql "$DATABASE_URL" -v founder_uuid="'00000000-0000-0000-0000-000000000001'" -f supabase/scripts/bootstrap-super-admin.sql
-- =============================================================================

INSERT INTO public.admin_roles (user_id, role)
VALUES (:founder_uuid::UUID, 'super_admin')
ON CONFLICT (user_id) DO UPDATE
SET role = 'super_admin',
    revoked_at = NULL;
