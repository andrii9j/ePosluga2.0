-- =============================================================================
-- pgTAP Integration Tests: RLS Coverage (32/32), PII Isolation, Triggers & RPCs
-- Run via: supabase test db
-- =============================================================================
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT extensions.plan(27);

-- -----------------------------------------------------------------------------
-- 1. Verify ALL 32 public tables exist and have Row-Level Security ENABLED
-- -----------------------------------------------------------------------------
SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM pg_class c
   JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relkind = 'r'),
  32,
  'Exactly 32 tables exist in public schema'
);

SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM pg_class c
   JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity = true),
  32,
  '100% RLS coverage: all 32 public tables have relrowsecurity = true'
);

-- Verify seeds loaded cleanly
SELECT extensions.ok(
  (SELECT COUNT(*) FROM public.categories WHERE parent_id IS NULL) = 10,
  '10 base Ukrainian service categories seeded'
);

SELECT extensions.ok(
  (SELECT COUNT(*) FROM public.ua_settlements WHERE is_pilot_city = true) = 5,
  '5 pilot cities seeded in ua_settlements'
);

SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.feature_flags),
  7,
  'All 7 canonical feature_flags seeded'
);

-- -----------------------------------------------------------------------------
-- Seed test actors (client, specialist_a, specialist_b, founder_admin)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  v_kyiv_id BIGINT;
  v_cat_id  SMALLINT;
  v_client  UUID := '11111111-1111-4111-8111-111111111111';
  v_spec_a  UUID := '22222222-2222-4222-8222-222222222222';
  v_spec_b  UUID := '33333333-3333-4333-8333-333333333333';
  v_admin   UUID := '44444444-4444-4444-8444-444444444444';
BEGIN
  SELECT id INTO v_kyiv_id FROM public.ua_settlements WHERE name_uk = 'Київ' LIMIT 1;
  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'handyman' LIMIT 1;

  INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_client, 'authenticated', 'authenticated', 'client@test.ua', '{}', '{}', now() - INTERVAL '48 hours', now()),
    (v_spec_a, 'authenticated', 'authenticated', 'spec_a@test.ua', '{}', '{}', now() - INTERVAL '48 hours', now()),
    (v_spec_b, 'authenticated', 'authenticated', 'spec_b@test.ua', '{}', '{}', now() - INTERVAL '48 hours', now()),
    (v_admin,  'authenticated', 'authenticated', 'admin@test.ua',  '{}', '{}', now() - INTERVAL '48 hours', now());

  INSERT INTO public.profiles (id, full_name, phone_public, phone_hash, is_phone_verified, default_settlement_id, created_at)
  VALUES
    (v_client, 'Олена Замовниця', '+380671111111', 'hash_client_1', true, v_kyiv_id, now() - INTERVAL '48 hours'),
    (v_spec_a, 'Максим Сантехнік', '+380502222222', 'hash_spec_a', true, v_kyiv_id, now() - INTERVAL '48 hours'),
    (v_spec_b, 'Іван Електрик',    '+380503333333', 'hash_spec_b', true, v_kyiv_id, now() - INTERVAL '48 hours'),
    (v_admin,  'Адмін Фаундер',    '+380504444444', 'hash_admin',  true, v_kyiv_id, now() - INTERVAL '48 hours');

  INSERT INTO public.admin_roles (user_id, role) VALUES (v_admin, 'super_admin');

  INSERT INTO public.specialist_profiles (
    user_id, specialist_type, display_name, tax_id_type, tax_id_public,
    is_verified, base_settlement_id, base_location, service_radius_km
  ) VALUES
    (v_spec_a, 'fop', 'Максим Коваленко', 'rnokpp', NULL, true, v_kyiv_id,
      extensions.ST_SetSRID(extensions.ST_MakePoint(30.5234, 50.4501), 4326)::extensions.GEOGRAPHY, 25),
    (v_spec_b, 'company', 'ТОВ «ЕлектроДім»', 'edrpou', '43219876', true, v_kyiv_id,
      extensions.ST_SetSRID(extensions.ST_MakePoint(30.5000, 50.4600), 4326)::extensions.GEOGRAPHY, 25);

  INSERT INTO public.specialist_categories (specialist_id, category_id, price_from, pricing_type)
  VALUES
    (v_spec_a, v_cat_id, 600, 'fixed'),
    (v_spec_b, v_cat_id, 900, 'fixed');

  -- Insert a FOP KYC request containing private RNOKPP
  INSERT INTO public.verification_requests (
    user_id, specialist_type, tax_id_type, tax_id_private,
    document_type, document_hash, status
  ) VALUES (
    v_spec_a, 'fop', 'rnokpp', '3145609821',
    'id_card', 'doc_hash_spec_a', 'pending'
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 2. Custom Access Token Hook & Emergency Override Rollback Tests
-- -----------------------------------------------------------------------------
SELECT extensions.is(
  public.custom_access_token_hook(
    jsonb_build_object(
      'user_id', '44444444-4444-4444-8444-444444444444',
      'claims', jsonb_build_object('app_metadata', '{}'::JSONB)
    )
  ) -> 'claims' -> 'app_metadata' ->> 'admin_role',
  'super_admin',
  'custom_access_token_hook injects app_metadata.admin_role = super_admin'
);

-- Test admin_use_roles_table_override = false (no JWT claim => is_super_admin = false)
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  public.is_super_admin(),
  false,
  'Without JWT claim and with override flag OFF, is_super_admin() is false'
);

