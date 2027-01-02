-- =============================================================================
-- Migration 0005: All 15 Canonical RPCs + Order Media View (docs/05 & TaskRabbit chat-photo pattern)
-- =============================================================================

-- Read-only security_invoker view surfacing both order_attachments AND chat message photos
-- for order details screens (C-09, C-10, P-07) without inflating the 5-item order_attachments cap.
CREATE OR REPLACE VIEW public.order_media_gallery
WITH (security_invoker = true) AS
SELECT
  oa.order_id,
  oa.id AS source_id,
  'order_attachment'::TEXT AS source_type,
  oa.stage::TEXT AS stage,
  oa.file_path,
  oa.uploaded_by AS actor_id,
  oa.created_at
FROM public.order_attachments oa
UNION ALL
SELECT
  c.order_id,
  m.id AS source_id,
  'chat_message'::TEXT AS source_type,
  'chat'::TEXT AS stage,
  m.attachment_path AS file_path,
  m.sender_id AS actor_id,
  m.created_at
FROM public.messages m
JOIN public.conversations c ON c.id = m.conversation_id
WHERE m.attachment_path IS NOT NULL;

-- Helper: recalculate specialist Bayesian weighted rating (verified=1.00, soft=0.35)
CREATE OR REPLACE FUNCTION public.recalculate_specialist_rating(p_specialist_id UUID)
RETURNS NUMERIC(3,2)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_weighted_sum   NUMERIC := 0;
  v_total_weight   NUMERIC := 0;
  v_total_count    INTEGER := 0;
  v_verified_count INTEGER := 0;
  v_rating_avg     NUMERIC(3,2) := 0.00;
BEGIN
  SELECT
    COALESCE(SUM(r.rating_overall * r.rating_weight), 0),
    COALESCE(SUM(r.rating_weight), 0),
    COUNT(*),
    COUNT(*) FILTER (WHERE r.is_verified_order = true)
  INTO v_weighted_sum, v_total_weight, v_total_count, v_verified_count
  FROM public.reviews r
  WHERE r.target_user_id = p_specialist_id
    AND r.is_hidden = false;

  IF v_total_count > 0 THEN
    -- Prior mean = 4.50, prior weight = 3.00
    v_rating_avg := ROUND((3.00 * 4.50 + v_weighted_sum) / (3.00 + v_total_weight), 2);
  END IF;

  UPDATE public.specialist_profiles
  SET rating_avg = v_rating_avg,
      reviews_count = v_total_count,
      verified_reviews_count = v_verified_count,
      updated_at = now()
  WHERE user_id = p_specialist_id;

  RETURN v_rating_avg;
END;
$$;

-- -----------------------------------------------------------------------------
-- 1. Public Specialist Search (SECURITY DEFINER — avoids per-row RLS on PostGIS)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.search_specialists(
  p_category_id    SMALLINT             DEFAULT NULL,
  p_settlement_id  BIGINT               DEFAULT NULL,
  p_lat            DOUBLE PRECISION     DEFAULT NULL,
  p_lng            DOUBLE PRECISION     DEFAULT NULL,
  p_radius_km      SMALLINT             DEFAULT 25,
  p_service_mode   public.service_mode  DEFAULT NULL,
  p_query          TEXT                 DEFAULT NULL,
  p_verified_only  BOOLEAN              DEFAULT false,
  p_min_rating     NUMERIC(3,2)         DEFAULT NULL,
  p_sort           TEXT                 DEFAULT 'rating',
  p_limit          SMALLINT             DEFAULT 20,
  p_offset         INTEGER              DEFAULT 0
) RETURNS TABLE (
  user_id                UUID,
  display_name           TEXT,
  specialist_type        public.specialist_type,
  tax_id_public          TEXT,
  is_verified            BOOLEAN,
  is_pro                 BOOLEAN,
  rating_avg             NUMERIC(3,2),
  reviews_count          INTEGER,
  verified_reviews_count INTEGER,
  price_from             INTEGER,
  distance_km            NUMERIC(6,2),
  avatar_url             TEXT,
  base_settlement_name   TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_origin       extensions.GEOGRAPHY(Point, 4326);
  v_pro_boost    BOOLEAN := false;
  v_caller_id    UUID := auth.uid();
  v_safe_limit   SMALLINT := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
  v_safe_offset  INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF p_lat IS NOT NULL AND p_lng IS NOT NULL THEN
    v_origin := extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.GEOGRAPHY;
  ELSIF p_settlement_id IS NOT NULL THEN
    SELECT s.center_point INTO v_origin FROM public.ua_settlements s WHERE s.id = p_settlement_id;
  END IF;

  SELECT COALESCE(enabled, false) INTO v_pro_boost
  FROM public.feature_flags WHERE key = 'pro_promotions_enabled';

  RETURN QUERY
  SELECT
    sp.user_id,
    sp.display_name,
    sp.specialist_type,
    CASE WHEN sp.specialist_type = 'company' THEN sp.tax_id_public ELSE NULL END AS tax_id_public,
    sp.is_verified,
    (sp.is_pro AND (sp.pro_until IS NULL OR sp.pro_until > now())) AS is_pro,
    sp.rating_avg,
    sp.reviews_count,
    sp.verified_reviews_count,
    (
      SELECT MIN(sc.price_from)
      FROM public.specialist_categories sc
      WHERE sc.specialist_id = sp.user_id
        AND (p_category_id IS NULL OR sc.category_id = p_category_id)
    ) AS price_from,
    CASE
      WHEN v_origin IS NOT NULL THEN ROUND((extensions.ST_Distance(sp.base_location, v_origin) / 1000.0)::NUMERIC, 2)
      ELSE NULL
    END AS distance_km,
    p.avatar_url,
    us.name_uk AS base_settlement_name
  FROM public.specialist_profiles sp
  JOIN public.profiles p ON p.id = sp.user_id
  LEFT JOIN public.ua_settlements us ON us.id = sp.base_settlement_id
  WHERE sp.is_active = true
    AND p.deleted_at IS NULL
    AND p.is_banned = false
    AND (v_caller_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.blocked_users b
      WHERE (b.blocker_id = v_caller_id AND b.blocked_id = sp.user_id)
         OR (b.blocker_id = sp.user_id AND b.blocked_id = v_caller_id)
    ))
    AND (p_category_id IS NULL OR EXISTS (
      SELECT 1 FROM public.specialist_categories sc
      WHERE sc.specialist_id = sp.user_id AND sc.category_id = p_category_id
    ))
    AND (p_service_mode IS NULL OR p_service_mode = ANY(sp.service_modes))
    AND (NOT COALESCE(p_verified_only, false) OR sp.is_verified = true)
    AND (p_min_rating IS NULL OR sp.rating_avg >= p_min_rating)
    AND (p_query IS NULL OR trim(p_query) = '' OR sp.display_name ILIKE '%' || trim(p_query) || '%' OR COALESCE(sp.bio, '') ILIKE '%' || trim(p_query) || '%')
    AND (
      v_origin IS NULL
      OR p_service_mode = 'online'
      OR 'online'::public.service_mode = ANY(sp.service_modes)
      OR extensions.ST_DWithin(sp.base_location, v_origin, COALESCE(p_radius_km, 25) * 1000.0)
    )
  ORDER BY
    CASE WHEN v_pro_boost AND sp.is_pro AND (sp.pro_until IS NULL OR sp.pro_until > now()) THEN 0 ELSE 1 END ASC,
    CASE WHEN p_sort = 'distance' AND v_origin IS NOT NULL THEN extensions.ST_Distance(sp.base_location, v_origin) END ASC NULLS LAST,
    CASE WHEN p_sort = 'price_asc' THEN (
      SELECT MIN(sc.price_from) FROM public.specialist_categories sc WHERE sc.specialist_id = sp.user_id
    ) END ASC NULLS LAST,
    sp.rating_avg DESC,
    sp.verified_reviews_count DESC
  LIMIT v_safe_limit OFFSET v_safe_offset;
