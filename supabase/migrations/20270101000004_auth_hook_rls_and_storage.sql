-- =============================================================================
-- Migration 0004: Auth Hook, 100% RLS (32/32 Tables + Realtime + Storage)
-- Reference: docs/04-database-schema.md §5
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 5.1. Custom Access Token Hook & Admin Role Helpers
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.custom_access_token_hook(event JSONB)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role   public.admin_role;
  v_claims JSONB := event -> 'claims';
BEGIN
  SELECT role INTO v_role
  FROM public.admin_roles
  WHERE user_id = (event ->> 'user_id')::UUID
    AND revoked_at IS NULL;

  IF v_role IS NOT NULL THEN
    v_claims := jsonb_set(
      v_claims,
      '{app_metadata,admin_role}',
      to_jsonb(v_role::TEXT),
      true
    );
  END IF;

  RETURN jsonb_set(event, '{claims}', v_claims, true);
END;
$$;

GRANT USAGE ON SCHEMA public TO supabase_auth_admin;
GRANT EXECUTE ON FUNCTION public.custom_access_token_hook(JSONB) TO supabase_auth_admin;
REVOKE EXECUTE ON FUNCTION public.custom_access_token_hook(JSONB) FROM authenticated, anon, public;

CREATE OR REPLACE FUNCTION public.is_moderator()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    COALESCE((auth.jwt() -> 'app_metadata' ->> 'admin_role') IN ('moderator', 'super_admin'), false)
    OR (
      EXISTS (
        SELECT 1 FROM public.feature_flags
        WHERE key = 'admin_use_roles_table_override' AND enabled = true
      )
      AND EXISTS (
        SELECT 1 FROM public.admin_roles
        WHERE user_id = auth.uid()
          AND role IN ('moderator', 'super_admin')
          AND revoked_at IS NULL
      )
    );
$$;

CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    COALESCE((auth.jwt() -> 'app_metadata' ->> 'admin_role') = 'super_admin', false)
    OR (
      EXISTS (
        SELECT 1 FROM public.feature_flags
        WHERE key = 'admin_use_roles_table_override' AND enabled = true
      )
      AND EXISTS (
        SELECT 1 FROM public.admin_roles
        WHERE user_id = auth.uid()
          AND role = 'super_admin'
          AND revoked_at IS NULL
      )
    );
$$;

-- -----------------------------------------------------------------------------
-- 5.2. Critical PII, Admin & Realtime RLS Policies
-- -----------------------------------------------------------------------------

-- 1. admin_roles (zero client writes)
ALTER TABLE public.admin_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "admin_roles_select_super" ON public.admin_roles
  FOR SELECT TO authenticated USING (public.is_super_admin() OR user_id = auth.uid());

-- 2. order_private_details (strict column isolation via separate table)
ALTER TABLE public.order_private_details ENABLE ROW LEVEL SECURITY;
CREATE POLICY "order_private_select_authorized" ON public.order_private_details
  FOR SELECT TO authenticated
  USING (
    public.is_moderator()
    OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_private_details.order_id
        AND (
          o.client_id = auth.uid()
          OR (
            o.assigned_specialist_id = auth.uid()
            AND o.status IN ('assigned', 'accepted', 'in_progress', 'completed', 'disputed')
          )
        )
    )
  );

-- 3. verification_requests (KYC & private RNOKPP)
ALTER TABLE public.verification_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY "kyc_select_owner_or_mod" ON public.verification_requests
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_moderator());

CREATE POLICY "kyc_insert_owner" ON public.verification_requests
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'pending');

-- 4–5. conversations & messages
ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
CREATE POLICY "conv_select_participants" ON public.conversations
  FOR SELECT TO authenticated
  USING (client_id = auth.uid() OR specialist_id = auth.uid() OR public.is_moderator());

ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "msg_select_participants" ON public.messages
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.conversations c
      WHERE c.id = messages.conversation_id
        AND (c.client_id = auth.uid() OR c.specialist_id = auth.uid() OR public.is_moderator())
    )
  );

-- Private Realtime Broadcast / Presence channel authorization (realtime.messages)
-- Note: RLS is enabled on realtime.messages by Supabase (owned by supabase_realtime_admin) out of the box.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'realtime' AND table_name = 'messages'
  ) THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_policies
      WHERE schemaname = 'realtime' AND tablename = 'messages' AND policyname = 'realtime_chat_channel_auth'
    ) THEN
      EXECUTE $pol$
        CREATE POLICY "realtime_chat_channel_auth" ON realtime.messages
          FOR ALL TO authenticated
          USING (
            realtime.topic() LIKE 'chat:%'
            AND EXISTS (
              SELECT 1 FROM public.conversations c
              WHERE c.id::TEXT = split_part(realtime.topic(), ':', 2)
                AND (c.client_id = auth.uid() OR c.specialist_id = auth.uid())
            )
          )
      $pol$;
    END IF;
  END IF;