-- Flip SQL-only emergency override ON as postgres, then re-test as admin without JWT claim
RESET ROLE;
UPDATE public.feature_flags SET enabled = true WHERE key = 'admin_use_roles_table_override';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  public.is_super_admin(),
  true,
  'Emergency SQL override enables is_super_admin() fallback to admin_roles when Hook fails'
);

RESET ROLE;
UPDATE public.feature_flags SET enabled = false WHERE key = 'admin_use_roles_table_override';

-- -----------------------------------------------------------------------------
-- 3. PII & RLS Security Tests as Authenticated Users
-- -----------------------------------------------------------------------------

-- Switch to Client
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated","app_metadata":{}}', true);

-- Client cannot scrape other users' profiles.phone_public directly
SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.profiles WHERE id = '22222222-2222-4222-8222-222222222222'),
  0,
  'RLS blocks direct SELECT of another user profile (prevents phone_public scraping)'
);

-- Client cannot read specialist FOP private RNOKPP in verification_requests
SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.verification_requests),
  0,
  'RLS blocks client from reading another user verification_requests / tax_id_private (RNOKPP)'
);

-- Client cannot escalate themselves into admin_roles
SELECT extensions.throws_ok(
  $$INSERT INTO public.admin_roles (user_id, role) VALUES ('11111111-1111-4111-8111-111111111111', 'super_admin')$$,
  '42501',
  NULL,
  'RLS blocks privilege escalation into admin_roles'
);

-- Client cannot tamper with system column profiles.is_banned
SELECT extensions.throws_ok(
  $$UPDATE public.profiles SET is_banned = true WHERE id = '11111111-1111-4111-8111-111111111111'$$,
  'P0001',
  NULL,
  'BEFORE UPDATE trigger blocks tampering with profiles.is_banned'
);

-- Client creates a tender with private phone & exact address
SELECT extensions.ok(
  (public.create_tender_order(
    p_category_id := (SELECT id FROM public.categories WHERE slug = 'handyman'),
    p_title := 'Заміна змішувача на кухні',
    p_description := 'Потрібно замінити старий змішувач',
    p_service_mode := 'at_client',
    p_settlement_id := (SELECT id FROM public.ua_settlements WHERE name_uk = 'Київ'),
    p_district_name := 'Оболонський район',
    p_budget_from := 800,
    p_budget_to := 1400,
    p_contact_phone := '+380671111111',
    p_exact_address := 'пр-т Івасюка, 24',
    p_apartment_details := 'кв. 45',
    p_photo_paths := ARRAY['a.webp', 'b.webp', 'c.webp']
  ) ->> 'status') = 'open',
  'create_tender_order atomically creates open tender + private details + 3 initial photos'
);

-- 4th initial photo rejected by RPC guard
SELECT extensions.throws_ok(
  $$SELECT public.create_tender_order(
    p_category_id := (SELECT id FROM public.categories WHERE slug = 'handyman'),
    p_title := 'Забагато фото в заявці',
    p_description := 'Тест',
    p_service_mode := 'at_client',
    p_settlement_id := (SELECT id FROM public.ua_settlements WHERE name_uk = 'Київ'),
    p_contact_phone := '+380671111111',
    p_photo_paths := ARRAY['1.webp','2.webp','3.webp','4.webp']
  )$$,
  'P0001',
  NULL,
  'create_tender_order enforces max 3 initial photos limit'
);

-- Switch to Specialist A (NOT yet assigned!) -> verify order_private_details is INVISIBLE
SELECT set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.order_private_details),
  0,
  'Unassigned specialist CANNOT read client phone/address in order_private_details'
);

-- Specialist A sees the open tender via search_open_tenders and submits proposal
SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.search_open_tenders()),
  1,
  'search_open_tenders returns open tender without exposing private details'
);

SELECT extensions.ok(
  (public.submit_proposal(
    p_order_id := (SELECT order_id FROM public.search_open_tenders() LIMIT 1),
    p_price_amount := 950,
    p_pricing_type := 'fixed',
    p_estimated_duration := '2 год',
    p_message := 'Маю досвід 8 років, приїду завтра вранці з інструментом.'
  ) ->> 'status') = 'pending',
  'Specialist A submits proposal on open tender'
);

-- Client accepts Specialist A proposal -> order becomes assigned & conversation opens
SELECT set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  public.accept_proposal(
    (SELECT id FROM public.proposals LIMIT 1)
  ) ->> 'status',
  'assigned',
  'Client accepts proposal -> order transitions to assigned'
);

