-- =============================================================================
-- Migration 0002: All 32 Core Tables, Constraints & Triggers (docs/04 §3)
-- =============================================================================

-- Generic updated_at helper
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- -----------------------------------------------------------------------------
-- 3.1. Geography & Catalog Domain
-- -----------------------------------------------------------------------------

-- 1. Ukrainian settlements directory (KATOTTG)
-- INVARIANT: center_point is populated EXCLUSIVELY from open data (KATOTTG + OSM/GeoNames),
-- NEVER from Google Geocoding API (Google Maps ToS compliance).
CREATE TABLE public.ua_settlements (
  id                BIGSERIAL PRIMARY KEY,
  katottg_code      TEXT NOT NULL UNIQUE,
  name_uk           TEXT NOT NULL,
  settlement_type   TEXT NOT NULL,
  hromada_uk        TEXT,
  raion_uk          TEXT,
  oblast_uk         TEXT NOT NULL,
  population        INTEGER,
  center_point      extensions.GEOGRAPHY(Point, 4326) NOT NULL,
  google_place_id   TEXT,
  is_pilot_city     BOOLEAN NOT NULL DEFAULT false
);

-- 2. Temporary Google Maps geocoding cache (30-day TTL on lat/lng per Google ToS §3.2.3)
CREATE TABLE public.geocoding_cache (
  address_text_hash TEXT PRIMARY KEY,
  query_text        TEXT NOT NULL,
  place_id          TEXT NOT NULL,
  formatted_address TEXT NOT NULL,
  lat               DOUBLE PRECISION,
  lng               DOUBLE PRECISION,
  cached_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at        TIMESTAMPTZ NOT NULL DEFAULT (now() + INTERVAL '30 days')
);

-- 3. Two-level service categories catalog (10 base categories in MVP)
CREATE TABLE public.categories (
  id                    SMALLSERIAL PRIMARY KEY,
  parent_id             SMALLINT REFERENCES public.categories(id) ON DELETE RESTRICT,
  slug                  TEXT NOT NULL UNIQUE,
  name_uk               TEXT NOT NULL,
  icon                  TEXT NOT NULL,
  sort_order            SMALLINT NOT NULL DEFAULT 0,
  allowed_service_modes public.service_mode[] NOT NULL DEFAULT ARRAY['at_client']::public.service_mode[],
  default_pricing_type  public.pricing_type NOT NULL DEFAULT 'negotiable',
  is_active             BOOLEAN NOT NULL DEFAULT true
);

-- -----------------------------------------------------------------------------
-- 3.2. Users, Roles & Specialists Domain
-- -----------------------------------------------------------------------------