END;
$$;

-- -----------------------------------------------------------------------------
-- 2. Open Tenders Feed for Specialists (SECURITY DEFINER — NEVER joins order_private_details)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.search_open_tenders(
  p_category_ids      SMALLINT[]          DEFAULT NULL,
  p_settlement_id     BIGINT              DEFAULT NULL,
  p_lat               DOUBLE PRECISION    DEFAULT NULL,
  p_lng               DOUBLE PRECISION    DEFAULT NULL,
  p_radius_km         SMALLINT            DEFAULT 25,
  p_service_mode      public.service_mode DEFAULT NULL,
  p_cursor_created_at TIMESTAMPTZ         DEFAULT NULL,
  p_cursor_id         UUID                DEFAULT NULL,
  p_limit             SMALLINT            DEFAULT 20
) RETURNS TABLE (
  order_id          UUID,
  category_id       SMALLINT,
  title             TEXT,
  description       TEXT,
  service_mode      public.service_mode,
  settlement_name   TEXT,
  district_name     TEXT,
  budget_from       INTEGER,
  budget_to         INTEGER,
  pricing_type      public.pricing_type,
  proposals_count   SMALLINT,
  preview_photo     TEXT,
  already_proposed  BOOLEAN,
  created_at        TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_origin     extensions.GEOGRAPHY(Point, 4326);
  v_caller_id  UUID := auth.uid();
  v_safe_limit SMALLINT := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
BEGIN
  IF p_lat IS NOT NULL AND p_lng IS NOT NULL THEN
    v_origin := extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.GEOGRAPHY;
  ELSIF p_settlement_id IS NOT NULL THEN
    SELECT s.center_point INTO v_origin FROM public.ua_settlements s WHERE s.id = p_settlement_id;
  END IF;

  RETURN QUERY
  SELECT
    o.id AS order_id,
    o.category_id,
    o.title,
    o.description,
    o.service_mode,
    us.name_uk AS settlement_name,
    o.district_name,
    o.budget_from,
    o.budget_to,
    o.pricing_type,
    o.proposals_count,
    (
      SELECT oa.file_path FROM public.order_attachments oa
      WHERE oa.order_id = o.id AND oa.stage = 'initial'
      ORDER BY oa.created_at ASC LIMIT 1
    ) AS preview_photo,
    (v_caller_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.proposals pr
      WHERE pr.order_id = o.id AND pr.specialist_id = v_caller_id
    )) AS already_proposed,
    o.created_at
  FROM public.orders o
  LEFT JOIN public.ua_settlements us ON us.id = o.settlement_id
  WHERE o.order_type = 'tender'
    AND o.status = 'open'
    AND (o.expires_at IS NULL OR o.expires_at > now())
    AND (v_caller_id IS NULL OR o.client_id <> v_caller_id)
    AND (p_category_ids IS NULL OR cardinality(p_category_ids) = 0 OR o.category_id = ANY(p_category_ids))
    AND (p_service_mode IS NULL OR o.service_mode = p_service_mode)
    AND (
      v_origin IS NULL
      OR o.service_mode = 'online'
      OR o.approx_location IS NULL
      OR extensions.ST_DWithin(o.approx_location, v_origin, COALESCE(p_radius_km, 25) * 1000.0)
    )
    AND (
      p_cursor_created_at IS NULL
      OR (o.created_at, o.id) < (p_cursor_created_at, COALESCE(p_cursor_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::UUID))
    )
  ORDER BY o.created_at DESC, o.id DESC
  LIMIT v_safe_limit;
