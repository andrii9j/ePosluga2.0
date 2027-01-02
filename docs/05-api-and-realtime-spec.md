# 05. Специфікація API, RPC, Edge Functions та Realtime — ePosluga2.0

## Зміст
1. [Конвенції API, автентифікація та коди помилок](#1-конвенції-api-автентифікація-та-коди-помилок)
2. [Каталог PostgreSQL RPC (`public.*`)](#2-каталог-postgresql-rpc-public)
3. [Каталог Supabase Edge Functions (`functions/v1/*`)](#3-каталог-supabase-edge-functions-functionsv1)
4. [Протокол Supabase Realtime (Broadcast, Presence, `postgres_changes`)](#4-протокол-supabase-realtime-broadcast-presence-postgres_changes)
5. [Rate Limits та Anti-Fraud (MVP без Redis)](#5-rate-limits-та-anti-fraud-mvp-без-redis)
6. [Матриця Push-сповіщень](#6-матриця-push-сповіщень)

---

## 1. Конвенції API, автентифікація та коди помилок

### 1.1. Автентифікація та пагінація
- Усі запити передають заголовок `Authorization: Bearer <supabase_access_token>` (JWT терміном 1 год + автоматичний Refresh Token у Supabase SDK).
- Для адмін-ендпоінтів додатково перевіряється `aal = 'aal2'` (пройдено TOTP MFA) та `is_moderator()` / `is_super_admin()`.
- Списки (каталог, стрічка тендерів, історія чату, відгуки) використовують **cursor-based pagination** (`p_cursor_created_at`, `p_cursor_id`, `p_limit` за замовчуванням `20`, макс. `50`).

### 1.2. Єдиний формат помилок (Edge Functions і мапінг RPC)

```json
{
  "error": {
    "code": "ERR_PROPOSAL_RATE_LIMIT",
    "message_uk": "Ви досягли добового ліміту відгуків (5 на добу). Спробуйте завтра.",
    "details": {
      "limit": 5,
      "retry_after_sec": 43200
    }
  }
}
```

| Код помилки | HTTP | Значення |
| :--- | :-: | :--- |
| `ERR_INVALID_UA_PHONE` | 400 | Номер не відповідає українському формату `+380` |
| `ERR_PHONE_COOLDOWN_ACTIVE` | 403 | Номер знаходиться в 30-денному cooldown після видалення акаунту |
| `ERR_RATE_LIMITED` | 429 | Перевищено ліміт запитів (деталі в `details.retry_after_sec`) |
| `ERR_PORTFOLIO_LIMIT_EXCEEDED` | 400 | Перевищено ліміт 10 фото в портфоліо |
| `ERR_INITIAL_PHOTOS_LIMIT` | 400 | Перевищено ліміт 3 початкових фото в заявці |
| `ERR_ORDER_ATTACHMENTS_LIMIT` | 400 | Перевищено ліміт 5 вкладень на замовлення |
| `ERR_INVALID_STATUS_TRANSITION` | 409 | Заборонений перехід статусу для цього `order_type` |
| `ERR_ORDER_NOT_OPEN` | 409 | Заявка вже закрита або виконавця вже обрано |
| `ERR_DUPLICATE_PROPOSAL` | 409 | Виконавець уже подав пропозицію на цей тендер |
| `ERR_CONVERSATION_READ_ONLY` | 403 | Співрозмовник видалив акаунт — чат доступний лише для читання |
| `ERR_MESSAGE_VALIDATION` | 400 | Порожнє повідомлення, >2000 символів або заборонене спам-посилання |
| `ERR_SOFT_REVIEW_NOT_ELIGIBLE` | 403 | Не виконано умови софт-відгуку (вік акаунту < 24 год, не підтверджено `+380`, статус `rejected`, або вже існує софт-відгук із цим `phone_hash`) |
| `ERR_MAPS_QUOTA_FALLBACK` | 200 | Сигнальний прапорець `fallback: "katottg"` при спрацюванні circuit-breaker |
| `ERR_MFA_REQUIRED` | 403 | Для адмін-дії потрібна сесія `aal2` (TOTP MFA) |

---

## 2. Каталог PostgreSQL RPC (`public.*`)

Усі RPC викликаються через `supabase.rpc('<name>', params)`. Критичні функції пошуку й переходів мають `SECURITY DEFINER` + `SET search_path = public, extensions` для високої продуктивності та атомарності.

### 2.1. Публічний пошук (`SECURITY DEFINER` — без per-row RLS)

| RPC | Режим | Вхідні параметри | Поведінка та повернення |
| :--- | :---: | :--- | :--- |
| **`search_specialists`** | `SECURITY DEFINER` | `p_category_id`, `p_settlement_id`, `p_lat`, `p_lng`, `p_radius_km`, `p_service_mode`, `p_query`, `p_verified_only`, `p_min_rating`, `p_sort` (`rating`\|`distance`\|`price_asc`), `p_limit`, `p_offset` | PostGIS `ST_DWithin` + `pg_trgm`; виключає `deleted_at IS NOT NULL`, `is_banned = true` і `blocked_users`; повертає **лише білий список публічних полів** (`user_id`, `display_name`, `specialist_type`, `tax_id_public` тільки для `company`, `is_verified`, `rating_avg`, `reviews_count`, `distance_km`, `price_from`, `avatar_url`). Якщо активний флаг `pro_promotions_enabled` — піднімає `is_pro = true` |
| **`search_open_tenders`** | `SECURITY DEFINER` | `p_category_ids[]`, `p_settlement_id`, `p_lat`, `p_lng`, `p_radius_km`, `p_service_mode`, `p_cursor_created_at`, `p_limit` | Повертає лише `order_type = 'tender' AND status = 'open'` із грубим `district_name`, `approx_location` та прев'ю фото. **Ніколи не джойнить `order_private_details`** |

### 2.2. Замовлення, пропозиції та контакти

| RPC | Режим | Вхідні параметри | Бізнес-логіка та гарантії |
| :--- | :---: | :--- | :--- |
| **`create_tender_order`** | `SECURITY DEFINER` | `p_category_id`, `p_title`, `p_description`, `p_service_mode`, `p_settlement_id`, `p_district_name`, `p_approx_lat`, `p_approx_lng`, `p_budget_from`, `p_budget_to`, `p_pricing_type`, `p_preferred_date`, `p_contact_phone`, `p_contact_telegram`, `p_contact_viber`, `p_exact_address`, `p_apartment_details`, `p_access_notes`, `p_photo_paths[]` | Перевіряє Rate Limit (**10 замовлень/добу**), `cardinality(p_photo_paths) <= 3`; атомарно вставляє `orders(order_type='tender', status='open', expires_at=now()+7d)`, `order_private_details`, `order_attachments(stage='initial')`, `order_status_history` |
| **`create_direct_order`** | `SECURITY DEFINER` | `p_specialist_id`, `p_category_id`, `p_title`, `p_description`, `p_service_mode`, `p_settlement_id`, `p_preferred_date`, `p_preferred_time_slot`, приватні поля, `p_photo_paths[]` | Rate Limit (**10/добу**), перевірка що майстер активний і не заблокований, макс. 3 фото; створює `orders(order_type='direct', status='requested', expires_at=now()+48h)` + `order_private_details` |
| **`respond_direct_order`** | `SECURITY DEFINER` | `p_order_id`, `p_action` (`accepted`\|`declined`\|`rescheduled`), `p_new_date`, `p_new_time_slot`, `p_reason` | Лише `assigned_specialist_id`; при `accepted` створює `conversations` і відкриває доступ до `order_private_details` через RLS; при `rescheduled` оновлює `expires_at = now() + 48h` |
| **`submit_proposal`** | `SECURITY DEFINER` | `p_order_id`, `p_price_amount`, `p_pricing_type`, `p_estimated_duration`, `p_message` | Перевіряє активний профіль виконавця, `order.status = 'open'`, Rate Limit (**5 пропозицій/добу/виконавець**), унікальність; інкрементує `orders.proposals_count` |
| **`withdraw_proposal`** | `SECURITY INVOKER` | `p_proposal_id` | Переводить власну `pending` пропозицію у `withdrawn` |
| **`accept_proposal`** | `SECURITY DEFINER` | `p_proposal_id` | `SELECT ... FOR UPDATE` на `orders`; перевіряє `client_id = auth.uid()` і `status = 'open'`; ставить `orders.status = 'assigned'`, `assigned_specialist_id`, обрану пропозицію `accepted`, решту `rejected`, створює `conversations` |
| **`transition_order_status`** | `SECURITY DEFINER` | `p_order_id`, `p_to_status`, `p_reason` | Валідує перехід за матрицею з [02b-user-flows-and-states.md](02b-user-flows-and-states.md) окремо для `tender`/`direct`/`direct_followup` та ролі викликача; записує `order_status_history` |
| **`log_contact_reveal`** | `SECURITY DEFINER` | `p_specialist_id`, `p_channel` (`phone`\|`telegram`\|`viber`) | Rate Limit (**20/год/користувач**); вставляє рядок у `contact_reveals`; повертає відкриті контакти майстра (`phone_public`, `telegram_username`, `viber_phone`) |
| **`confirm_followup_order`** | `SECURITY DEFINER` | `p_contact_reveal_id`, `p_category_id`, `p_title`, `p_service_date` | **Точка входу `direct_followup`:** викликається клієнтом після 24–48 год push (кнопка «Так, робота виконана»). Перевіряє `reveal.client_id = auth.uid()`, відсутність дубліката; створює `orders(order_type='direct_followup', status='pending_confirmation', referral_contact_reveal_id=p_contact_reveal_id, expires_at=now()+7d)` та ставить задачу на Push майстру |
| **`respond_followup_order`** | `SECURITY DEFINER` | `p_order_id`, `p_decision` (`confirmed`\|`rejected`), `p_reason` | Лише `assigned_specialist_id` у статусі `pending_confirmation`; при `confirmed` відкриває верифікований відгук (`1.0`); при `rejected` блокує софт-відгук (клієнт може оскаржити через `reports`) |

### 2.3. Чат, відгуки та видалення акаунту

| RPC | Режим | Вхідні параметри | Бізнес-логіка та валідація |
| :--- | :---: | :--- | :--- |
| **`send_chat_message`** | `SECURITY DEFINER` | `p_conversation_id`, `p_body`, `p_attachment_path` | 1) Перевіряє участь `auth.uid()` у розмові та `is_read_only = false` (інакше `ERR_CONVERSATION_READ_ONLY`); 2) Перевіряє Rate Limit (**60 повідомлень/хв**); 3) Валідує непорожній текст `1..2000` символів (або вкладення) і блокує заборонені фішинг/спам-домени через regex-фільтр; 4) Вставляє рядок у `messages`, оновлює `conversations.last_message_*`; 5) Викликає `realtime.send(payload, 'new_message', 'chat:' \|\| p_conversation_id, true)`. Фото з `messages.attachment_path` автоматично відображаються на екранах деталей замовлення (`C-09`, `C-10`, `P-07`) через `security_invoker` view **`public.order_media_gallery`** (без витрачання ліміту 5 вкладень `order_attachments`) |
| **`submit_review`** | `SECURITY DEFINER` | `p_order_id`, `p_rating_overall`, `p_rating_quality`, `p_rating_punctuality`, `p_rating_price`, `p_comment`, `p_photo_paths[]` | Rate Limit (**3 відгуки/год**); макс. 3 фото. **Гілка A (Верифікований, вага `1.00`):** `order.status IN ('completed', 'confirmed')`. **Гілка B (Софт-відгук, вага `0.35`):** `feature_flags.soft_reviews_enabled = true`, `order_type = 'direct_followup' AND status = 'expired'`, викликач є `client_id`, `is_phone_verified = true`, `profiles.created_at <= now() - interval '24 hours'`, і **`NOT EXISTS (SELECT 1 FROM reviews WHERE reviewer_phone_hash = v_phone_hash AND target_user_id = v_specialist_id AND is_verified_order = false)`**. Атомарно перераховує байєсівський `specialist_profiles.rating_avg` |
| **`request_account_deletion`** | `SECURITY DEFINER` | `p_reason` | Перевіряє відсутність незакритих `disputed` замовлень; виконує SQL-анонімізацію (`profiles`, `specialist_profiles`, `order_private_details`, `conversations.is_read_only = true`, `messages.sender_id = NULL`, `reviews.author_id = NULL`, запис у `deleted_phone_cooldowns` на 30 днів) — викликається з Edge Function `delete-account` |

### 2.4. Типізовані SQL-сигнатури всіх 15 RPC

Усі параметри й типи строго узгоджені з ENUM та DDL у [04-database-schema.md](04-database-schema.md):

```sql
-- 1. Публічний пошук майстрів (SECURITY DEFINER, без per-row RLS)
CREATE FUNCTION public.search_specialists(
  p_category_id    SMALLINT             DEFAULT NULL,
  p_settlement_id  BIGINT               DEFAULT NULL,
  p_lat            DOUBLE PRECISION     DEFAULT NULL,
  p_lng            DOUBLE PRECISION     DEFAULT NULL,
  p_radius_km      SMALLINT             DEFAULT 25,
  p_service_mode   public.service_mode  DEFAULT NULL,
  p_query          TEXT                 DEFAULT NULL,
  p_verified_only  BOOLEAN              DEFAULT false,
  p_min_rating     NUMERIC(3,2)         DEFAULT NULL,
  p_sort           TEXT                 DEFAULT 'rating', -- 'rating' | 'distance' | 'price_asc'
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
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, extensions;

-- 2. Стрічка відкритих тендерів для виконавця (SECURITY DEFINER, без order_private_details)
CREATE FUNCTION public.search_open_tenders(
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
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, extensions;

-- 3–4. Створення тендера та прямого замовлення (атомарний запис у orders + order_private_details)
CREATE FUNCTION public.create_tender_order(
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
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, extensions;

CREATE FUNCTION public.create_direct_order(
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
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public, extensions;

-- 5–9. Відповіді, пропозиції та переходи станів
CREATE FUNCTION public.respond_direct_order(
  p_order_id      UUID,
  p_action        TEXT, -- 'accepted' | 'declined' | 'rescheduled'
  p_new_date      DATE DEFAULT NULL,
  p_new_time_slot TEXT DEFAULT NULL,
  p_reason        TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.submit_proposal(
  p_order_id           UUID,
  p_price_amount       INTEGER,
  p_pricing_type       public.pricing_type,
  p_estimated_duration TEXT,
  p_message            TEXT
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.withdraw_proposal(
  p_proposal_id UUID
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path = public;

CREATE FUNCTION public.accept_proposal(
  p_proposal_id UUID
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.transition_order_status(
  p_order_id  UUID,
  p_to_status public.order_status,
  p_reason    TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

-- 10–12. Відкриття контактів та цикл direct_followup
CREATE FUNCTION public.log_contact_reveal(
  p_specialist_id UUID,
  p_channel       public.contact_channel DEFAULT 'phone'
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.confirm_followup_order(
  p_contact_reveal_id UUID,
  p_category_id       SMALLINT,
  p_title             TEXT,
  p_service_date      DATE DEFAULT CURRENT_DATE
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.respond_followup_order(
  p_order_id UUID,
  p_decision TEXT, -- 'confirmed' | 'rejected'
  p_reason   TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

-- 13–15. Чат, відгуки та видалення акаунту
CREATE FUNCTION public.send_chat_message(
  p_conversation_id UUID,
  p_body            TEXT DEFAULT NULL,
  p_attachment_path TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.submit_review(
  p_order_id           UUID,
  p_rating_overall     SMALLINT,
  p_rating_quality     SMALLINT DEFAULT NULL,
  p_rating_punctuality SMALLINT DEFAULT NULL,
  p_rating_price       SMALLINT DEFAULT NULL,
  p_comment            TEXT     DEFAULT NULL,
  p_photo_paths        TEXT[]   DEFAULT ARRAY[]::TEXT[]
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;

CREATE FUNCTION public.request_account_deletion(
  p_reason TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public;
```

### 2.5. JSON-приклади викликів та відповідей ключових RPC

#### `POST /rest/v1/rpc/create_tender_order`
```json
// Request
{
  "p_category_id": 2,
  "p_title": "Заміна змішувача на кухні та перевірка сифона",
  "p_description": "Потрібно демонтувати старий змішувач і встановити новий (вже куплений).",
  "p_service_mode": "at_client",
  "p_settlement_id": 1001,
  "p_district_name": "Оболонський район",
  "p_approx_lat": 50.501,
  "p_approx_lng": 30.498,
  "p_budget_from": 800,
  "p_budget_to": 1400,
  "p_pricing_type": "fixed",
  "p_preferred_date": "2027-01-15",
  "p_contact_phone": "+380671234567",
  "p_exact_address": "пр-т Володимира Івасюка, 24",
  "p_apartment_details": "кв. 45, під'їзд 2",
  "p_photo_paths": ["order-attachments/2027/01/sink-1.webp"]
}

// Response (200 OK)
{
  "order_id": "9f8e7d6c-5b4a-3210-fedc-ba9876543210",
  "order_type": "tender",
  "status": "open",
  "expires_at": "2027-01-22T10:00:00Z"
}
```

#### `POST /rest/v1/rpc/accept_proposal`
```json
// Request
{ "p_proposal_id": "12345678-aaaa-bbbb-cccc-1234567890ab" }

// Response (200 OK)
{
  "order_id": "9f8e7d6c-5b4a-3210-fedc-ba9876543210",
  "status": "assigned",
  "assigned_specialist_id": "55556666-7777-8888-9999-aaaabbbbcccc",
  "conversation_id": "f9e8d7c6-1111-2222-3333-444455556666",
  "rejected_proposals_count": 4
}
```

#### `POST /rest/v1/rpc/log_contact_reveal` → `confirm_followup_order` → `respond_followup_order`
```json
// 1. log_contact_reveal Request / Response
{ "p_specialist_id": "55556666-7777-8888-9999-aaaabbbbcccc", "p_channel": "phone" }
// -> 200 OK
{
  "contact_reveal_id": "aa11bb22-cc33-dd44-ee55-ff6677889900",
  "phone_public": "+380509876543",
  "telegram_username": "maksym_santehnik",
  "viber_phone": "+380509876543"
}

// 2. confirm_followup_order (клієнт після 24–48 год push)
{
  "p_contact_reveal_id": "aa11bb22-cc33-dd44-ee55-ff6677889900",
  "p_category_id": 2,
  "p_title": "Встановлення бойлера 80 л",
  "p_service_date": "2027-01-14"
}
// -> 200 OK
{
  "order_id": "bb22cc33-dd44-ee55-ff66-001122334455",
  "order_type": "direct_followup",
  "status": "pending_confirmation",
  "expires_at": "2027-01-21T12:00:00Z"
}

// 3. respond_followup_order (майстер)
{ "p_order_id": "bb22cc33-dd44-ee55-ff66-001122334455", "p_decision": "confirmed" }
// -> 200 OK
{ "order_id": "bb22cc33-dd44-ee55-ff66-001122334455", "status": "confirmed", "review_unlocked": true }
```

#### `POST /rest/v1/rpc/submit_review` (приклад софт-відгуку після 7-денного `expired`)
```json
// Request
{
  "p_order_id": "bb22cc33-dd44-ee55-ff66-001122334455",
  "p_rating_overall": 4,
  "p_rating_quality": 4,
  "p_rating_punctuality": 5,
  "p_rating_price": 4,
  "p_comment": "Роботу виконано якісно та вчасно.",
  "p_photo_paths": ["order-attachments/2027/01/boiler-done.webp"]
}

// Response (200 OK)
{
  "review_id": "cc33dd44-ee55-ff66-0011-223344556677",
  "is_verified_order": false,
  "rating_weight": 0.35,
  "specialist_new_rating_avg": 4.62
}
```

---

## 3. Каталог Supabase Edge Functions (`functions/v1/*`)

| Функція | Тригер / Виклик | Контракт та ключова логіка |
| :--- | :--- | :--- |
| **`auth-send-sms-hook`** | Supabase Auth Hook | Верифікує підпис Standard Webhooks (`v1,whsec_...`); перевіряє regex `+380` (відхиляє іноземні номери з `ERR_INVALID_UA_PHONE`), перевіряє `deleted_phone_cooldowns`, per-phone (`5/год`) та per-IP (`20/год`) лічильники; відправляє OTP через TurboSMS / AlphaSMS (з налаштовуваним провайдером через env `SMS_PROVIDER`) |
| **`dispatch-push`** | DB Webhook / `pg_cron` | Приймає подію, записує в `notifications`, читає активні `push_tokens`, батчить по 100 запитів в Expo Push API, деактивує `DeviceNotRegistered` токени |
| **`maps-autocomplete`** | Mobile (`POST`) | Вхід: `{ input, session_token, settlement_id? }`. Перевіряє `feature_flags.maps_autocomplete_enabled` та місячний лічильник (< 8 500 = 85% від 10K). При перевищенні або `false` повертає `{ fallback: "katottg", items: [...] }` із `ua_settlements` без виклику Google |
| **`maps-geocode`** | Mobile (`POST`) | Вхід: `{ place_id? , address_text? , session_token? }`. Спершу перевіряє `geocoding_cache` (`expires_at > now()`). Якщо miss — викликає Google Place Details Essentials (строгий `X-Goog-FieldMask: id,formattedAddress,location,addressComponents`) або Geocoding API, зберігає з `expires_at = now() + 30d` |
| **`verify-business-registry`** | Mobile / Admin (`POST`) | Вхід: `{ specialist_type: "fop" \| "company", tax_id }`. Валідує 10 цифр РНОКПП (ФОП) або 8 цифр ЄДРПОУ (компанія). Запитує OpenDataBot API; **якщо OpenDataBot недоступний / таймаут > 5 с** — повертає `{ verification_method: "manual", status: "queued_for_manual_check" }` без блокування подачі заявки |
| **`admin-decide-verification`** | Admin (`POST`) | Вимагає `is_moderator()` + `aal2`. Вхід: `{ request_id, decision: "approved" \| "rejected", decision_reason?, verification_method }`. Оновлює `verification_requests` (`files_purge_after = +7d` або `+30d`), `specialist_profiles.is_verified` (+ `tax_id_public` лише для `company`), пише `admin_audit_logs`, шле Push |
| **`purge-expired-kyc`** | `pg_cron` (щодня 03:00 UTC) | Знаходить заявки з `files_purge_after <= now() AND files_purged_at IS NULL`, видаляє файли з `kyc-documents`, обнуляє `*_path`, ставить `files_purged_at = now()`. Ідемпотентна |
| **`export-my-data`** | Mobile (`POST`) | Рахує `v_total = count(orders) + count(messages)` користувача. **Якщо `v_total <= 500`:** синхронно формує JSON (`profile`, `orders`, `reviews`, `messages`, `verification_status`, `contact_reveals`), кладе у `data-exports` і повертає **5-хв signed URL** (`{ mode: "sync", download_url, expires_in_sec: 300 }`). **Якщо `v_total > 500`:** створює рядок у `data_export_jobs(status='queued')` і повертає `{ mode: "async", job_id }` — воркер формує файл і шле Push «Ваш експорт даних готовий» (у MVP активується прапорцем `export_jobs_enabled`) |
| **`delete-account`** | Mobile (`POST`) | Викликає `request_account_deletion`, видаляє файли користувача з `avatars`/`portfolio`, викликає `supabase.auth.admin.deleteUser` (або анонімізацію `auth.users`), логує завершення |
| **`phase2-payment-webhook`** | Monobank / LiqPay / WayForPay | Каркас Етапу 2 (закритий `feature_flags.monetization_wallet_enabled` / `safe_deal_escrow_enabled`): верифікація HMAC/ECDSA-підпису, ідемпотентний запис у `wallet_transactions` / `escrow_payments`, виклик ПРРО |

### Приклад контракту `export-my-data`

```json
// POST /functions/v1/export-my-data (синхронний режим <= 500 записів)
// HTTP 200 OK
{
  "mode": "sync",
  "record_count": 142,
  "format": "application/json",
  "sections": ["profile", "orders", "reviews", "messages", "verification_status", "contact_reveals"],
  "download_url": "https://<project>.supabase.co/storage/v1/object/sign/data-exports/...?token=...",
  "expires_in_sec": 300
}

// POST /functions/v1/export-my-data (асинхронний режим > 500 записів)
// HTTP 202 Accepted
{
  "mode": "async",
  "job_id": "7d9c2b10-...",
  "record_count": 1240,
  "status": "queued",
  "message_uk": "Ваш архів великий. Ми підготуємо його у фоні та надішлемо сповіщення."
}
```

---

## 4. Протокол Supabase Realtime (Broadcast, Presence, `postgres_changes`)

Жорстке архітектурне правило розмежування каналів:

### 4.1. Чат — ТІЛЬКИ приватний Broadcast
- **Топік каналу:** `chat:{conversation_id}` (`config: { private: true }`).
- **Авторизація:** RLS-політика `realtime_chat_channel_auth` на `realtime.messages` перевіряє, що `auth.uid()` є `client_id` або `specialist_id` у `conversations`.
- **Потік запису та доставки (Write-First, Zero Spoofing):**
  1. Клієнт додає оптимістичне повідомлення в локальний UI зі статусом `sending`.
  2. Клієнт викликає `supabase.rpc('send_chat_message', ...)`.
  3. RPC атомарно зберігає повідомлення в `public.messages` і всередині БД викликає `realtime.send(...)` із подією `new_message`.
  4. Обидва клієнти отримують Broadcast-подію, дедуплікують за `message.id` і оновлюють кеш TanStack Query.
  5. При реконекті клієнт дотягує пропущені повідомлення запитом `messages WHERE conversation_id = $1 AND created_at > $last_seen_at`.

```json
// Broadcast payload (event: "new_message", topic: "chat:<conversation_id>")
{
  "id": "a1b2c3d4-...",
  "conversation_id": "f9e8d7c6-...",
  "sender_id": "11112222-...",
  "sender_display_name": "Максим К.",
  "body": "Добрий день! Можу приїхати завтра о 10:00.",
  "attachment_path": null,
  "created_at": "2027-01-10T09:15:22.104Z"
}
```

### 4.2. Typing Indicator — ТІЛЬКИ Presence (TTL 10 с + Fallback)
- На тому ж приватному каналі `chat:{conversation_id}` використовується `Presence` із payload `{ user_id, is_typing: true, updated_at }`.
- Автоматичне скидання стану через **10 секунд** без активності (TTL 10 с).
- **Fallback на Supabase Free:** якщо Presence повертає помилку підписки або перевищено ліміт одночасних конектів — клієнт тихо вимикає індикатор друку й перемикається на легкий **polling нових повідомлень кожні 5 с** лише поки відкритий екран `M-02`.

### 4.3. Статуси замовлень і пропозицій — `postgres_changes`
- Використовується **виключно** для низькочастотних оновлень `orders` (`filter: id=eq.{orderId}`) та `proposals` (`filter: order_id=eq.{orderId}`), коли користувач перебуває на екранах `C-09`, `C-10`, `P-07`.
- Обов'язковий `channel.unsubscribe()` при виході з екрана або переході додатку у background (економія квоти 200 concurrent connections на Free).

---

## 5. Rate Limits та Anti-Fraud (MVP без Redis)

Усі прикладні ліміти в MVP реалізуються **без Redis** — через `SELECT count(*) FROM ... WHERE user_id = auth.uid() AND created_at > now() - interval '...'` усередині `SECURITY DEFINER` RPC по складених індексах `(user_id, created_at DESC)` з [04-database-schema.md](04-database-schema.md).

| Дія / Ендпоінт | Ліміт | Де застосовується | Примітки |
| :--- | :--- | :--- | :--- |
| **SMS OTP (Project-wide)** | **`150–300` SMS / год** (дефолт Supabase `30/год` обов'язково підняти у Sprint 0!) | Supabase Auth `rate_limit_sms_sent` | Конфігурується на Free і Pro через Dashboard / Management API |
| **SMS OTP (Per user cooldown)** | **1 SMS / 60 секунд** | Supabase Auth `sms_max_frequency` | Таймер зворотного відліку на екрані `S-02` |
| **SMS OTP (Per phone / Per IP)** | **`5` SMS / номер / год**; **`20` SMS / IP / год** | Edge Function `auth-send-sms-hook` | + сувора валідація `+380` та перевірка 30-денного `deleted_phone_cooldowns` |
| **Подача пропозицій (`submit_proposal`)** | **`5` пропозицій / добу / виконавець** | RPC + `idx_proposals_rate_limit` | Захист від спам-відгуків у MVP |
| **Створення замовлень (`tender` + `direct`)** | **`10` замовлень / добу / клієнт** | RPC + `idx_orders_rate_limit` | Захист від фейкових заявок |
| **Показ контактів (`log_contact_reveal`)** | **`20` переглядів / год / користувач** | RPC + `idx_reveals_rate_limit` | Захист від парсингу бази телефонів майстрів |
| **Чат (`send_chat_message`)** | **`60` повідомлень / хв / користувач** | RPC + `idx_messages_rate_limit` | + ліміт 2000 символів і regex блокування фішинг-доменів |
| **Відгуки (`submit_review`)** | **`3` відгуки / год / користувач** | RPC + `idx_reviews_rate_limit` | + для софт-відгуків: вік акаунту ≥ 24 год, підтверджений `+380`, унікальний `(reviewer_phone_hash, target_user_id)` назавжди |

---

## 6. Матриця Push-сповіщень

Усі push-сповіщення йдуть через `dispatch-push` (Expo Push API) і дублюються в таблицю `notifications` (In-App центр `S-04`).

| Подія | Отримувач | Канали | Deep Link | Антиспам-правило |
| :--- | :--- | :---: | :--- | :--- |
| Новий тендер у категорії/зоні | Релевантні виконавці | Push + In-App | `eposluga://specialist/feed/{orderId}` | Макс. 5 push/год на виконавця, тихий час 22:00–08:00 (настроюється) |
| Нова пропозиція на тендер | Замовник | Push + In-App | `eposluga://client/orders/tender/{orderId}` | Агрегація при >3 пропозиціях за 5 хв |
| Пропозицію прийнято (`assigned`) | Обраний виконавець | Push + In-App | `eposluga://specialist/orders/{orderId}` | Миттєво (ігнорує тихий час не застосовується — high priority) |
| Новий прямий запит (`direct`) | Виконавець | Push + In-App | `eposluga://specialist/orders/{orderId}` | Миттєво |
| Нагадування про `direct` без відповіді (24 год) | Виконавець | Push + In-App | `eposluga://specialist/orders/{orderId}` | Макс. 1 нагадування (`reminder_sent_at`) |
| `direct` прострочено (`expired`, 48 год) | Замовник | Push + In-App | `eposluga://client/orders/direct/{orderId}` | 1 раз, з CTA створити тендер |
| Фоллоу-ап після `contact_reveal` (24–48 год) | Замовник | Push + In-App | `eposluga://client/followup/{revealId}` | **Суворо не більше 1 push на `contact_reveal`** (`followup_sent_at`) |
| Клієнт створив `direct_followup` | Виконавець | Push + In-App | `eposluga://specialist/orders/{orderId}` | 1 push + 1 нагадування на 5-й день до 7-денного `expired` |
| `direct_followup` підтверджено або `expired` (7д) | Замовник | Push + In-App | `eposluga://reviews/create/{orderId}` | 1 раз (розблокування верифікованого або софт-відгуку) |
| Нове повідомлення в чаті | Співрозмовник | Push | `eposluga://chats/{conversationId}` | Колапсування по `conversationId` (thread grouping) |
| Рішення по KYC (`approved` / `rejected`) | Виконавець | Push + In-App | `eposluga://specialist/verification` | Миттєво з коротким статусом |
| Асинхронний експорт даних готовий (`>500`) | Користувач | Push + In-App | `eposluga://settings/privacy-data` | 1 раз при `data_export_jobs.status = 'ready'` |