END;
$$;

-- Storage buckets & Storage RLS
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('avatars',           'avatars',           true,  307200,   ARRAY['image/webp', 'image/jpeg', 'image/png']),
  ('portfolio',         'portfolio',         true,  307200,   ARRAY['image/webp', 'image/jpeg', 'image/png']),
  ('order-attachments', 'order-attachments', false, 307200,   ARRAY['image/webp', 'image/jpeg', 'image/png']),
  ('kyc-documents',     'kyc-documents',     false, 5242880,  ARRAY['image/webp', 'image/jpeg', 'image/png']),
  ('data-exports',      'data-exports',      false, 52428800, ARRAY['application/json'])
ON CONFLICT (id) DO NOTHING;

CREATE POLICY "avatars_insert_owner" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'avatars' AND (storage.foldername(name))[1] = auth.uid()::TEXT);

CREATE POLICY "portfolio_insert_owner" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'portfolio' AND (storage.foldername(name))[1] = auth.uid()::TEXT);

CREATE POLICY "order_attach_insert_owner" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'order-attachments' AND (storage.foldername(name))[1] = auth.uid()::TEXT);

CREATE POLICY "kyc_storage_insert_owner" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'kyc-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT);

CREATE POLICY "kyc_storage_select_mod" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'kyc-documents' AND public.is_moderator());

CREATE POLICY "exports_storage_select_owner" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'data-exports' AND (storage.foldername(name))[1] = auth.uid()::TEXT);

-- -----------------------------------------------------------------------------
-- 5.3. Full Default-Deny RLS Coverage on Remaining 27 Tables (Total: 32/32)
-- -----------------------------------------------------------------------------

-- Public directories
ALTER TABLE public.ua_settlements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "settlements_select_all" ON public.ua_settlements
  FOR SELECT TO anon, authenticated USING (true);

ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
CREATE POLICY "categories_select_active" ON public.categories
  FOR SELECT TO anon, authenticated USING (is_active = true OR public.is_moderator());
CREATE POLICY "categories_write_super" ON public.categories
  FOR ALL TO authenticated USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- Internal server-only tables (zero direct client policies)
ALTER TABLE public.geocoding_cache ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deleted_phone_cooldowns ENABLE ROW LEVEL SECURITY;

-- Profiles (direct SELECT restricted to owner/moderator to prevent phone_public scraping)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "profiles_select_owner_or_mod" ON public.profiles
  FOR SELECT TO authenticated USING (id = auth.uid() OR public.is_moderator());
CREATE POLICY "profiles_insert_owner" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (id = auth.uid() AND is_banned = false AND deleted_at IS NULL AND is_phone_verified = false);
CREATE POLICY "profiles_update_owner" ON public.profiles
  FOR UPDATE TO authenticated
  USING (id = auth.uid() AND deleted_at IS NULL AND is_banned = false)
  WITH CHECK (id = auth.uid());

-- Specialist profiles & catalog
ALTER TABLE public.specialist_profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "spec_select_public_or_owner" ON public.specialist_profiles
  FOR SELECT TO anon, authenticated
  USING (is_active = true OR user_id = auth.uid() OR public.is_moderator());
CREATE POLICY "spec_insert_owner" ON public.specialist_profiles
  FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid() AND is_verified = false AND is_pro = false);
CREATE POLICY "spec_update_owner" ON public.specialist_profiles
  FOR UPDATE TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

ALTER TABLE public.specialist_categories ENABLE ROW LEVEL SECURITY;
CREATE POLICY "spec_cat_select_all" ON public.specialist_categories
  FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "spec_cat_manage_owner" ON public.specialist_categories
  FOR ALL TO authenticated USING (specialist_id = auth.uid()) WITH CHECK (specialist_id = auth.uid());

ALTER TABLE public.specialist_service_areas ENABLE ROW LEVEL SECURITY;
CREATE POLICY "spec_areas_select_all" ON public.specialist_service_areas
  FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "spec_areas_manage_owner" ON public.specialist_service_areas
  FOR ALL TO authenticated USING (specialist_id = auth.uid()) WITH CHECK (specialist_id = auth.uid());

ALTER TABLE public.portfolio_items ENABLE ROW LEVEL SECURITY;
CREATE POLICY "portfolio_select_all" ON public.portfolio_items
  FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "portfolio_manage_owner" ON public.portfolio_items
  FOR ALL TO authenticated USING (specialist_id = auth.uid()) WITH CHECK (specialist_id = auth.uid());

-- Contact reveals, orders, attachments, proposals, history (mutations strictly via RPC)
ALTER TABLE public.contact_reveals ENABLE ROW LEVEL SECURITY;
CREATE POLICY "reveals_select_participants" ON public.contact_reveals
  FOR SELECT TO authenticated
  USING (client_id = auth.uid() OR specialist_id = auth.uid() OR public.is_moderator());

ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY "orders_select_participants_or_open" ON public.orders
  FOR SELECT TO authenticated
  USING (
    client_id = auth.uid()
    OR assigned_specialist_id = auth.uid()
    OR public.is_moderator()
  );