END;
$$;

-- -----------------------------------------------------------------------------
-- 3. Create Tender Order (atomic orders + order_private_details + attachments)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_tender_order(
  p_category_id       SMALLINT,
  p_title             TEXT,
  p_description       TEXT,
  p_service_mode      public.service_mode,
  p_settlement_id     BIGINT,
  p_district_name     TEXT                DEFAULT NULL,
  p_approx_lat        DOUBLE PRECISION    DEFAULT NULL,
  p_approx_lng        DOUBLE PRECISION    DEFAULT NULL,
  p_budget_from       INTEGER             DEFAULT NULL,
  p_budget_to         INTEGER             DEFAULT NULL,
  p_pricing_type      public.pricing_type DEFAULT 'negotiable',
  p_preferred_date    DATE                DEFAULT NULL,
  p_contact_phone     TEXT                DEFAULT NULL,
  p_contact_telegram  TEXT                DEFAULT NULL,
  p_contact_viber     TEXT                DEFAULT NULL,
  p_exact_address     TEXT                DEFAULT NULL,
  p_apartment_details TEXT                DEFAULT NULL,
  p_access_notes      TEXT                DEFAULT NULL,
  p_photo_paths       TEXT[]              DEFAULT ARRAY[]::TEXT[]
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_client_id  UUID := auth.uid();
  v_daily_cnt  INTEGER;
  v_order_id   UUID;
  v_expires_at TIMESTAMPTZ := now() + INTERVAL '7 days';
  v_approx_geo extensions.GEOGRAPHY(Point, 4326);
  v_photo      TEXT;
BEGIN
  IF v_client_id IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація';
  END IF;

  IF COALESCE(cardinality(p_photo_paths), 0) > 3 THEN
    RAISE EXCEPTION 'ERR_INITIAL_PHOTOS_LIMIT: Максимум 3 фото при створенні заявки';
  END IF;

  SELECT COUNT(*) INTO v_daily_cnt
  FROM public.orders
  WHERE client_id = v_client_id
    AND order_type IN ('tender', 'direct')
    AND created_at > now() - INTERVAL '24 hours';

  IF v_daily_cnt >= 10 THEN
    RAISE EXCEPTION 'ERR_RATE_LIMITED: Перевищено ліміт 10 замовлень на добу';
  END IF;

  IF p_approx_lat IS NOT NULL AND p_approx_lng IS NOT NULL THEN
    v_approx_geo := extensions.ST_SetSRID(extensions.ST_MakePoint(p_approx_lng, p_approx_lat), 4326)::extensions.GEOGRAPHY;
  ELSIF p_settlement_id IS NOT NULL THEN
    SELECT center_point INTO v_approx_geo FROM public.ua_settlements WHERE id = p_settlement_id;
  END IF;

  INSERT INTO public.orders (
    order_type, status, client_id, category_id, title, description,
    service_mode, settlement_id, district_name, approx_location,
    budget_from, budget_to, pricing_type, preferred_date, expires_at
  ) VALUES (
    'tender', 'open', v_client_id, p_category_id, p_title, p_description,
    p_service_mode, p_settlement_id, p_district_name, v_approx_geo,
    p_budget_from, p_budget_to, p_pricing_type, p_preferred_date, v_expires_at
  ) RETURNING id INTO v_order_id;

  IF p_contact_phone IS NOT NULL THEN
    INSERT INTO public.order_private_details (
      order_id, contact_phone, contact_telegram, contact_viber,
      exact_address, apartment_details, access_notes
    ) VALUES (
      v_order_id, p_contact_phone, p_contact_telegram, p_contact_viber,
      p_exact_address, p_apartment_details, p_access_notes
    );
  END IF;

  IF p_photo_paths IS NOT NULL THEN
    FOREACH v_photo IN ARRAY p_photo_paths LOOP
      INSERT INTO public.order_attachments (order_id, uploaded_by, file_path, stage)
      VALUES (v_order_id, v_client_id, v_photo, 'initial');
    END LOOP;
  END IF;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by)
  VALUES (v_order_id, NULL, 'open', v_client_id);

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_type', 'tender',
    'status', 'open',
    'expires_at', v_expires_at
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 4. Create Direct Order (48h expiry, 10/day rate limit, no self-order)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_direct_order(
  p_specialist_id       UUID,
  p_category_id         SMALLINT,
  p_title               TEXT,
  p_description         TEXT,
  p_service_mode        public.service_mode,
  p_settlement_id       BIGINT,
  p_preferred_date      DATE,
  p_preferred_time_slot TEXT,
  p_budget_from         INTEGER             DEFAULT NULL,
  p_budget_to           INTEGER             DEFAULT NULL,
  p_contact_phone       TEXT                DEFAULT NULL,
  p_contact_telegram    TEXT                DEFAULT NULL,
  p_contact_viber       TEXT                DEFAULT NULL,
  p_exact_address       TEXT                DEFAULT NULL,
  p_apartment_details   TEXT                DEFAULT NULL,
  p_access_notes        TEXT                DEFAULT NULL,
  p_photo_paths         TEXT[]              DEFAULT ARRAY[]::TEXT[]
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_client_id  UUID := auth.uid();
  v_daily_cnt  INTEGER;
  v_order_id   UUID;
  v_expires_at TIMESTAMPTZ := now() + INTERVAL '48 hours';
  v_photo      TEXT;
BEGIN
  IF v_client_id IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація';
  END IF;
  IF v_client_id = p_specialist_id THEN
    RAISE EXCEPTION 'ERR_SELF_ORDER: Неможливо створити замовлення для самого себе';
  END IF;
  IF COALESCE(cardinality(p_photo_paths), 0) > 3 THEN
    RAISE EXCEPTION 'ERR_INITIAL_PHOTOS_LIMIT: Максимум 3 фото при створенні заявки';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.specialist_profiles sp
    JOIN public.profiles p ON p.id = sp.user_id
    WHERE sp.user_id = p_specialist_id AND sp.is_active = true AND p.deleted_at IS NULL AND p.is_banned = false
  ) THEN
    RAISE EXCEPTION 'ERR_SPECIALIST_UNAVAILABLE: Виконавець недоступний';
  END IF;

  SELECT COUNT(*) INTO v_daily_cnt
  FROM public.orders
  WHERE client_id = v_client_id
    AND order_type IN ('tender', 'direct')
    AND created_at > now() - INTERVAL '24 hours';

  IF v_daily_cnt >= 10 THEN
    RAISE EXCEPTION 'ERR_RATE_LIMITED: Перевищено ліміт 10 замовлень на добу';
  END IF;

  INSERT INTO public.orders (
    order_type, status, client_id, assigned_specialist_id, category_id,
    title, description, service_mode, settlement_id,
    budget_from, budget_to, preferred_date, preferred_time_slot, expires_at
  ) VALUES (
    'direct', 'requested', v_client_id, p_specialist_id, p_category_id,
    p_title, p_description, p_service_mode, p_settlement_id,
    p_budget_from, p_budget_to, p_preferred_date, p_preferred_time_slot, v_expires_at
  ) RETURNING id INTO v_order_id;

  IF p_contact_phone IS NOT NULL THEN
    INSERT INTO public.order_private_details (
      order_id, contact_phone, contact_telegram, contact_viber,
      exact_address, apartment_details, access_notes
    ) VALUES (
      v_order_id, p_contact_phone, p_contact_telegram, p_contact_viber,
      p_exact_address, p_apartment_details, p_access_notes
    );
  END IF;

  IF p_photo_paths IS NOT NULL THEN
    FOREACH v_photo IN ARRAY p_photo_paths LOOP
      INSERT INTO public.order_attachments (order_id, uploaded_by, file_path, stage)
      VALUES (v_order_id, v_client_id, v_photo, 'initial');
    END LOOP;
  END IF;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by)
  VALUES (v_order_id, NULL, 'requested', v_client_id);

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_type', 'direct',
    'status', 'requested',
    'expires_at', v_expires_at
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 5. Respond to Direct Order (accepted | declined | rescheduled)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.respond_direct_order(
  p_order_id      UUID,
  p_action        TEXT,
  p_new_date      DATE DEFAULT NULL,
  p_new_time_slot TEXT DEFAULT NULL,
  p_reason        TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid     UUID := auth.uid();
  v_order   public.orders%ROWTYPE;
  v_conv_id UUID;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.order_type <> 'direct' THEN
    RAISE EXCEPTION 'ERR_ORDER_NOT_FOUND: Пряме замовлення не знайдено';
  END IF;
  IF v_order.assigned_specialist_id <> v_uid THEN
    RAISE EXCEPTION 'ERR_FORBIDDEN: Дія дозволена лише призначеному виконавцю';
  END IF;
  IF v_order.status <> 'requested' THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Очікувався статус requested';
  END IF;

  IF p_action = 'accepted' THEN
    UPDATE public.orders SET status = 'accepted', expires_at = NULL WHERE id = p_order_id;
    INSERT INTO public.conversations (order_id, client_id, specialist_id)
    VALUES (p_order_id, v_order.client_id, v_uid)
    ON CONFLICT (order_id) DO NOTHING
    RETURNING id INTO v_conv_id;
    IF v_conv_id IS NULL THEN
      SELECT id INTO v_conv_id FROM public.conversations WHERE order_id = p_order_id;
    END IF;
  ELSIF p_action = 'declined' THEN
    UPDATE public.orders SET status = 'declined', expires_at = NULL WHERE id = p_order_id;
  ELSIF p_action = 'rescheduled' THEN
    UPDATE public.orders
    SET status = 'rescheduled',
        preferred_date = COALESCE(p_new_date, preferred_date),
        preferred_time_slot = COALESCE(p_new_time_slot, preferred_time_slot),
        expires_at = now() + INTERVAL '24 hours'
    WHERE id = p_order_id;
  ELSE
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Невідома дія %', p_action;
  END IF;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by, reason)
  VALUES (p_order_id, v_order.status, p_action::public.order_status, v_uid, p_reason);

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'status', p_action,
    'conversation_id', v_conv_id
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Submit Proposal (5/day/specialist rate limit)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_proposal(
  p_order_id           UUID,
  p_price_amount       INTEGER,
  p_pricing_type       public.pricing_type,
  p_estimated_duration TEXT,
  p_message            TEXT
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid         UUID := auth.uid();
  v_order       public.orders%ROWTYPE;
  v_daily_cnt   INTEGER;
  v_proposal_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.order_type <> 'tender' OR v_order.status <> 'open' THEN
    RAISE EXCEPTION 'ERR_ORDER_NOT_OPEN: Тендер уже закритий або виконавця обрано';
  END IF;
  IF v_order.client_id = v_uid THEN
    RAISE EXCEPTION 'ERR_SELF_ORDER: Неможливо подати пропозицію на власний тендер';
  END IF;

  SELECT COUNT(*) INTO v_daily_cnt
  FROM public.proposals
  WHERE specialist_id = v_uid AND created_at > now() - INTERVAL '24 hours';

  IF v_daily_cnt >= 5 THEN
    RAISE EXCEPTION 'ERR_RATE_LIMITED: Перевищено ліміт 5 пропозицій на добу';
  END IF;

  BEGIN
    INSERT INTO public.proposals (order_id, specialist_id, price_amount, pricing_type, estimated_duration, message)
    VALUES (p_order_id, v_uid, p_price_amount, p_pricing_type, p_estimated_duration, p_message)
    RETURNING id INTO v_proposal_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'ERR_DUPLICATE_PROPOSAL: Ви вже подали пропозицію на цей тендер';
  END;

  UPDATE public.orders SET proposals_count = proposals_count + 1 WHERE id = p_order_id;

  RETURN jsonb_build_object('proposal_id', v_proposal_id, 'order_id', p_order_id, 'status', 'pending');
END;
$$;

-- -----------------------------------------------------------------------------
-- 7. Withdraw Proposal (SECURITY INVOKER)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.withdraw_proposal(
  p_proposal_id UUID
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
  v_updated UUID;
BEGIN
  UPDATE public.proposals
  SET status = 'withdrawn'
  WHERE id = p_proposal_id AND specialist_id = auth.uid() AND status = 'pending'
  RETURNING id INTO v_updated;

  IF v_updated IS NULL THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Неможливо відкликати пропозицію';
  END IF;

  RETURN jsonb_build_object('proposal_id', v_updated, 'status', 'withdrawn');
END;
$$;

-- -----------------------------------------------------------------------------
-- 8. Accept Proposal (SELECT ... FOR UPDATE + atomic conversation creation)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.accept_proposal(
  p_proposal_id UUID
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid           UUID := auth.uid();
  v_prop          public.proposals%ROWTYPE;
  v_order         public.orders%ROWTYPE;
  v_conv_id       UUID;
  v_rejected_cnt  INTEGER;
BEGIN
  SELECT * INTO v_prop FROM public.proposals WHERE id = p_proposal_id;
  IF NOT FOUND OR v_prop.status <> 'pending' THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Пропозиція недоступна';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_prop.order_id FOR UPDATE;
  IF v_order.client_id <> v_uid THEN
    RAISE EXCEPTION 'ERR_FORBIDDEN: Лише замовник може обрати виконавця';
  END IF;
  IF v_order.order_type <> 'tender' OR v_order.status <> 'open' THEN
    RAISE EXCEPTION 'ERR_ORDER_NOT_OPEN: Тендер уже не відкритий';
  END IF;

  UPDATE public.orders
  SET status = 'assigned',
      assigned_specialist_id = v_prop.specialist_id,
      expires_at = NULL
  WHERE id = v_order.id;

  UPDATE public.proposals SET status = 'accepted' WHERE id = v_prop.id;

  WITH rejected AS (
    UPDATE public.proposals
    SET status = 'rejected'
    WHERE order_id = v_order.id AND id <> v_prop.id AND status = 'pending'
    RETURNING id
  )
  SELECT COUNT(*) INTO v_rejected_cnt FROM rejected;

  INSERT INTO public.conversations (order_id, client_id, specialist_id)
  VALUES (v_order.id, v_order.client_id, v_prop.specialist_id)
  ON CONFLICT (order_id) DO NOTHING
  RETURNING id INTO v_conv_id;

  IF v_conv_id IS NULL THEN
    SELECT id INTO v_conv_id FROM public.conversations WHERE order_id = v_order.id;
  END IF;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by)
  VALUES (v_order.id, 'open', 'assigned', v_uid);

  RETURN jsonb_build_object(
    'order_id', v_order.id,
    'status', 'assigned',
    'assigned_specialist_id', v_prop.specialist_id,
    'conversation_id', v_conv_id,
    'rejected_proposals_count', v_rejected_cnt
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 9. Transition Order Status (strict per-order_type state machine)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.transition_order_status(
  p_order_id  UUID,
  p_to_status public.order_status,
  p_reason    TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid   UUID := auth.uid();
  v_order public.orders%ROWTYPE;
  v_ok    BOOLEAN := false;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ERR_ORDER_NOT_FOUND: Замовлення не знайдено';
  END IF;
  IF v_order.client_id <> v_uid AND v_order.assigned_specialist_id <> v_uid AND NOT public.is_moderator() THEN
    RAISE EXCEPTION 'ERR_FORBIDDEN: Немає прав на зміну статусу';
  END IF;

  IF v_order.order_type = 'tender' THEN
    v_ok := (v_order.status = 'open' AND p_to_status IN ('cancelled', 'expired'))
         OR (v_order.status = 'assigned' AND p_to_status IN ('in_progress', 'cancelled', 'disputed'))
         OR (v_order.status = 'in_progress' AND p_to_status IN ('completed', 'disputed'))
         OR (v_order.status = 'disputed' AND public.is_moderator() AND p_to_status IN ('completed', 'cancelled'));
  ELSIF v_order.order_type = 'direct' THEN
    v_ok := (v_order.status = 'requested' AND p_to_status IN ('cancelled', 'expired'))
         OR (v_order.status = 'rescheduled' AND p_to_status IN ('accepted', 'cancelled', 'expired'))
         OR (v_order.status = 'accepted' AND p_to_status IN ('in_progress', 'cancelled', 'disputed'))
         OR (v_order.status = 'in_progress' AND p_to_status IN ('completed', 'disputed'))
         OR (v_order.status = 'disputed' AND public.is_moderator() AND p_to_status IN ('completed', 'cancelled'));
  ELSIF v_order.order_type = 'direct_followup' THEN
    v_ok := (v_order.status = 'confirmed' AND p_to_status = 'completed');
  END IF;

  IF NOT v_ok THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Перехід % -> % заборонено для %', v_order.status, p_to_status, v_order.order_type;
  END IF;

  UPDATE public.orders
  SET status = p_to_status,
      completed_at = CASE WHEN p_to_status = 'completed' THEN now() ELSE completed_at END
  WHERE id = p_order_id;

  IF p_to_status = 'accepted' AND v_order.order_type = 'direct' THEN
    INSERT INTO public.conversations (order_id, client_id, specialist_id)
    VALUES (p_order_id, v_order.client_id, v_order.assigned_specialist_id)
    ON CONFLICT (order_id) DO NOTHING;
  END IF;

  IF p_to_status = 'completed' AND v_order.assigned_specialist_id IS NOT NULL THEN
    UPDATE public.specialist_profiles
    SET completed_orders_count = completed_orders_count + 1
    WHERE user_id = v_order.assigned_specialist_id;
  END IF;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by, reason)
  VALUES (p_order_id, v_order.status, p_to_status, v_uid, p_reason);

  RETURN jsonb_build_object('order_id', p_order_id, 'status', p_to_status);
END;
$$;

-- -----------------------------------------------------------------------------
-- 10. Log Contact Reveal (20/hr rate limit + returns open specialist contacts)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.log_contact_reveal(
  p_specialist_id UUID,
  p_channel       public.contact_channel DEFAULT 'phone'
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid        UUID := auth.uid();
  v_hourly_cnt INTEGER;
  v_reveal_id  UUID;
  v_phone      TEXT;
  v_tg         TEXT;
  v_viber      TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація для перегляду контактів';
  END IF;
  IF v_uid = p_specialist_id THEN
    RAISE EXCEPTION 'ERR_SELF_REVEAL: Неможливо фіксувати перегляд власних контактів';
  END IF;

  SELECT COUNT(*) INTO v_hourly_cnt
  FROM public.contact_reveals
  WHERE client_id = v_uid AND created_at > now() - INTERVAL '1 hour';

  IF v_hourly_cnt >= 20 THEN
    RAISE EXCEPTION 'ERR_RATE_LIMITED: Перевищено ліміт 20 переглядів контактів на годину';
  END IF;

  SELECT p.phone_public, p.telegram_username, p.viber_phone
  INTO v_phone, v_tg, v_viber
  FROM public.profiles p
  JOIN public.specialist_profiles sp ON sp.user_id = p.id
  WHERE p.id = p_specialist_id AND sp.is_active = true AND p.deleted_at IS NULL AND p.is_banned = false;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'ERR_SPECIALIST_UNAVAILABLE: Профіль виконавця недоступний';
  END IF;

  INSERT INTO public.contact_reveals (client_id, specialist_id, channel)
  VALUES (v_uid, p_specialist_id, p_channel)
  RETURNING id INTO v_reveal_id;

  RETURN jsonb_build_object(
    'contact_reveal_id', v_reveal_id,
    'phone_public', v_phone,
    'telegram_username', v_tg,
    'viber_phone', v_viber
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 11. Confirm Follow-up Order (entry point for direct_followup)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.confirm_followup_order(
  p_contact_reveal_id UUID,
  p_category_id       SMALLINT,
  p_title             TEXT,
  p_service_date      DATE DEFAULT CURRENT_DATE
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid        UUID := auth.uid();
  v_reveal     public.contact_reveals%ROWTYPE;
  v_order_id   UUID;
  v_expires_at TIMESTAMPTZ := now() + INTERVAL '7 days';
BEGIN
  SELECT * INTO v_reveal FROM public.contact_reveals WHERE id = p_contact_reveal_id;
  IF NOT FOUND OR v_reveal.client_id <> v_uid THEN
    RAISE EXCEPTION 'ERR_FORBIDDEN: Недійсний contact_reveal';
  END IF;

  BEGIN
    INSERT INTO public.orders (
      order_type, status, client_id, assigned_specialist_id, category_id,
      title, preferred_date, referral_contact_reveal_id, expires_at
    ) VALUES (
      'direct_followup', 'pending_confirmation', v_uid, v_reveal.specialist_id, p_category_id,
      p_title, p_service_date, p_contact_reveal_id, v_expires_at
    ) RETURNING id INTO v_order_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'ERR_DUPLICATE_FOLLOWUP: Запит підтвердження за цим контактом уже існує';
  END;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by)
  VALUES (v_order_id, NULL, 'pending_confirmation', v_uid);

  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'order_type', 'direct_followup',
    'status', 'pending_confirmation',
    'expires_at', v_expires_at
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 12. Respond to Follow-up Order (confirmed | rejected)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.respond_followup_order(
  p_order_id UUID,
  p_decision TEXT,
  p_reason   TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid   UUID := auth.uid();
  v_order public.orders%ROWTYPE;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.order_type <> 'direct_followup' THEN
    RAISE EXCEPTION 'ERR_ORDER_NOT_FOUND: Запит direct_followup не знайдено';
  END IF;
  IF v_order.assigned_specialist_id <> v_uid THEN
    RAISE EXCEPTION 'ERR_FORBIDDEN: Дія дозволена лише призначеному виконавцю';
  END IF;
  IF v_order.status <> 'pending_confirmation' THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Очікувався статус pending_confirmation';
  END IF;
  IF p_decision NOT IN ('confirmed', 'rejected') THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Невірне рішення %', p_decision;
  END IF;

  UPDATE public.orders
  SET status = p_decision::public.order_status,
      expires_at = NULL
  WHERE id = p_order_id;

  INSERT INTO public.order_status_history (order_id, from_status, to_status, changed_by, reason)
  VALUES (p_order_id, 'pending_confirmation', p_decision::public.order_status, v_uid, p_reason);

  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'status', p_decision,
    'review_unlocked', (p_decision = 'confirmed')
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 13. Send Chat Message (60/min rate limit, anti-phishing regex, read-only guard)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.send_chat_message(
  p_conversation_id UUID,
  p_body            TEXT DEFAULT NULL,
  p_attachment_path TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid         UUID := auth.uid();
  v_conv        public.conversations%ROWTYPE;
  v_sender_name TEXT;
  v_min_cnt     INTEGER;
  v_clean_body  TEXT := NULLIF(trim(COALESCE(p_body, '')), '');
  v_msg_id      UUID;
  v_created_at  TIMESTAMPTZ;
  v_payload     JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація';
  END IF;

  SELECT * INTO v_conv FROM public.conversations WHERE id = p_conversation_id;
  IF NOT FOUND OR (v_conv.client_id <> v_uid AND v_conv.specialist_id <> v_uid) THEN
    RAISE EXCEPTION 'ERR_FORBIDDEN: Ви не є учасником цієї розмови';
  END IF;
  IF v_conv.is_read_only THEN
    RAISE EXCEPTION 'ERR_CONVERSATION_READ_ONLY: Чат доступний лише для читання';
  END IF;

  IF v_clean_body IS NULL AND p_attachment_path IS NULL THEN
    RAISE EXCEPTION 'ERR_MESSAGE_VALIDATION: Повідомлення не може бути порожнім';
  END IF;
  IF v_clean_body IS NOT NULL AND char_length(v_clean_body) > 2000 THEN
    RAISE EXCEPTION 'ERR_MESSAGE_VALIDATION: Повідомлення перевищує 2000 символів';
  END IF;
  IF v_clean_body IS NOT NULL AND v_clean_body ~* '(bit\.ly|tinyurl\.com|t\.co|cutt\.ly|rb\.gy|clck\.ru|olx-[a-z0-9-]+\.[a-z]+|novaposhta-[a-z0-9-]+\.[a-z]+)' THEN
    RAISE EXCEPTION 'ERR_MESSAGE_VALIDATION: Повідомлення містить заборонене спам/фішинг посилання';
  END IF;

  SELECT COUNT(*) INTO v_min_cnt
  FROM public.messages
  WHERE sender_id = v_uid AND created_at > now() - INTERVAL '1 minute';

  IF v_min_cnt >= 60 THEN
    RAISE EXCEPTION 'ERR_RATE_LIMITED: Перевищено ліміт 60 повідомлень на хвилину';
  END IF;

  SELECT full_name INTO v_sender_name FROM public.profiles WHERE id = v_uid;

  INSERT INTO public.messages (conversation_id, sender_id, sender_display_name, body, attachment_path)
  VALUES (p_conversation_id, v_uid, COALESCE(v_sender_name, 'Користувач'), v_clean_body, p_attachment_path)
  RETURNING id, created_at INTO v_msg_id, v_created_at;

  UPDATE public.conversations
  SET last_message_at = v_created_at,
      last_message_preview = LEFT(COALESCE(v_clean_body, '[Вкладення]'), 140)
  WHERE id = p_conversation_id;

  v_payload := jsonb_build_object(
    'id', v_msg_id,
    'conversation_id', p_conversation_id,
    'sender_id', v_uid,
    'sender_display_name', COALESCE(v_sender_name, 'Користувач'),
    'body', v_clean_body,
    'attachment_path', p_attachment_path,
    'created_at', v_created_at
  );

  -- Broadcast via Realtime if realtime.send() is available in this Postgres runtime
  IF to_regprocedure('realtime.send(jsonb,text,text,boolean)') IS NOT NULL THEN
    PERFORM realtime.send(v_payload, 'new_message', 'chat:' || p_conversation_id::TEXT, true);
  END IF;

  RETURN v_payload;
END;
$$;

-- -----------------------------------------------------------------------------
-- 14. Submit Review (Verified 1.00 + Soft Review 0.35 with phone_hash dedup)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_review(
  p_order_id           UUID,
  p_rating_overall     SMALLINT,
  p_rating_quality     SMALLINT DEFAULT NULL,
  p_rating_punctuality SMALLINT DEFAULT NULL,
  p_rating_price       SMALLINT DEFAULT NULL,
  p_comment            TEXT     DEFAULT NULL,
  p_photo_paths        TEXT[]   DEFAULT ARRAY[]::TEXT[]
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid           UUID := auth.uid();
  v_order         public.orders%ROWTYPE;
  v_author        public.profiles%ROWTYPE;
  v_hourly_cnt    INTEGER;
  v_author_role   public.app_mode;
  v_target_id     UUID;
  v_is_verified   BOOLEAN := true;
  v_weight        NUMERIC(3,2) := 1.00;
  v_soft_enabled  BOOLEAN := true;
  v_review_id     UUID;
  v_new_rating    NUMERIC(3,2);
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація';
  END IF;
  IF COALESCE(cardinality(p_photo_paths), 0) > 3 THEN
    RAISE EXCEPTION 'ERR_INITIAL_PHOTOS_LIMIT: Максимум 3 фото у відгуку';
  END IF;

  SELECT COUNT(*) INTO v_hourly_cnt
  FROM public.reviews WHERE author_id = v_uid AND created_at > now() - INTERVAL '1 hour';
  IF v_hourly_cnt >= 3 THEN
    RAISE EXCEPTION 'ERR_RATE_LIMITED: Перевищено ліміт 3 відгуки на годину';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ERR_ORDER_NOT_FOUND: Замовлення не знайдено';
  END IF;
  SELECT * INTO v_author FROM public.profiles WHERE id = v_uid;

  IF v_order.client_id = v_uid THEN
    v_author_role := 'client';
    v_target_id := v_order.assigned_specialist_id;
  ELSIF v_order.assigned_specialist_id = v_uid THEN
    v_author_role := 'specialist';
    v_target_id := v_order.client_id;
  ELSE
    RAISE EXCEPTION 'ERR_FORBIDDEN: Ви не є учасником цього замовлення';
  END IF;

  IF v_target_id IS NULL THEN
    RAISE EXCEPTION 'ERR_INVALID_STATUS_TRANSITION: Виконавця не призначено';
  END IF;

  -- Branch A: Verified order (weight 1.00)
  IF v_order.status IN ('completed', 'confirmed') THEN
    v_is_verified := true;
    v_weight := 1.00;
  -- Branch B: 7-day soft review on expired direct_followup (weight 0.35)
  ELSIF v_order.order_type = 'direct_followup' AND v_order.status = 'expired' AND v_author_role = 'client' THEN
    SELECT COALESCE(enabled, false) INTO v_soft_enabled
    FROM public.feature_flags WHERE key = 'soft_reviews_enabled';

    IF NOT v_soft_enabled
       OR NOT v_author.is_phone_verified
       OR v_author.created_at > now() - INTERVAL '24 hours'
       OR v_author.phone_hash IS NULL THEN
      RAISE EXCEPTION 'ERR_SOFT_REVIEW_NOT_ELIGIBLE: Не виконано умови софт-відгуку';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.reviews r
      WHERE r.reviewer_phone_hash = v_author.phone_hash
        AND r.target_user_id = v_target_id
        AND r.is_verified_order = false
    ) THEN
      RAISE EXCEPTION 'ERR_SOFT_REVIEW_NOT_ELIGIBLE: Софт-відгук до цього виконавця вже залишався з цього номера';
    END IF;

    v_is_verified := false;
    v_weight := 0.35;
  ELSE
    RAISE EXCEPTION 'ERR_SOFT_REVIEW_NOT_ELIGIBLE: Відгук недоступний для поточного статусу замовлення';
  END IF;

  INSERT INTO public.reviews (
    order_id, author_id, author_display_name, reviewer_phone_hash,
    target_user_id, author_role, rating_overall, rating_quality,
    rating_punctuality, rating_price, comment, photo_paths,
    is_verified_order, rating_weight
  ) VALUES (
    p_order_id, v_uid, v_author.full_name, v_author.phone_hash,
    v_target_id, v_author_role, p_rating_overall, p_rating_quality,
    p_rating_punctuality, p_rating_price, p_comment, COALESCE(p_photo_paths, ARRAY[]::TEXT[]),
    v_is_verified, v_weight
  ) RETURNING id INTO v_review_id;

  IF v_author_role = 'client' THEN
    v_new_rating := public.recalculate_specialist_rating(v_target_id);
  END IF;

  RETURN jsonb_build_object(
    'review_id', v_review_id,
    'is_verified_order', v_is_verified,
    'rating_weight', v_weight,
    'specialist_new_rating_avg', v_new_rating
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 15. Request Account Deletion (soft-delete + PII anonymization + 30d cooldown)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.request_account_deletion(
  p_reason TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid        UUID := auth.uid();
  v_phone_hash TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'ERR_UNAUTHORIZED: Необхідна авторизація';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.orders
    WHERE (client_id = v_uid OR assigned_specialist_id = v_uid)
      AND status = 'disputed'
  ) THEN
    RAISE EXCEPTION 'ERR_ACTIVE_DISPUTE: Завершіть відкриті спори перед видаленням акаунту';
  END IF;

  SELECT phone_hash INTO v_phone_hash FROM public.profiles WHERE id = v_uid FOR UPDATE;

  UPDATE public.profiles
  SET deleted_at = now(),
      full_name = 'Видалений користувач',
      avatar_url = NULL,
      phone_public = NULL,
      telegram_username = NULL,
      viber_phone = NULL,
      is_phone_verified = false
  WHERE id = v_uid;

  IF v_phone_hash IS NOT NULL THEN
    INSERT INTO public.deleted_phone_cooldowns (phone_hash, blocked_until)
    VALUES (v_phone_hash, now() + INTERVAL '30 days')
    ON CONFLICT (phone_hash) DO UPDATE SET blocked_until = EXCLUDED.blocked_until;
  END IF;

  UPDATE public.specialist_profiles
  SET is_active = false,
      display_name = 'Видалений користувач',
      bio = NULL
  WHERE user_id = v_uid;

  UPDATE public.order_private_details opd
  SET contact_phone = '+380000000000',
      contact_telegram = NULL,
      contact_viber = NULL,
      exact_address = NULL,
      apartment_details = NULL,
      access_notes = NULL
  FROM public.orders o
  WHERE opd.order_id = o.id
    AND o.client_id = v_uid
    AND o.status IN ('completed', 'cancelled', 'expired', 'declined', 'rejected');

  UPDATE public.conversations
  SET is_read_only = true,
      closed_reason = 'participant_deleted'
  WHERE client_id = v_uid OR specialist_id = v_uid;

  UPDATE public.messages
  SET sender_id = NULL,
      sender_display_name = 'Видалений користувач'
  WHERE sender_id = v_uid;

  UPDATE public.reviews
  SET author_id = NULL,
      author_display_name = 'Видалений користувач'
  WHERE author_id = v_uid;

  UPDATE public.push_tokens SET is_active = false WHERE user_id = v_uid;

  RETURN jsonb_build_object(
    'deleted', true,
    'cooldown_days', 30,
    'reason', p_reason
  );
END;
$$;