-- 4. User profiles (1:1 with auth.users)
CREATE TABLE public.profiles (
  id                    UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name             TEXT NOT NULL CHECK (char_length(trim(full_name)) BETWEEN 2 AND 100),
  avatar_url            TEXT,
  phone_public          TEXT CHECK (phone_public IS NULL OR phone_public ~ '^\+380[0-9]{9}$'),
  -- HMAC-SHA256(+380XXXXXXXXX, vault_pepper). NOT anonymized on deletion to prevent soft-review abuse.
  phone_hash            TEXT,
  telegram_username     TEXT CHECK (telegram_username IS NULL OR telegram_username ~ '^[a-zA-Z0-9_]{5,32}$'),
  viber_phone           TEXT CHECK (viber_phone IS NULL OR viber_phone ~ '^\+380[0-9]{9}$'),
  active_mode           public.app_mode NOT NULL DEFAULT 'client',
  default_settlement_id BIGINT REFERENCES public.ua_settlements(id),
  is_phone_verified     BOOLEAN NOT NULL DEFAULT false,
  is_banned             BOOLEAN NOT NULL DEFAULT false,
  ban_reason            TEXT,
  deleted_at            TIMESTAMPTZ,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Protect system-managed columns on profiles from direct authenticated PostgREST updates
CREATE OR REPLACE FUNCTION public.protect_profile_system_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF NEW.phone_hash IS DISTINCT FROM OLD.phone_hash
       OR NEW.is_phone_verified IS DISTINCT FROM OLD.is_phone_verified
       OR NEW.is_banned IS DISTINCT FROM OLD.is_banned
       OR NEW.ban_reason IS DISTINCT FROM OLD.ban_reason
       OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
      RAISE EXCEPTION 'ERR_FORBIDDEN_SYSTEM_COLUMN: Зміна системних полів профілю заборонена';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_profiles_protect_system_columns
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.protect_profile_system_columns();

-- 5. Isolated admin roles table (zero client write access)
CREATE TABLE public.admin_roles (
  user_id     UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role        public.admin_role NOT NULL,
  granted_by  UUID REFERENCES auth.users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  revoked_at  TIMESTAMPTZ
);

-- 6. 30-day cooldown for deleted +380 numbers
CREATE TABLE public.deleted_phone_cooldowns (
  phone_hash    TEXT PRIMARY KEY,
  blocked_until TIMESTAMPTZ NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 7. Specialist profiles
-- PII INVARIANT: tax_id_public stores ONLY 8-digit company EDRPOU.
-- FOP RNOKPP is NEVER stored here — strictly in verification_requests.tax_id_private!
CREATE TABLE public.specialist_profiles (
  user_id                UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  specialist_type        public.specialist_type NOT NULL DEFAULT 'individual',
  display_name           TEXT NOT NULL CHECK (char_length(trim(display_name)) BETWEEN 2 AND 120),
  bio                    TEXT CHECK (bio IS NULL OR char_length(bio) <= 2000),
  tax_id_type            public.tax_id_type,
  tax_id_public          TEXT,
  is_verified            BOOLEAN NOT NULL DEFAULT false,
  verified_at            TIMESTAMPTZ,
  is_pro                 BOOLEAN NOT NULL DEFAULT false,
  pro_until              TIMESTAMPTZ,
  experience_years       SMALLINT CHECK (experience_years IS NULL OR experience_years BETWEEN 0 AND 60),
  service_modes          public.service_mode[] NOT NULL DEFAULT ARRAY['at_client']::public.service_mode[],
  base_settlement_id     BIGINT NOT NULL REFERENCES public.ua_settlements(id),
  base_location          extensions.GEOGRAPHY(Point, 4326) NOT NULL,
  service_radius_km      SMALLINT NOT NULL DEFAULT 15 CHECK (service_radius_km BETWEEN 1 AND 200),
  rating_avg             NUMERIC(3,2) NOT NULL DEFAULT 0.00,
  reviews_count          INTEGER NOT NULL DEFAULT 0,
  verified_reviews_count INTEGER NOT NULL DEFAULT 0,
  completed_orders_count INTEGER NOT NULL DEFAULT 0,
  response_time_minutes  INTEGER,
  is_active              BOOLEAN NOT NULL DEFAULT true,
  created_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_tax_id_public_company_only CHECK (
    (specialist_type = 'company' AND tax_id_type = 'edrpou' AND (tax_id_public IS NULL OR tax_id_public ~ '^[0-9]{8}$'))
    OR (specialist_type = 'fop' AND tax_id_type = 'rnokpp' AND tax_id_public IS NULL)
    OR (specialist_type = 'individual' AND tax_id_type IS NULL AND tax_id_public IS NULL)
  )
);

CREATE TRIGGER trg_specialist_profiles_updated_at
  BEFORE UPDATE ON public.specialist_profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE OR REPLACE FUNCTION public.protect_specialist_system_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF NEW.is_verified IS DISTINCT FROM OLD.is_verified
       OR NEW.verified_at IS DISTINCT FROM OLD.verified_at
       OR NEW.is_pro IS DISTINCT FROM OLD.is_pro
       OR NEW.pro_until IS DISTINCT FROM OLD.pro_until
       OR NEW.rating_avg IS DISTINCT FROM OLD.rating_avg
       OR NEW.reviews_count IS DISTINCT FROM OLD.reviews_count
       OR NEW.verified_reviews_count IS DISTINCT FROM OLD.verified_reviews_count
       OR NEW.completed_orders_count IS DISTINCT FROM OLD.completed_orders_count
       OR NEW.tax_id_public IS DISTINCT FROM OLD.tax_id_public THEN
      RAISE EXCEPTION 'ERR_FORBIDDEN_SYSTEM_COLUMN: Зміна системних полів виконавця заборонена';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_specialist_protect_system_columns
  BEFORE UPDATE ON public.specialist_profiles
  FOR EACH ROW EXECUTE FUNCTION public.protect_specialist_system_columns();

-- 8. Specialist services & pricing per category
CREATE TABLE public.specialist_categories (
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  category_id   SMALLINT NOT NULL REFERENCES public.categories(id) ON DELETE RESTRICT,
  price_from    INTEGER CHECK (price_from IS NULL OR price_from >= 0),
  price_to      INTEGER CHECK (price_to IS NULL OR (price_from IS NULL OR price_to >= price_from)),
  pricing_type  public.pricing_type NOT NULL DEFAULT 'negotiable',
  description   TEXT CHECK (description IS NULL OR char_length(description) <= 500),
  PRIMARY KEY (specialist_id, category_id)
);

-- 9. Additional specialist service areas
CREATE TABLE public.specialist_service_areas (
  id            BIGSERIAL PRIMARY KEY,
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  settlement_id BIGINT NOT NULL REFERENCES public.ua_settlements(id),
  radius_km     SMALLINT NOT NULL DEFAULT 10 CHECK (radius_km BETWEEN 1 AND 200),
  UNIQUE (specialist_id, settlement_id)
);

-- 10. Specialist portfolio (hard limit: max 10 photos per profile)
CREATE TABLE public.portfolio_items (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  category_id   SMALLINT REFERENCES public.categories(id),
  image_path    TEXT NOT NULL,
  caption       TEXT CHECK (caption IS NULL OR char_length(caption) <= 300),
  sort_order    SMALLINT NOT NULL DEFAULT 0,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.enforce_portfolio_limit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF (SELECT count(*) FROM public.portfolio_items WHERE specialist_id = NEW.specialist_id) >= 10 THEN
    RAISE EXCEPTION 'ERR_PORTFOLIO_LIMIT_EXCEEDED: Максимум 10 фото у портфоліо';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_portfolio_limit
  BEFORE INSERT ON public.portfolio_items
  FOR EACH ROW EXECUTE FUNCTION public.enforce_portfolio_limit();

-- -----------------------------------------------------------------------------
-- 3.3. KYC & Business Verification Domain
-- -----------------------------------------------------------------------------

-- 11. KYC & business verification requests
CREATE TABLE public.verification_requests (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  specialist_type     public.specialist_type NOT NULL,
  tax_id_type         public.tax_id_type,
  tax_id_private      TEXT,
  business_name       TEXT,
  verification_method public.verification_method NOT NULL DEFAULT 'manual',
  registry_snapshot   JSONB,
  document_type       TEXT NOT NULL CHECK (document_type IN ('id_card', 'passport_book', 'driver_license')),
  document_hash       TEXT NOT NULL,
  id_front_path       TEXT,
  id_back_path        TEXT,
  selfie_path         TEXT,
  status              public.verification_status NOT NULL DEFAULT 'pending',
  decision_reason     TEXT,
  decided_by          UUID REFERENCES auth.users(id),
  decided_at          TIMESTAMPTZ,
  files_purge_after   TIMESTAMPTZ,
  files_purged_at     TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_tax_id_private_format CHECK (
    (specialist_type = 'individual' AND tax_id_type IS NULL AND tax_id_private IS NULL)
    OR (specialist_type = 'fop' AND tax_id_type = 'rnokpp' AND tax_id_private ~ '^[0-9]{10}$')
    OR (specialist_type = 'company' AND tax_id_type = 'edrpou' AND tax_id_private ~ '^[0-9]{8}$')
  ),
  CONSTRAINT chk_rejection_reason CHECK (
    status <> 'rejected' OR (decision_reason IS NOT NULL AND char_length(trim(decision_reason)) >= 5)
  )
);

-- -----------------------------------------------------------------------------
-- 3.4. Contact Reveals, Orders & Isolated Private Details Domain
-- -----------------------------------------------------------------------------

-- 12. Catalog contact reveal logs ("Показати контакти")
CREATE TABLE public.contact_reveals (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id             UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  specialist_id         UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  channel               public.contact_channel NOT NULL DEFAULT 'phone',
  followup_sent_at      TIMESTAMPTZ,
  followup_dismissed_at TIMESTAMPTZ,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_no_self_reveal CHECK (client_id <> specialist_id)
);

-- 13. Unified orders table (ONLY public/coarse fields — NO phone or exact address!)
CREATE TABLE public.orders (
  id                         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_type                 public.order_type NOT NULL,
  status                     public.order_status NOT NULL,
  client_id                  UUID NOT NULL REFERENCES public.profiles(id),
  assigned_specialist_id     UUID REFERENCES public.specialist_profiles(user_id),
  category_id                SMALLINT NOT NULL REFERENCES public.categories(id),
  title                      TEXT NOT NULL CHECK (char_length(trim(title)) BETWEEN 5 AND 120),
  description                TEXT CHECK (description IS NULL OR char_length(description) <= 2000),
  service_mode               public.service_mode NOT NULL DEFAULT 'at_client',
  settlement_id              BIGINT REFERENCES public.ua_settlements(id),
  district_name              TEXT,
  approx_location            extensions.GEOGRAPHY(Point, 4326),
  budget_from                INTEGER CHECK (budget_from IS NULL OR budget_from >= 0),
  budget_to                  INTEGER CHECK (budget_to IS NULL OR (budget_from IS NULL OR budget_to >= budget_from)),
  pricing_type               public.pricing_type NOT NULL DEFAULT 'negotiable',
  preferred_date             DATE,
  preferred_time_slot        TEXT CHECK (preferred_time_slot IS NULL OR char_length(preferred_time_slot) <= 60),
  referral_contact_reveal_id UUID UNIQUE REFERENCES public.contact_reveals(id),
  proposals_count            SMALLINT NOT NULL DEFAULT 0,
  reminder_sent_at           TIMESTAMPTZ,
  expires_at                 TIMESTAMPTZ,
  completed_at               TIMESTAMPTZ,
  created_at                 TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at                 TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_order_type_status CHECK (
    (order_type = 'tender' AND status IN ('draft','open','assigned','in_progress','completed','cancelled','expired','disputed'))
    OR (order_type = 'direct' AND status IN ('requested','accepted','declined','rescheduled','in_progress','completed','cancelled','expired','disputed') AND assigned_specialist_id IS NOT NULL)
    OR (order_type = 'direct_followup' AND status IN ('pending_confirmation','confirmed','completed','rejected','expired') AND assigned_specialist_id IS NOT NULL AND referral_contact_reveal_id IS NOT NULL)
  ),
  CONSTRAINT chk_no_self_order CHECK (assigned_specialist_id IS NULL OR client_id <> assigned_specialist_id)
);

CREATE TRIGGER trg_orders_updated_at
  BEFORE UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 14. ISOLATED table for client private phone & exact address (dedicated RLS!)
CREATE TABLE public.order_private_details (
  order_id          UUID PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  contact_phone     TEXT NOT NULL CHECK (contact_phone ~ '^\+380[0-9]{9}$'),
  contact_telegram  TEXT,
  contact_viber     TEXT,
  exact_address     TEXT,
  apartment_details TEXT,
  access_notes      TEXT CHECK (access_notes IS NULL OR char_length(access_notes) <= 500),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_order_private_updated_at
  BEFORE UPDATE ON public.order_private_details
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 15. Order attachments (max 3 initial client photos, max 5 total attachments)
CREATE TABLE public.order_attachments (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id    UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  uploaded_by UUID NOT NULL REFERENCES public.profiles(id),
  file_path   TEXT NOT NULL,
  stage       public.attachment_stage NOT NULL DEFAULT 'initial',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.enforce_order_attachments_limit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  v_total   INTEGER;
  v_initial INTEGER;
BEGIN
  SELECT count(*), count(*) FILTER (WHERE stage = 'initial')
  INTO v_total, v_initial
  FROM public.order_attachments WHERE order_id = NEW.order_id;

  IF v_total >= 5 THEN
    RAISE EXCEPTION 'ERR_ORDER_ATTACHMENTS_LIMIT: Максимум 5 вкладень на замовлення';
  END IF;
  IF NEW.stage = 'initial' AND v_initial >= 3 THEN
    RAISE EXCEPTION 'ERR_INITIAL_PHOTOS_LIMIT: Максимум 3 фото при створенні заявки';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_order_attachments_limit
  BEFORE INSERT ON public.order_attachments
  FOR EACH ROW EXECUTE FUNCTION public.enforce_order_attachments_limit();

-- 16. Specialist proposals on tenders
CREATE TABLE public.proposals (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id           UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  specialist_id      UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  price_amount       INTEGER CHECK (price_amount IS NULL OR price_amount >= 0),
  pricing_type       public.pricing_type NOT NULL DEFAULT 'fixed',
  estimated_duration TEXT CHECK (estimated_duration IS NULL OR char_length(estimated_duration) <= 80),
  message            TEXT NOT NULL CHECK (char_length(trim(message)) BETWEEN 10 AND 1500),
  status             public.proposal_status NOT NULL DEFAULT 'pending',
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (order_id, specialist_id)
);

CREATE TRIGGER trg_proposals_updated_at
  BEFORE UPDATE ON public.proposals
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 17. Order status audit history
CREATE TABLE public.order_status_history (
  id          BIGSERIAL PRIMARY KEY,
  order_id    UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  from_status public.order_status,
  to_status   public.order_status NOT NULL,
  changed_by  UUID REFERENCES auth.users(id),
  reason      TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- 3.5. Communications, Reviews & Trust/Safety Domain
-- -----------------------------------------------------------------------------

-- 18. Conversations (1:1 per order)
CREATE TABLE public.conversations (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id             UUID NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE CASCADE,
  client_id            UUID NOT NULL REFERENCES public.profiles(id),
  specialist_id        UUID NOT NULL REFERENCES public.profiles(id),
  last_message_at      TIMESTAMPTZ,
  last_message_preview TEXT,
  is_read_only         BOOLEAN NOT NULL DEFAULT false,
  closed_reason        TEXT,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 19. Chat messages (supports sender anonymization on account deletion)
CREATE TABLE public.messages (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id     UUID NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  sender_id           UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  sender_display_name TEXT NOT NULL,
  body                TEXT CHECK (body IS NULL OR char_length(trim(body)) BETWEEN 1 AND 2000),
  attachment_path     TEXT,
  read_at             TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_message_not_empty CHECK (
    (body IS NOT NULL AND char_length(trim(body)) > 0) OR attachment_path IS NOT NULL
  )
);

-- 20. Reviews (verified weight 1.00 + 7-day soft review weight 0.35)
CREATE TABLE public.reviews (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id            UUID NOT NULL REFERENCES public.orders(id),
  author_id           UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  author_display_name TEXT NOT NULL,
  reviewer_phone_hash TEXT,
  target_user_id      UUID NOT NULL REFERENCES public.profiles(id),
  author_role         public.app_mode NOT NULL,
  rating_overall      SMALLINT NOT NULL CHECK (rating_overall BETWEEN 1 AND 5),
  rating_quality      SMALLINT CHECK (rating_quality IS NULL OR rating_quality BETWEEN 1 AND 5),
  rating_punctuality  SMALLINT CHECK (rating_punctuality IS NULL OR rating_punctuality BETWEEN 1 AND 5),
  rating_price        SMALLINT CHECK (rating_price IS NULL OR rating_price BETWEEN 1 AND 5),
  comment             TEXT CHECK (comment IS NULL OR char_length(comment) <= 1000),
  photo_paths         TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[] CHECK (cardinality(photo_paths) <= 3),
  is_verified_order   BOOLEAN NOT NULL DEFAULT true,
  rating_weight       NUMERIC(3,2) NOT NULL DEFAULT 1.00 CHECK (rating_weight IN (1.00, 0.35)),
  is_hidden           BOOLEAN NOT NULL DEFAULT false,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (order_id, author_role)
);

-- Hard protection: at most 1 soft review per (reviewer_phone_hash, target_user_id) forever
CREATE UNIQUE INDEX uq_reviews_soft_phone_target
  ON public.reviews (reviewer_phone_hash, target_user_id)
  WHERE is_verified_order = false AND reviewer_phone_hash IS NOT NULL;

-- 21–25. Reports, blocks, favorites, push tokens, notifications
CREATE TABLE public.reports (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id     UUID NOT NULL REFERENCES public.profiles(id),
  target_type     TEXT NOT NULL CHECK (target_type IN ('profile','order','review','message','followup_dispute')),
  target_id       UUID NOT NULL,
  reason          TEXT NOT NULL,
  description     TEXT CHECK (description IS NULL OR char_length(description) <= 2000),
  evidence_paths  TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[] CHECK (cardinality(evidence_paths) <= 3),
  status          public.report_status NOT NULL DEFAULT 'open',
  resolved_by     UUID REFERENCES auth.users(id),
  resolution_note TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at     TIMESTAMPTZ
);

CREATE TABLE public.blocked_users (
  blocker_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  blocked_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_id, blocked_id),
  CONSTRAINT chk_no_self_block CHECK (blocker_id <> blocked_id)
);

CREATE TABLE public.favorites (
  client_id     UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (client_id, specialist_id)
);

CREATE TABLE public.push_tokens (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  expo_push_token TEXT NOT NULL UNIQUE,
  platform        TEXT NOT NULL CHECK (platform IN ('ios', 'android', 'web')),
  device_id       TEXT,
  is_active       BOOLEAN NOT NULL DEFAULT true,
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE public.notifications (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  type       TEXT NOT NULL,
  title      TEXT NOT NULL,
  body       TEXT NOT NULL,
  deep_link  TEXT,
  payload    JSONB NOT NULL DEFAULT '{}'::JSONB,
  read_at    TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- 3.6. Operational Tables, Data Exports & Phase 2 Foundation
-- -----------------------------------------------------------------------------

-- 26. Admin audit logs (append-only)
CREATE TABLE public.admin_audit_logs (
  id          BIGSERIAL PRIMARY KEY,
  actor_id    UUID NOT NULL REFERENCES auth.users(id),
  action      TEXT NOT NULL,
  target_type TEXT NOT NULL,
  target_id   TEXT NOT NULL,
  details     JSONB NOT NULL DEFAULT '{}'::JSONB,
  ip_address  INET,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 27. Feature flags (single source of truth for server business rules)
CREATE TABLE public.feature_flags (
  key          TEXT PRIMARY KEY,
  enabled      BOOLEAN NOT NULL DEFAULT false,
  description  TEXT NOT NULL,
  rollout_meta JSONB NOT NULL DEFAULT '{}'::JSONB,
  updated_by   UUID REFERENCES auth.users(id),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 28. Async personal data export jobs (> 500 records)
CREATE TABLE public.data_export_jobs (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status        public.export_job_status NOT NULL DEFAULT 'queued',
  record_count  INTEGER NOT NULL DEFAULT 0,
  file_path     TEXT,
  expires_at    TIMESTAMPTZ,
  error_message TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at  TIMESTAMPTZ
);

-- 29–32. Phase 2 Foundation (disabled via feature_flags in MVP; kopiyky BIGINT)
CREATE TABLE public.wallets (
  user_id         UUID PRIMARY KEY REFERENCES public.profiles(id),
  balance_kopiyky BIGINT NOT NULL DEFAULT 0 CHECK (balance_kopiyky >= 0),
  currency        CHAR(3) NOT NULL DEFAULT 'UAH',
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE public.wallet_transactions (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wallet_user_id  UUID NOT NULL REFERENCES public.wallets(user_id),
  amount_kopiyky  BIGINT NOT NULL CHECK (amount_kopiyky <> 0),
  tx_type         TEXT NOT NULL CHECK (tx_type IN ('topup','proposal_fee','pro_purchase','refund','promo_bonus')),
  idempotency_key TEXT NOT NULL UNIQUE,
  reference_type  TEXT,
  reference_id    UUID,
  meta            JSONB NOT NULL DEFAULT '{}'::JSONB,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE public.promotions (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id),
  promo_type    TEXT NOT NULL CHECK (promo_type IN ('pro_profile', 'top_category')),
  category_id   SMALLINT REFERENCES public.categories(id),
  settlement_id BIGINT REFERENCES public.ua_settlements(id),
  starts_at     TIMESTAMPTZ NOT NULL,
  ends_at       TIMESTAMPTZ NOT NULL,
  status        TEXT NOT NULL CHECK (status IN ('active', 'expired', 'cancelled')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE public.escrow_payments (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id             UUID NOT NULL UNIQUE REFERENCES public.orders(id),
  provider             TEXT NOT NULL CHECK (provider IN ('monobank', 'liqpay', 'wayforpay')),
  provider_payment_id  TEXT NOT NULL UNIQUE,
  amount_kopiyky       BIGINT NOT NULL CHECK (amount_kopiyky > 0),
  platform_fee_kopiyky BIGINT NOT NULL DEFAULT 0 CHECK (platform_fee_kopiyky >= 0),
  status               TEXT NOT NULL CHECK (status IN ('pending','held','released','refunded','disputed','failed')),
  held_at              TIMESTAMPTZ,
  released_at          TIMESTAMPTZ,
  refunded_at          TIMESTAMPTZ,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);