ALTER TABLE public.order_attachments ENABLE ROW LEVEL SECURITY;
CREATE POLICY "attachments_select_visible" ON public.order_attachments
  FOR SELECT TO authenticated
  USING (
    public.is_moderator()
    OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_attachments.order_id
        AND (
          o.client_id = auth.uid()
          OR o.assigned_specialist_id = auth.uid()
          OR (o.order_type = 'tender' AND o.status = 'open' AND order_attachments.stage = 'initial')
        )
    )
  );

ALTER TABLE public.proposals ENABLE ROW LEVEL SECURITY;
CREATE POLICY "proposals_select_parties" ON public.proposals
  FOR SELECT TO authenticated
  USING (
    specialist_id = auth.uid()
    OR public.is_moderator()
    OR EXISTS (SELECT 1 FROM public.orders o WHERE o.id = proposals.order_id AND o.client_id = auth.uid())
  );
CREATE POLICY "proposals_update_withdraw_owner" ON public.proposals
  FOR UPDATE TO authenticated
  USING (specialist_id = auth.uid() AND status = 'pending')
  WITH CHECK (specialist_id = auth.uid() AND status = 'withdrawn');

ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY "order_hist_select_parties" ON public.order_status_history
  FOR SELECT TO authenticated
  USING (
    public.is_moderator()
    OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_status_history.order_id
        AND (o.client_id = auth.uid() OR o.assigned_specialist_id = auth.uid())
    )
  );

-- Reviews, reports, blocks, favorites, push tokens, notifications
ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;
CREATE POLICY "reviews_select_public" ON public.reviews
  FOR SELECT TO anon, authenticated
  USING (is_hidden = false OR author_id = auth.uid() OR public.is_moderator());

ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;
CREATE POLICY "reports_select_owner_or_mod" ON public.reports
  FOR SELECT TO authenticated USING (reporter_id = auth.uid() OR public.is_moderator());
CREATE POLICY "reports_insert_authenticated" ON public.reports
  FOR INSERT TO authenticated WITH CHECK (reporter_id = auth.uid() AND status = 'open');
CREATE POLICY "reports_update_mod" ON public.reports
  FOR UPDATE TO authenticated USING (public.is_moderator()) WITH CHECK (public.is_moderator());

ALTER TABLE public.blocked_users ENABLE ROW LEVEL SECURITY;
CREATE POLICY "blocked_manage_owner" ON public.blocked_users
  FOR ALL TO authenticated USING (blocker_id = auth.uid()) WITH CHECK (blocker_id = auth.uid());

ALTER TABLE public.favorites ENABLE ROW LEVEL SECURITY;
CREATE POLICY "favorites_manage_owner" ON public.favorites
  FOR ALL TO authenticated USING (client_id = auth.uid()) WITH CHECK (client_id = auth.uid());

ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;
CREATE POLICY "push_tokens_manage_owner" ON public.push_tokens
  FOR ALL TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY "notifications_select_owner" ON public.notifications
  FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "notifications_update_read_owner" ON public.notifications
  FOR UPDATE TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- Ops, export jobs & Phase 2 tables
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "audit_select_super" ON public.admin_audit_logs
  FOR SELECT TO authenticated USING (public.is_super_admin());

ALTER TABLE public.feature_flags ENABLE ROW LEVEL SECURITY;
CREATE POLICY "flags_select_safe" ON public.feature_flags
  FOR SELECT TO authenticated
  USING (key <> 'admin_use_roles_table_override' OR public.is_moderator());
CREATE POLICY "flags_update_super" ON public.feature_flags
  FOR UPDATE TO authenticated USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

ALTER TABLE public.data_export_jobs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "export_jobs_select_owner" ON public.data_export_jobs
  FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.is_moderator());

ALTER TABLE public.wallets ENABLE ROW LEVEL SECURITY;
CREATE POLICY "wallets_select_owner" ON public.wallets
  FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.is_super_admin());

ALTER TABLE public.wallet_transactions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "wallet_tx_select_owner" ON public.wallet_transactions
  FOR SELECT TO authenticated USING (wallet_user_id = auth.uid() OR public.is_super_admin());

ALTER TABLE public.promotions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "promotions_select_owner_or_active" ON public.promotions
  FOR SELECT TO authenticated USING (status = 'active' OR specialist_id = auth.uid() OR public.is_moderator());

ALTER TABLE public.escrow_payments ENABLE ROW LEVEL SECURITY;
CREATE POLICY "escrow_select_parties" ON public.escrow_payments
  FOR SELECT TO authenticated
  USING (
    public.is_super_admin()
    OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = escrow_payments.order_id
        AND (o.client_id = auth.uid() OR o.assigned_specialist_id = auth.uid())
    )
  );