-- Now Specialist A CAN read order_private_details, while Specialist B STILL CANNOT!
SELECT set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  (SELECT exact_address FROM public.order_private_details LIMIT 1),
  'пр-т Івасюка, 24',
  'Assigned specialist CAN read client exact_address in order_private_details'
);

SELECT set_config('request.jwt.claims', '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.order_private_details),
  0,
  'Other specialist B STILL cannot read order_private_details'
);

-- -----------------------------------------------------------------------------
-- 4. Portfolio Hard Limit (10 photos) & Soft Review / Account Deletion Tests
-- -----------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated","app_metadata":{}}', true);

INSERT INTO public.portfolio_items (specialist_id, image_path, sort_order)
SELECT '22222222-2222-4222-8222-222222222222', 'portfolio/' || g || '.webp', g
FROM generate_series(1, 10) AS g;

SELECT extensions.throws_ok(
  $$INSERT INTO public.portfolio_items (specialist_id, image_path, sort_order)
    VALUES ('22222222-2222-4222-8222-222222222222', 'portfolio/11.webp', 11)$$,
  'P0001',
  NULL,
  'trg_portfolio_limit blocks 11th portfolio photo (ERR_PORTFOLIO_LIMIT_EXCEEDED)'
);

-- Test Chat -> Account Deletion -> Read-only chat & 30d cooldown
SELECT set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated","app_metadata":{}}', true);

SELECT public.send_chat_message(
  (SELECT id FROM public.conversations LIMIT 1),
  'Чекаю завтра о 10:00!',
  'order-attachments/chat-photo-1.webp'
);

-- Verify order_media_gallery surfaces chat attachment in order details!
SELECT extensions.is(
  (SELECT COUNT(*)::INTEGER FROM public.order_media_gallery WHERE source_type = 'chat_message'),
  1,
  'order_media_gallery surfaces chat photo attachment for order details (C-09/C-10/P-07)'
);

-- Test log_contact_reveal -> confirm_followup_order -> expired(7d) -> soft review (0.35) + duplicate block!
SELECT extensions.is(
  public.log_contact_reveal('22222222-2222-4222-8222-222222222222', 'phone') ->> 'phone_public',
  '+380502222222',
  'log_contact_reveal returns specialist open phone_public and records lead'
);

SELECT extensions.is(
  public.confirm_followup_order(
    (SELECT id FROM public.contact_reveals LIMIT 1),
    (SELECT id FROM public.categories WHERE slug = 'handyman'),
    'Ремонт крана після дзвінка',
    CURRENT_DATE
  ) ->> 'status',
  'pending_confirmation',
  'confirm_followup_order creates direct_followup in pending_confirmation'
);

-- Simulate 7-day expiry of direct_followup as postgres, then client leaves soft review (weight 0.35)
RESET ROLE;
UPDATE public.orders
SET status = 'expired', expires_at = now() - INTERVAL '1 hour'
WHERE order_type = 'direct_followup';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.is(
  public.submit_review(
    (SELECT id FROM public.orders WHERE order_type = 'direct_followup' LIMIT 1),
    4::SMALLINT, NULL, NULL, NULL, 'Якісна робота після дзвінка'
  ) ->> 'rating_weight',
  '0.35',
  'submit_review on expired direct_followup creates soft review with weight 0.35'
);

-- Create a second expired direct_followup to same specialist and verify phone_hash blocks 2nd soft review!
SELECT public.log_contact_reveal('22222222-2222-4222-8222-222222222222', 'telegram');
SELECT public.confirm_followup_order(
  (SELECT id FROM public.contact_reveals WHERE channel = 'telegram' LIMIT 1),
  (SELECT id FROM public.categories WHERE slug = 'handyman'),
  'Другий дзвінок того самого клієнта',
  CURRENT_DATE
);
RESET ROLE;
UPDATE public.orders SET status = 'expired' WHERE order_type = 'direct_followup' AND status = 'pending_confirmation';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"11111111-1111-4111-8111-111111111111","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.throws_ok(
  $$SELECT public.submit_review(
    (SELECT id FROM public.orders WHERE order_type = 'direct_followup' AND title = 'Другий дзвінок того самого клієнта' LIMIT 1),
    5::SMALLINT
  )$$,
  'P0001',
  NULL,
  'Duplicate soft review from same phone_hash to same specialist is blocked'
);

-- Client requests account deletion -> conversation becomes read-only
SELECT public.request_account_deletion('Тест видалення');

SELECT set_config('request.jwt.claims', '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated","app_metadata":{}}', true);

SELECT extensions.throws_ok(
  $$SELECT public.send_chat_message((SELECT id FROM public.conversations LIMIT 1), 'Привіт після видалення', NULL)$$,
  'P0001',
  NULL,
  'Sending message into read-only chat after participant deletion throws ERR_CONVERSATION_READ_ONLY'
);

SELECT * FROM extensions.finish();
ROLLBACK;
