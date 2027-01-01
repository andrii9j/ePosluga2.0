# 04. Схема бази даних (PostgreSQL + PostGIS) та RLS — ePosluga2.0

## Зміст
1. [ERD-діаграма бази даних](#1-erd-діаграма-бази-даних)
2. [Розширення та типи ENUM](#2-розширення-та-типи-enum)
3. [SQL DDL усіх таблиць та обмежень](#3-sql-ddl-усіх-таблиць-та-обмежень)
4. [Стратегія індексації (PostGIS, `pg_trgm`, Rate Limits)](#4-стратегія-індексації-postgis-pg_trgm-rate-limits)
5. [Row-Level Security (RLS) та Auth Hook](#5-row-level-security-rls-та-auth-hook)
6. [Data Lifecycle: Soft-Delete, анонімізація, чати та ретеншн](#6-data-lifecycle-soft-delete-анонімізація-чати-та-ретеншн)

---

## 1. ERD-діаграма бази даних

```mermaid
erDiagram
    profiles ||--o| specialist_profiles : "activates"
    profiles ||--o| admin_roles : "has_admin_role"
    profiles ||--o{ verification_requests : "submits"
    profiles ||--o{ orders : "creates_as_client"
    profiles ||--o{ contact_reveals : "reveals_as_client"
    profiles ||--o{ data_export_jobs : "requests_export"
    profiles ||--o{ push_tokens : "registers"

    specialist_profiles ||--o{ specialist_categories : "offers"
    specialist_profiles ||--o{ specialist_service_areas : "serves"
    specialist_profiles ||--o{ portfolio_items : "showcases"
    specialist_profiles ||--o{ proposals : "submits"
    specialist_profiles ||--o{ contact_reveals : "receives_leads"
    specialist_profiles ||--o| wallets : "owns_phase2"

    categories ||--o{ categories : "parent"
    categories ||--o{ specialist_categories : "categorizes"
    categories ||--o{ orders : "classifies"

    ua_settlements ||--o{ specialist_service_areas : "locates"
    ua_settlements ||--o{ orders : "locates"

    contact_reveals ||--o| orders : "initiates_followup"
    orders ||--o| order_private_details : "isolates_pii"
    orders ||--o{ order_attachments : "attaches"
    orders ||--o{ proposals : "receives"
    orders ||--o{ order_status_history : "audits"
    orders ||--o| conversations : "opens_chat"
    orders ||--o{ reviews : "unlocks"
    orders ||--o| escrow_payments : "holds_phase2"

    conversations ||--o{ messages : "contains"
    wallets ||--o{ wallet_transactions : "records_ledger"
```

---

## 2. Розширення та типи ENUM

```sql
-- Обов'язкові розширення (схема extensions у Supabase)
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- Доменні ENUM-типи
CREATE TYPE public.app_mode AS ENUM ('client', 'specialist');
CREATE TYPE public.admin_role AS ENUM ('moderator', 'super_admin');
CREATE TYPE public.specialist_type AS ENUM ('individual', 'fop', 'company');
CREATE TYPE public.tax_id_type AS ENUM ('rnokpp', 'edrpou');
CREATE TYPE public.service_mode AS ENUM ('at_client', 'at_specialist', 'online');
CREATE TYPE public.pricing_type AS ENUM ('fixed', 'hourly', 'negotiable');

CREATE TYPE public.order_type AS ENUM ('tender', 'direct', 'direct_followup');
CREATE TYPE public.order_status AS ENUM (
  -- tender
  'draft', 'open', 'assigned',
  -- direct
  'requested', 'accepted', 'declined', 'rescheduled',
  -- direct_followup
  'pending_confirmation', 'confirmed', 'rejected',
  -- спільні
  'in_progress', 'completed', 'cancelled', 'expired', 'disputed'
);

CREATE TYPE public.proposal_status AS ENUM ('pending', 'accepted', 'rejected', 'withdrawn', 'expired');
CREATE TYPE public.verification_status AS ENUM ('pending', 'in_review', 'approved', 'rejected');
CREATE TYPE public.verification_method AS ENUM ('api', 'manual');
CREATE TYPE public.contact_channel AS ENUM ('phone', 'telegram', 'viber');
CREATE TYPE public.attachment_stage AS ENUM ('initial', 'progress', 'completion');
CREATE TYPE public.report_status AS ENUM ('open', 'in_review', 'resolved', 'dismissed');
CREATE TYPE public.export_job_status AS ENUM ('queued', 'processing', 'ready', 'failed', 'expired');
```

---

## 3. SQL DDL усіх таблиць та обмежень

### 3.1. Домен географії та каталогу

```sql
-- 1. Довідник населених пунктів України (КАТОТТГ)
-- ІНВАРІАНТ: center_point заповнюється ВИКЛЮЧНО з відкритих джерел (КАТОТТГ + OSM/GeoNames),
-- НІКОЛИ з Google Geocoding API (дотримання Google Maps ToS).
CREATE TABLE public.ua_settlements (
  id                BIGSERIAL PRIMARY KEY,
  katottg_code      TEXT NOT NULL UNIQUE,
  name_uk           TEXT NOT NULL,
  settlement_type   TEXT NOT NULL, -- 'місто', 'селище', 'село'
  hromada_uk        TEXT,
  raion_uk          TEXT,
  oblast_uk         TEXT NOT NULL,
  population        INTEGER,
  center_point      extensions.GEOGRAPHY(Point, 4326) NOT NULL,
  google_place_id   TEXT,          -- Дозволено зберігати безстроково за Google ToS
  is_pilot_city     BOOLEAN NOT NULL DEFAULT false
);

-- 2. Тимчасовий кеш геокодування Google Maps (TTL 30 днів для lat/lng за Google ToS §3.2.3)
CREATE TABLE public.geocoding_cache (
  address_text_hash TEXT PRIMARY KEY, -- SHA-256 від нормалізованого тексту адреси
  query_text        TEXT NOT NULL,
  place_id          TEXT NOT NULL,
  formatted_address TEXT NOT NULL,
  lat               DOUBLE PRECISION, -- Очищається pg_cron через 30 днів
  lng               DOUBLE PRECISION, -- Очищається pg_cron через 30 днів
  cached_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at        TIMESTAMPTZ NOT NULL DEFAULT (now() + INTERVAL '30 days')
);

-- 3. Дворівневий каталог категорій послуг (10 базових у MVP)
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
```

### 3.2. Домен користувачів, ролей та виконавців

```sql
-- 4. Профілі користувачів (1:1 з auth.users)
CREATE TABLE public.profiles (
  id                    UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name             TEXT NOT NULL CHECK (char_length(trim(full_name)) BETWEEN 2 AND 100),
  avatar_url            TEXT,
  phone_public          TEXT CHECK (phone_public IS NULL OR phone_public ~ '^\+380[0-9]{9}$'),
  -- HMAC-SHA256(+380XXXXXXXXX, vault_pepper). НЕ анонімізується при видаленні акаунту
  -- для захисту від накрутки софт-відгуків і повторних реєстрацій!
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

-- 5. Ізольована таблиця адмін-ролей (нуль прав запису для клієнтів)
CREATE TABLE public.admin_roles (
  user_id     UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role        public.admin_role NOT NULL,
  granted_by  UUID REFERENCES auth.users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  revoked_at  TIMESTAMPTZ
);

-- 6. 30-денний cooldown повторної реєстрації видаленого +380 номера
CREATE TABLE public.deleted_phone_cooldowns (
  phone_hash    TEXT PRIMARY KEY,
  blocked_until TIMESTAMPTZ NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 7. Профіль виконавця
-- ІНВАРІАНТ PII: tax_id_public зберігає ЛИШЕ ЄДРПОУ (8 цифр) для company.
-- РНОКПП для ФОП НІКОЛИ не зберігається тут — тільки в verification_requests.tax_id_private!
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

-- 8. Послуги та прайс виконавця за категоріями
CREATE TABLE public.specialist_categories (
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  category_id   SMALLINT NOT NULL REFERENCES public.categories(id) ON DELETE RESTRICT,
  price_from    INTEGER CHECK (price_from IS NULL OR price_from >= 0),
  price_to      INTEGER CHECK (price_to IS NULL OR (price_from IS NULL OR price_to >= price_from)),
  pricing_type  public.pricing_type NOT NULL DEFAULT 'negotiable',
  description   TEXT CHECK (description IS NULL OR char_length(description) <= 500),
  PRIMARY KEY (specialist_id, category_id)
);

-- 9. Додаткові населені пункти виїзду виконавця
CREATE TABLE public.specialist_service_areas (
  id            BIGSERIAL PRIMARY KEY,
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  settlement_id BIGINT NOT NULL REFERENCES public.ua_settlements(id),
  radius_km     SMALLINT NOT NULL DEFAULT 10 CHECK (radius_km BETWEEN 1 AND 200),
  UNIQUE (specialist_id, settlement_id)
);

-- 10. Портфоліо виконавця (жорсткий ліміт: макс. 10 фото на профіль)
CREATE TABLE public.portfolio_items (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  specialist_id UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  category_id   SMALLINT REFERENCES public.categories(id),
  image_path    TEXT NOT NULL,
  caption       TEXT CHECK (caption IS NULL OR char_length(caption) <= 300),
  sort_order    SMALLINT NOT NULL DEFAULT 0,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Тригер ліміту портфоліо (макс. 10 фото)
CREATE OR REPLACE FUNCTION public.enforce_portfolio_limit()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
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
```

### 3.3. Домен верифікації (KYC та РНОКПП / ЄДРПОУ)

```sql
-- 11. Заявки на верифікацію KYC та бізнесу (без Дія/BankID)
CREATE TABLE public.verification_requests (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  specialist_type     public.specialist_type NOT NULL,
  tax_id_type         public.tax_id_type,
  -- Зберігає РНОКПП (10 цифр) для ФОП або ЄДРПОУ (8 цифр) для компанії.
  -- Захищено суворою RLS: лише власник і is_moderator().
  tax_id_private      TEXT,
  business_name       TEXT,
  verification_method public.verification_method NOT NULL DEFAULT 'manual',
  registry_snapshot   JSONB,        -- Анонімізований статус із ЄДР/OpenDataBot
  document_type       TEXT NOT NULL CHECK (document_type IN ('id_card', 'passport_book', 'driver_license')),
  document_hash       TEXT NOT NULL, -- HMAC-SHA256 документа для виявлення повторних/заблокованих подач
  id_front_path       TEXT,         -- Обнуляється після purge-expired-kyc
  id_back_path        TEXT,         -- Обнуляється після purge-expired-kyc
  selfie_path         TEXT,         -- Обнуляється після purge-expired-kyc
  status              public.verification_status NOT NULL DEFAULT 'pending',
  decision_reason     TEXT,         -- Обов'язково при status='rejected'
  decided_by          UUID REFERENCES auth.users(id),
  decided_at          TIMESTAMPTZ,
  files_purge_after   TIMESTAMPTZ,  -- approved: decided_at + 7d; rejected: decided_at + 30d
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
```

### 3.4. Домен контактів, замовлень та ізольованих приватних деталей

```sql
-- 12. Фіксація натискань «Показати контакти» в каталозі
CREATE TABLE public.contact_reveals (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id             UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  specialist_id         UUID NOT NULL REFERENCES public.specialist_profiles(user_id) ON DELETE CASCADE,
  channel               public.contact_channel NOT NULL DEFAULT 'phone',
  followup_sent_at      TIMESTAMPTZ, -- Антиспам: не більше 1 push-фоллоу-апу на reveal
  followup_dismissed_at TIMESTAMPTZ,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_no_self_reveal CHECK (client_id <> specialist_id)
);

-- 13. Уніфікована таблиця замовлень (ЛИШЕ публічні / грубі поля — БЕЗ телефону й точної адреси!)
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
  district_name              TEXT, -- Грубий район для стрічки тендерів
  approx_location            extensions.GEOGRAPHY(Point, 4326), -- Округлено до ~500м / центроїду
  budget_from                INTEGER CHECK (budget_from IS NULL OR budget_from >= 0),
  budget_to                  INTEGER CHECK (budget_to IS NULL OR (budget_from IS NULL OR budget_to >= budget_from)),
  pricing_type               public.pricing_type NOT NULL DEFAULT 'negotiable',
  preferred_date             DATE,
  preferred_time_slot        TEXT CHECK (preferred_time_slot IS NULL OR char_length(preferred_time_slot) <= 60),
  referral_contact_reveal_id UUID UNIQUE REFERENCES public.contact_reveals(id),
  proposals_count            SMALLINT NOT NULL DEFAULT 0,
  reminder_sent_at           TIMESTAMPTZ, -- 24h нагадування майстру для direct
  expires_at                 TIMESTAMPTZ, -- tender: +7d; direct: +48h; direct_followup: +7d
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

-- 14. ІЗОЛЬОВАНА таблиця приватних контактів і точної адреси клієнта (окрема RLS!)
-- RLS у Postgres фільтрує рядки, а не колонки — тому винесення в окрему таблицю
-- фізично унеможливлює витік телефону/адреси клієнта при читанні відкритих тендерів.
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

-- 15. Вкладення до замовлень (макс. 3 початкових фото клієнта, макс. 5 вкладень сумарно)
CREATE TABLE public.order_attachments (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id    UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  uploaded_by UUID NOT NULL REFERENCES public.profiles(id),
  file_path   TEXT NOT NULL,
  stage       public.attachment_stage NOT NULL DEFAULT 'initial',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.enforce_order_attachments_limit()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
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

-- 16. Пропозиції виконавців на тендери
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

-- 17. Аудит переходів статусів замовлень
CREATE TABLE public.order_status_history (
  id          BIGSERIAL PRIMARY KEY,
  order_id    UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  from_status public.order_status,
  to_status   public.order_status NOT NULL,
  changed_by  UUID REFERENCES auth.users(id),
  reason      TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

### 3.5. Домен комунікацій, відгуків та безпеки

```sql
-- 18. Розмови (чати 1:1 прив'язані до замовлення)
CREATE TABLE public.conversations (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id             UUID NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE CASCADE,
  client_id            UUID NOT NULL REFERENCES public.profiles(id),
  specialist_id        UUID NOT NULL REFERENCES public.profiles(id),
  last_message_at      TIMESTAMPTZ,
  last_message_preview TEXT,
  is_read_only         BOOLEAN NOT NULL DEFAULT false,
  closed_reason        TEXT, -- 'participant_deleted' | 'order_archived' | 'moderation'
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 19. Повідомлення чату (підтримка анонімізації автора при видаленні акаунту)
CREATE TABLE public.messages (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id     UUID NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  sender_id           UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  sender_display_name TEXT NOT NULL, -- При видаленні -> 'Видалений користувач'
  body                TEXT CHECK (body IS NULL OR char_length(trim(body)) BETWEEN 1 AND 2000),
  attachment_path     TEXT,
  read_at             TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_message_not_empty CHECK (
    (body IS NOT NULL AND char_length(trim(body)) > 0) OR attachment_path IS NOT NULL
  )
);

-- 20. Відгуки (верифіковані вага 1.0 + 7-денні софт-відгуки вага 0.35)
CREATE TABLE public.reviews (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id            UUID NOT NULL REFERENCES public.orders(id),
  author_id           UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  author_display_name TEXT NOT NULL, -- При видаленні -> 'Видалений користувач'
  reviewer_phone_hash TEXT,          -- Захист від повторного софт-відгуку після перереєстрації!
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

-- Жорсткий захист: не більше 1 софт-відгуку від одного phone_hash до конкретного виконавця за весь час
CREATE UNIQUE INDEX uq_reviews_soft_phone_target
  ON public.reviews (reviewer_phone_hash, target_user_id)
  WHERE is_verified_order = false AND reviewer_phone_hash IS NOT NULL;

-- 21. Скарги, блокування, обране, пуш-токени, сповіщення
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
```

### 3.6. Операційні таблиці, `data_export_jobs` та фундамент Етапу 2

```sql
-- 22. Аудит-лог дій адміністраторів (append-only)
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

-- 23. Feature Flags (єдине джерело істини для серверної бізнес-логіки)
CREATE TABLE public.feature_flags (
  key          TEXT PRIMARY KEY,
  enabled      BOOLEAN NOT NULL DEFAULT false,
  description  TEXT NOT NULL,
  rollout_meta JSONB NOT NULL DEFAULT '{}'::JSONB,
  updated_by   UUID REFERENCES auth.users(id),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 24. Черга асинхронного експорту персональних даних (>500 записів)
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

-- 25–28. Фундамент Етапу 2 (вимкнено feature_flags у MVP; копійки BIGINT)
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
```

---

## 4. Стратегія індексації (PostGIS, `pg_trgm`, Rate Limits)

```sql
-- Геопросторові індекси (PostGIS GIST)
CREATE INDEX idx_settlements_center_gist ON public.ua_settlements USING GIST (center_point);
CREATE INDEX idx_specialists_loc_gist    ON public.specialist_profiles USING GIST (base_location) WHERE is_active = true;
CREATE INDEX idx_orders_open_loc_gist    ON public.orders USING GIST (approx_location) WHERE order_type = 'tender' AND status = 'open';

-- Нечіткий пошук українською (pg_trgm GIN)
CREATE INDEX idx_settlements_name_trgm   ON public.ua_settlements USING GIN (name_uk extensions.gin_trgm_ops);
CREATE INDEX idx_specialists_name_trgm   ON public.specialist_profiles USING GIN (display_name extensions.gin_trgm_ops);
CREATE INDEX idx_specialists_bio_trgm    ON public.specialist_profiles USING GIN (bio extensions.gin_trgm_ops);
CREATE INDEX idx_orders_open_title_trgm  ON public.orders USING GIN (title extensions.gin_trgm_ops) WHERE status = 'open';

-- Гарячі фільтри каталогу та стрічки тендерів
CREATE INDEX idx_spec_cat_catid          ON public.specialist_categories (category_id, specialist_id);
CREATE INDEX idx_orders_tender_feed      ON public.orders (category_id, settlement_id, created_at DESC) WHERE order_type = 'tender' AND status = 'open';
CREATE INDEX idx_orders_expiring         ON public.orders (expires_at) WHERE status IN ('open', 'requested', 'rescheduled', 'pending_confirmation');
CREATE INDEX idx_messages_conv_created   ON public.messages (conversation_id, created_at DESC);
CREATE INDEX idx_geocoding_expires       ON public.geocoding_cache (expires_at) WHERE lat IS NOT NULL;
CREATE INDEX idx_kyc_purge_due           ON public.verification_requests (files_purge_after) WHERE files_purged_at IS NULL AND files_purge_after IS NOT NULL;
CREATE INDEX idx_reveals_followup_due    ON public.contact_reveals (created_at) WHERE followup_sent_at IS NULL AND followup_dismissed_at IS NULL;

-- Складені індекси (user_id, created_at DESC) для серверних Rate Limits у RPC БЕЗ Redis
CREATE INDEX idx_proposals_rate_limit    ON public.proposals (specialist_id, created_at DESC);
CREATE INDEX idx_orders_rate_limit       ON public.orders (client_id, created_at DESC);
CREATE INDEX idx_reveals_rate_limit      ON public.contact_reveals (client_id, created_at DESC);
CREATE INDEX idx_messages_rate_limit     ON public.messages (sender_id, created_at DESC);
CREATE INDEX idx_reviews_rate_limit      ON public.reviews (author_id, created_at DESC);
```

---

## 5. Row-Level Security (RLS) та Auth Hook

### 5.1. `Custom Access Token Hook` і хелпери `is_moderator()` / `is_super_admin()`

```sql
-- Auth Hook: інжектує app_metadata.admin_role у JWT при видачі токена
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

GRANT EXECUTE ON FUNCTION public.custom_access_token_hook TO supabase_auth_admin;
REVOKE EXECUTE ON FUNCTION public.custom_access_token_hook FROM authenticated, anon, public;

-- Хелпер перевірки модератора з аварійним відкатом admin_use_roles_table_override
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
```

### 5.2. Критичні RLS-політики

```sql
-- Ізоляція admin_roles (клієнти не можуть писати взагалі)
ALTER TABLE public.admin_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "admin_roles_select_super" ON public.admin_roles
  FOR SELECT TO authenticated USING (public.is_super_admin() OR user_id = auth.uid());

-- Ізоляція приватних контактів і точної адреси клієнта (order_private_details)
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

-- Ізоляція KYC та РНОКПП (verification_requests)
ALTER TABLE public.verification_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY "kyc_select_owner_or_mod" ON public.verification_requests
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_moderator());

CREATE POLICY "kyc_insert_owner" ON public.verification_requests
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'pending');

-- Чат (conversations & messages — лише учасники розмови)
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

-- Авторизація приватних каналів Realtime Broadcast / Presence (realtime.messages)
CREATE POLICY "realtime_chat_channel_auth" ON realtime.messages
  FOR ALL TO authenticated
  USING (
    realtime.topic() LIKE 'chat:%'
    AND EXISTS (
      SELECT 1 FROM public.conversations c
      WHERE c.id::TEXT = split_part(realtime.topic(), ':', 2)
        AND (c.client_id = auth.uid() OR c.specialist_id = auth.uid())
    )
  );

-- Storage RLS для приватного бакету kyc-documents (запис лише власником, читання лише модератором)
CREATE POLICY "kyc_storage_insert_owner" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'kyc-documents' AND (storage.foldername(name))[1] = auth.uid()::TEXT);

CREATE POLICY "kyc_storage_select_mod" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'kyc-documents' AND public.is_moderator());

CREATE POLICY "exports_storage_select_owner" ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'data-exports' AND (storage.foldername(name))[1] = auth.uid()::TEXT);
```

### 5.3. Повне RLS-покриття решти 27 таблиць (Default-Deny)

Усі 32 таблиці схеми `public` мають увімкнений RLS. Таблиці, для яких не задано політик `INSERT`/`UPDATE`/`DELETE` для `authenticated`, приймають записи **виключно** через `SECURITY DEFINER` RPC або `service_role` (Edge Functions), що унеможливлює обхід Rate Limits, лімітів фото та переходів state machine.

```sql
-- Публічні довідники (читання всім, запис лише super_admin / service_role)
ALTER TABLE public.ua_settlements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "settlements_select_all" ON public.ua_settlements
  FOR SELECT TO anon, authenticated USING (true);

ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
CREATE POLICY "categories_select_active" ON public.categories
  FOR SELECT TO anon, authenticated USING (is_active = true OR public.is_moderator());
CREATE POLICY "categories_write_super" ON public.categories
  FOR ALL TO authenticated USING (public.is_super_admin()) WITH CHECK (public.is_super_admin());

-- Внутрішні службові таблиці (нуль доступу для клієнтів — лише Edge Functions / RPC)
ALTER TABLE public.geocoding_cache ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deleted_phone_cooldowns ENABLE ROW LEVEL SECURITY;

-- Профілі (ІНВАРІАНТ: прямий SELECT лише для власника або модератора,
-- щоб неможливо було спарсити phone_public майстрів в обхід log_contact_reveal RPC!)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "profiles_select_owner_or_mod" ON public.profiles
  FOR SELECT TO authenticated USING (id = auth.uid() OR public.is_moderator());
CREATE POLICY "profiles_update_owner" ON public.profiles
  FOR UPDATE TO authenticated
  USING (id = auth.uid() AND deleted_at IS NULL AND is_banned = false)
  WITH CHECK (id = auth.uid()); -- Системні поля (is_banned, phone_hash, deleted_at) захищено BEFORE UPDATE тригером

-- Профілі виконавців і публічний каталог (tax_id_public = лише ЄДРПОУ company, без телефонів і РНОКПП)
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

-- Замовлення, пропозиції, вкладення та історія (мутації виключно через RPC)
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
  ); -- Відкрита стрічка тендерів для виконавців подається виключно через search_open_tenders() SECURITY DEFINER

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

-- Відгуки, скарги, блокування, обране, токени, сповіщення
ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;
CREATE POLICY "reviews_select_public" ON public.reviews
  FOR SELECT TO anon, authenticated
  USING (is_hidden = false OR author_id = auth.uid() OR public.is_moderator()); -- Запис лише через submit_review() RPC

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

-- Операційні таблиці, експорт та фундамент Етапу 2 (строго read-only для власників)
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
```

---

## 6. Data Lifecycle: Soft-Delete, анонімізація, чати та ретеншн

### 6.1. Алгоритм видалення акаунту (`delete-account` Edge Function + `request_account_deletion` RPC)
При запиті користувача на видалення акаунту (вимога ЗУ «Про захист персональних даних» та App Store 5.1.1(v)) виконується транзакція:
1. **Перевірка активних зобов'язань:** якщо є незакриті `disputed` або активні `in_progress` замовлення — користувачу пропонується спершу завершити/скасувати їх (або підтвердити примусове скасування).
2. **`profiles` (Soft-Delete + анонімізація PII):**
   - `deleted_at = now()`, `full_name = 'Видалений користувач'`, `avatar_url = NULL`, `phone_public = NULL`, `telegram_username = NULL`, `viber_phone = NULL`, `is_phone_verified = false`.
   - **`phone_hash` НЕ очищається**; додається запис у `deleted_phone_cooldowns(phone_hash, blocked_until = now() + interval '30 days')` (захист від перереєстрації та повторної подачі софт-відгуків).
3. **`specialist_profiles`:** `is_active = false`, `display_name = 'Видалений користувач'`, `bio = NULL`, видалення файлів у `avatars` та `portfolio`.
4. **`order_private_details`:** очищення PII для закритих замовлень користувача (`contact_phone = '+380000000000'`, `exact_address = NULL`, `apartment_details = NULL`, `access_notes = NULL`, `contact_telegram = NULL`, `contact_viber = NULL`).
5. **Чати (`conversations` та `messages`):**
   - Усі `conversations` користувача переводяться в `is_read_only = true`, `closed_reason = 'participant_deleted'` — друга сторона зберігає історію для читання, але **не може** надсилати повідомлення в «мертву» розмову.
   - У `messages` цього автора: `sender_id = NULL`, `sender_display_name = 'Видалений користувач'`.
6. **Відгуки (`reviews`):** зберігаються для цілісності рейтингу іншої сторони з `author_id = NULL`, `author_display_name = 'Видалений користувач'`, але **`reviewer_phone_hash` зберігається** для інваріанта унікальності софт-відгуків.
7. **Токени та Auth:** деактивація `push_tokens`, ревокація всіх сесій та видалення/анонімізація облікових даних в `auth.users` через `supabase.auth.admin.deleteUser` (або звільнення `phone` із збереженням запису-заглушки для FK).

### 6.2. Автоматизований ретеншн даних (`pg_cron`, ідемпотентні задачі)

| Дані / Таблиця | Термін зберігання | Дія `pg_cron` |
| :--- | :--- | :--- |
| **`kyc-documents` (схвалені)** | **7 днів** після `decided_at` | `purge-expired-kyc` видаляє файли зі Storage, обнуляє `*_path`, ставить `files_purged_at = now()`; зберігаються `document_hash`, `status`, `tax_id_type`, `decided_by`, `decided_at` |
| **`kyc-documents` (відхилені)** | **30 днів** після `decided_at` | Те саме після завершення 30-денного вікна оскарження |
| **`geocoding_cache` (`lat`/`lng`)** | **30 днів** від `cached_at` | Щоночі `UPDATE geocoding_cache SET lat = NULL, lng = NULL WHERE expires_at < now()` (відповідність Google ToS; `ua_settlements.google_place_id` лишається постійно) |
| **`data-exports` (файли експорту)** | **24 години** | Видалення JSON-архіву зі Storage та переведення `data_export_jobs.status = 'expired'` |
| **`deleted_phone_cooldowns`** | **30 днів** | Видалення прострочених записів після завершення cooldown |
