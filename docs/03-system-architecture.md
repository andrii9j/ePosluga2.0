# 03. Системна архітектура — ePosluga2.0

## Зміст
1. [C4-діаграми (Context та Container)](#1-c4-діаграми-context-та-container)
2. [Архітектура мобільного додатку (`apps/mobile`)](#2-архітектура-мобільного-додатку-appsmobile)
3. [Архітектура бекенду на Supabase](#3-архітектура-бекенду-на-supabase)
4. [Геопошук по Україні та Google Maps Platform (SKU і fallback)](#4-геопошук-по-україні-та-google-maps-platform-sku-і-fallback)
5. [Storage, Realtime та комунікації](#5-storage-realtime-та-комунікації)
6. [Feature Flags та каталог аналітики PostHog](#6-feature-flags-та-каталог-аналітики-posthog)
7. [Бюджет інфраструктури (Free → Pro → 10K → 100K MAU) і тригери апгрейду](#7-бюджет-інфраструктури-free--pro--10k--100k-mau-і-тригери-апгрейду)
8. [Етап 2: Платежі, податкові реалії України (ФОП / ПРРО) та план виходу з BaaS](#8-етап-2-платежі-податкові-реалії-україни-фоп--прро-та-план-виходу-з-baas)

---

## 1. C4-діаграми (Context та Container)

### 1.1. C4 Level 1 — System Context

```mermaid
flowchart TD
    Client["Замовник (iOS / Android / Web-прев'ю)"]
    Spec["Виконавець: Фізособа / ФОП / Компанія (iOS / Android)"]
    Admin["Фаундер / Модератор (Веб-браузер + TOTP MFA)"]

    System["Платформа ePosluga2.0 (Маркетплейс послуг України)"]

    SMS["Український SMS-шлюз (TurboSMS / AlphaSMS / eSputnik)"]
    Push["Expo Push Service (APNs / FCM)"]
    Maps["Google Maps Platform (Maps SDK, Places, Geocoding)"]
    EDR["OpenDataBot / Реєстр ЄДР (РНОКПП і ЄДРПОУ)"]
    Obs["Sentry + PostHog"]
    Pay["Платіжні шлюзи Етапу 2 (Monobank / LiqPay / WayForPay + ПРРО)"]

    Client --> System
    Spec --> System
    Admin --> System

    System --> SMS
    System --> Push
    System --> Maps
    System --> EDR
    System --> Obs
    System -.-> Pay
```

### 1.2. C4 Level 2 — Container Architecture

```mermaid
flowchart TD
    subgraph ClientTier["Клієнтський шар"]
        Mobile["apps/mobile: Expo + React Native + Expo Router + Expo Router Web (TS)"]
        AdminApp["apps/admin: Next.js App Router + Tailwind + shadcn/ui (Vercel / CF Pages)"]
    end

    subgraph SupabaseEU["Supabase Platform (Регіон: eu-central-1, Франкфурт)"]
        Auth["Supabase Auth (Phone +380 Hook, Google, Apple, Custom Access Token Hook, TOTP MFA)"]
        PostgREST["PostgREST API + PostgreSQL RLS"]
        RPC["SECURITY DEFINER RPCs (Пошук PostGIS, Статуси, Rate Limits, Чат)"]
        PG["PostgreSQL 17 + PostGIS + pg_trgm + pg_cron + Vault"]
        Realtime["Supabase Realtime (Broadcast чат + Presence 10s + Postgres Changes статуси)"]
        Storage["Supabase Storage (Публічні медіа + Приватні kyc-documents і data-exports)"]
        Edge["Supabase Edge Functions (Deno / TypeScript)"]
    end

    Mobile --> Auth
    Mobile --> PostgREST
    Mobile --> RPC
    Mobile --> Realtime
    Mobile --> Storage
    Mobile --> Edge

    AdminApp --> Auth
    AdminApp --> PostgREST
    AdminApp --> Storage
    AdminApp --> Edge

    PostgREST --> PG
    RPC --> PG
    Realtime --> PG
    Edge --> PG
    Auth --> Edge
```

---

## 2. Архітектура мобільного додатку (`apps/mobile`)

| Шар | Технологія | Призначення |
| :--- | :--- | :--- |
| **Фреймворк** | Expo SDK (Managed / Prebuild для нативних карт) + TypeScript | Єдина кодова база для iOS, Android та веб-прев'ю (**Expo Router Web**) |
| **Навігація** | Expo Router (file-based) | Окремі layout-групи `(auth)`, `(client)`, `(specialist)`, deep links |
| **Серверний стан і оффлайн** | TanStack Query v5 + MMKV persister + NetInfo | Кешування каталогу, КАТОТТГ, чатів, автоматична інвалідація |
| **Клієнтський UI-стан** | Zustand | Активна роль (`client`/`specialist`), фільтри пошуку, чернетки заявок |
| **Форми та валідація** | React Hook Form + Zod (`packages/shared`) | Спільні схеми валідації `+380`, лімітів фото, бюджету, тексту |
| **Стилізація** | NativeWind v4 (Tailwind для RN) | Швидкий адаптивний UI з дотриманням WCAG 2.1 AA |
| **Карти** | `react-native-maps` (провайдер Google Maps на Android та iOS) | Відображення пінів майстрів і вибір зони виїзду |
| **Компресія медіа** | `expo-image-manipulator` | Примусова компресія фото **≤ 300 KB**, WebP/JPEG `q=80`, макс. `1600px` |
| **Спостережуваність** | `@sentry/react-native`, `posthog-react-native` | Краші, продуктова аналітика, UI-експерименти |

---

## 3. Архітектура бекенду на Supabase

Регіон розгортання: **`eu-central-1` (Франкфурт)** — мінімальна мережева затримка до України (~35–45 мс) і зберігання даних у межах ЄС (відповідність вимогам транскордонної передачі ПД).

### 3.1. Розподіл відповідальності між шарами

| Шар Supabase | Що виконується тут | Чому саме цей шар |
| :--- | :--- | :--- |
| **PostgREST + RLS** | Прості CRUD-читання власних даних (`profiles`, `favorites`, `notifications`, `order_private_details`, `orders` власника/призначеного) | Мінімум бойлерплейту, декларативний захист на рівні кожного рядка |
| **PostgreSQL `SECURITY DEFINER` RPC** | **Публічний пошук (`search_specialists`, `search_open_tenders`)**, атомарні бізнес-переходи (`accept_proposal`, `transition_order_status`, `send_chat_message`, `submit_review`), перевірка Rate Limits без Redis | 1) Уникає per-row RLS-навантаження на PostGIS-запитах каталогу при 10K–100K+ рядках; 2) Повертає строго білий список публічних полів; 3) Гарантує ACID-атомарність |
| **Supabase Edge Functions (Deno / TS)** | Зовнішні HTTP-інтеграції та секретні API-ключі: `auth-send-sms-hook`, `dispatch-push`, `maps-autocomplete`, `maps-geocode`, `verify-business-registry`, `admin-decide-verification`, `purge-expired-kyc`, `export-my-data`, `delete-account`, `phase2-payment-webhook` | Секрети не потрапляють у клієнт; контрольовані таймаути, ретраї та аудит |
| **`pg_cron` (ідемпотентні задачі)** | Автозакриття `tender` (7d), `direct` (48h) і `direct_followup` (7d); нагадування по `direct` (24h); розсилка follow-up по `contact_reveals` (24–48h); очищення `geocoding_cache` (>30d); запуск `purge-expired-kyc` | Працює на Free і Pro; усі джоби ідемпотентні з `pg_try_advisory_lock` і реєструються окремим скриптом поза `pg_dump`/restore |

### 3.2. Продуктивність PostGIS + RLS (`search_specialists`)
**Критичний архітектурний інваріант:** прямий запит клієнта до `specialist_profiles` через PostgREST із PostGIS-фільтром та RLS на 10K+ записів спричиняє виконання RLS-предикатів на кожному рядку. Тому:
- Публічний пошук виконується **виключно** через `public.search_specialists(...)` із атрибутом `SECURITY DEFINER` і `SET search_path = public, extensions`.
- Усередині RPC використовується PostGIS `ST_DWithin(sp.base_location, user_point, radius_m)` по `GIST`-індексу + `pg_trgm` для нечіткого пошуку українською, а на вихід повертаються **лише публічні колонки** (без `tax_id_private`, без видалених профілів `deleted_at IS NOT NULL`, без заблокованих користувачів).
- Прямий PostgREST `SELECT` на `specialist_profiles` захищений RLS для власного редагування та точкового перегляду профілю.

### 3.3. Auth Hooks та ліміти SMS (верифіковано за документацією Supabase)
- **`Send SMS Hook` (`auth-send-sms-hook`):** офіційно доступний **на Free і Pro планах**. Приймає payload від Supabase Auth, перевіряє валідність `+380`, відсутність у `deleted_phone_cooldowns`, per-phone (`5/год`) та per-IP (`20/год`) ліміти, і відправляє OTP через українського провайдера (TurboSMS / AlphaSMS / eSputnik).
- **Project-wide `rate_limit_sms_sent`:** у Supabase за замовчуванням дорівнює **30 SMS/год на весь проєкт**! Налаштовується (на Free і Pro) через Dashboard (`Authentication → Rate Limits`) або Management API — у Sprint 0 піднімається до `150–300/год`.
- **`Custom Access Token Hook`:** доступний на Free і Pro; конфігурується скриптом Management API у Sprint 0; додає `app_metadata.admin_role` у JWT. Резервний механізм — `feature_flags.admin_use_roles_table_override` (деталі в [02c-admin-panel.md](02c-admin-panel.md) та [09-runbook.md](09-runbook.md)).

---

## 4. Геопошук по Україні та Google Maps Platform (SKU і fallback)

### 4.1. Двошарова геомодель та Google ToS
1. **Шар 1 — Локальний довідник `ua_settlements` (КАТОТТГ):** ~29 000 населених пунктів України (область → район → громада → місто/село). Координати центроїдів (`center_point`) наповнюються **виключно з відкритих джерел (КАТОТТГ + OpenStreetMap / GeoNames)**, а **не** з Google Geocoding API. Це гарантує повну відповідність Google Maps Platform Terms of Service.
2. **Шар 2 — Google Maps Platform:** використовується для відображення інтерактивної карти на iOS/Android, автодоповнення вулиці/будинку при створенні виїзного замовлення (`at_client`) та разового геокодування точної адреси.
3. **Політика кешування за Google ToS §3.2.3:**
   - `place_id` дозволено зберігати безстроково → зберігається в `ua_settlements.google_place_id` та `geocoding_cache.place_id`.
   - `lat` / `lng` із Google Geocoding кешуються в `geocoding_cache` **максимум на 30 днів** (`expires_at = cached_at + interval '30 days'`), після чого `lat`/`lng` щоночі очищаються через `pg_cron`.

### 4.2. Актуальна таблиця Google Maps SKU (модель після березня 2025)

З 1 березня 2025 року Google скасував універсальний кредит 200 USD/міс і запровадив **безкоштовні місячні квоти на кожен окремий SKU** (Essentials: 10 000/міс, Pro: 5 000/міс, Enterprise: 1 000/міс):

| SKU Google Maps Platform | Категорія | Безкоштовна квота / міс | Тариф понад квоту | Очікуваний обсяг (Пілот MVP) | Очікувана вартість (MVP) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **Maps SDK for Android & iOS** | Essentials (Mobile) | **Безліміт** | 0 USD | 15 000–50 000 відкриттів карти | **0 USD** |
| **Autocomplete Requests** (через `maps-autocomplete`) | Essentials | **10 000 запитів** | 2.83 USD / 1 000 | 3 000–7 000 запитів (debounce ≥ 350 мс, мін. 3 символи) | **0 USD** |
| **Places API Place Details Essentials** (лише поля `id,formattedAddress,location,addressComponents`) | Essentials | **10 000 запитів** | 5.00 USD / 1 000 | 1 000–3 000 обраних адрес | **0 USD** |
| **Geocoding API** (через `maps-geocode`) | Essentials | **10 000 запитів** | 5.00 USD / 1 000 | 500–2 000 запитів (з 30-денним кешем) | **0 USD** |
| *Pro / Enterprise Places SKUs* | *Не використовуємо* | *5 000 / 1 000* | *Вище* | *Заблоковано FieldMask-ом* | **0 USD** |

> **Захист від несподіваних рахунків (Circuit-Breaker Fallback):**
> 1. Усі виклики Places/Geocoding проходять через Edge Functions (`maps-autocomplete`, `maps-geocode`) із обов'язковим `Session Token`, жорстким `FieldMask` (лише Essentials) і лічильником місячного споживання.
> 2. При досягненні **85% безкоштовної квоти** (8 500 викликів/міс) система автоматично надсилає P2-алерт фаундеру і перемикає `feature_flags.maps_autocomplete_enabled = false` → мобільний додаток безшовно переходить на локальний пошук міста/району по `ua_settlements` (КАТОТТГ) + ручне введення вулиці (0 USD витрат).
> 3. У Google Cloud Console виставляються жорсткі денні квоти (`Requests per day`) і Budget Alerts на 5 USD / 15 USD / 30 USD.

---

## 5. Storage, Realtime та комунікації

### 5.1. Політика Supabase Storage (MVP — тільки Supabase Storage)
Для мінімізації складності MVP усі файли зберігаються в **Supabase Storage** (без додаткового S3/R2 на старті). Оскільки ліміт Supabase Free — **1 GB Storage** та **5 GB uncached + 5 GB cached Egress**, діють 3 обов'язкові бар'єри:
1. **Примусова компресія на клієнті (`expo-image-manipulator`):** ≤ **300 KB**, WebP/JPEG `q=80`, макс. `1600px`.
2. **Жорсткі ліміти кількості файлів (БД + RPC):** макс. **10** `portfolio_items` / профіль (~3 MB макс. на майстра), макс. **3** фото при створенні заявки, макс. **5** `order_attachments` / замовлення.
3. **Короткий retention приватних бакетів:** `kyc-documents` автовидаляється через 7/30 днів; `data-exports` — через 24 год.

| Бакет | Тип доступу | Макс. розмір (сервер) | Retention / Кеш |
| :--- | :--- | :---: | :--- |
| `avatars` | Public + CDN cache | 350 KB | Перезапис при оновленні |
| `portfolio` | Public + CDN cache | 512 KB | До видалення / видалення акаунту (макс. 10) |
| `order-attachments` | Authenticated (учасники / відкриті тендери) | 512 KB | 180 днів після закриття замовлення (опційно) |
| `chat-media` | Private (signed URL для учасників `conversation`) | 512 KB | До видалення акаунтів обох сторін |
| `kyc-documents` | **Strict Private** (signed URL 5 хв лише для `is_moderator()`) | 2 MB | **7 днів після схвалення / 30 днів після відхилення** |
| `data-exports` | **Strict Private** (signed URL 5 хв лише для власника) | 25 MB | **24 години** |

> *Опція Етапу 2+:* якщо після переходу на Supabase Pro (100 GB Storage / 250 GB Egress) медіа-трафік зросте вище 250 GB/міс, публічні бакети `portfolio` й `order-attachments` можна винести в **Cloudflare R2** (10 GB Free, 0 USD egress) без зміни схеми БД (змінюється лише базовий URL бакету).

### 5.2. Архітектура Supabase Realtime (жорстке розмежування)

| Механізм Realtime | Для чого використовується | Чому саме так і fallback |
| :--- | :--- | :--- |
| **Broadcast (приватні канали)** | **Чат (`chat:{conversation_id}`)** | `postgres_changes` не масштабується під чат (дорогий WAL-стрім + per-subscriber RLS). Повідомлення спочатку зберігається через `send_chat_message` RPC і транслюється через `realtime.send` у приватний канал із RLS на `realtime.messages` |
| **Presence (TTL 10 с)** | Індикатор «друкує...» всередині відкритого `M-02` | З'єднання активне лише поки відкритий екран чату; якщо на Free виникає обмеження Presence або таймаут — graceful degradation (polling нових повідомлень кожні 5 с / вимкнення індикатора друку без деградації чату) |
| **`postgres_changes`** | Низькочастотні оновлення статусів `orders` і `proposals` на відкритих екранах | Малий обсяг подій, обов'язковий фільтр за `order_id` або `user_id`; відписка при згортанні додатку (економія ліміту 200 конектів на Free) |

---

## 6. Feature Flags та каталог аналітики PostHog

### 6.1. Єдине правило розмежування Feature Flags (антипатерн дублювання)
> **Джерело істини для бізнес-логіки — виключно PostgreSQL `public.feature_flags`; для UX/UI-експериментів — виключно PostHog Flags. Якщо флаг впливає на RPC, RLS, квоти або помилки API — він живе ТІЛЬКИ в Postgres і ніколи не дублюється в PostHog.**

| Ключ у `public.feature_flags` | Значення MVP | Призначення |
| :--- | :---: | :--- |
| `admin_use_roles_table_override` | `false` | Аварійний відкат при збої `Custom Access Token Hook` (перемикається через SQL) |
| `maps_autocomplete_enabled` | `true` | Circuit-breaker Google Places Autocomplete (автоматично `false` при 85% квоти → КАТОТТГ) |
| `soft_reviews_enabled` | `true` | Дозвіл софт-відгуків після 7-денного `expired` для `direct_followup` |
| `export_jobs_enabled` | `false` | Асинхронний експорт `data_export_jobs` для акаунтів із > 500 записами (Етап 2) |
| `monetization_wallet_enabled` | `false` | Увімкнення плати за тендерні відгуки з гаманця майстра (Етап 2) |
| `pro_promotions_enabled` | `false` | Пріоритет PRO/TOP у `search_specialists` (Етап 2) |
| `safe_deal_escrow_enabled` | `false` | Увімкнення «Безпечної угоди» (Етап 2) |

### 6.2. Каталог продуктових подій PostHog (без PII!)
Усі події надсилаються з анонімізованим `user_id` (UUID), **без передачі телефонів, ПІБ, РНОКПП чи текстів чату**:

| Назва події | Ключові властивості | Воронка / Призначення |
| :--- | :--- | :--- |
| `auth_completed` | `method` (`phone_ua`/`google`/`apple`), `is_new_user` | Конверсія реєстрації |
| `role_switched` | `from_mode`, `to_mode` | Залучення двосторонньої аудиторії |
| `specialist_search_executed` | `category_slug`, `settlement_id`, `service_mode`, `results_count`, `used_map` | Якість пошуку та нульові видачі |
| `contact_revealed` | `specialist_id`, `category_slug`, `channel` (`phone`/`telegram`/`viber`) | Конверсія каталогу в ліди |
| `order_created` | `order_type` (`tender`/`direct`), `category_slug`, `service_mode`, `photos_count` | Створення попиту |
| `proposal_submitted` | `order_id`, `time_since_order_min`, `pricing_type` | Ліквідність тендерів (TTFP) |
| `proposal_accepted` | `order_id`, `proposals_count_total` | Конверсія тендера в угоду |
| `followup_confirmed` | `contact_reveal_id`, `action` (`client_created`/`specialist_confirmed`/`specialist_rejected`) | Воронка `reveal → review` |
| `order_completed` | `order_type`, `category_slug` | **North Star Metric** |
| `review_left` | `is_verified_order`, `rating_overall`, `has_photos` | Наповнення системи довіри |
| `chat_message_sent` | `has_attachment`, `delivery_ms` | Активність і SLO чату |
| `kyc_submitted` | `specialist_type`, `verification_method` | Конверсія у верифікованих майстрів |

### 6.3. PII-маскування в PostHog Session Replay (ЗУ «Про захист персональних даних»)
При використанні PostHog Session Replay (Expo Development Build / Expo Router Web / `apps/admin`) діють обов'язкові правила маскування за замовчуванням:
- **Глобальний дефолт:** `maskAllTextInputs: true`, `maskAllSandboxedViews: true` (для React Native) та `maskAllInputs: true` (для Web).
- **Явне виключення (`ph-no-capture` / `accessibilityLabel` blocklist):** усі компоненти, що відображають `phone`, `verification_requests.tax_id_private` (РНОКПП), `order_private_details` (точна адреса, домофон, телефон клієнта), прев'ю `kyc-documents` та вміст повідомлень `M-02`, ніколи не записуються у replay-кадри.
- **Адмін-панель (`apps/admin`):** Session Replay **повністю вимкнений** на маршрутах `/kyc/*` та `/users/*`, щоб унеможливити потрапляння персональних документів у зовнішній сервіс аналітики.

---

## 7. Бюджет інфраструктури (Free → Pro → 10K → 100K MAU) і тригери апгрейду

### 7.1. Реалістичні квоти Free та пороги обов'язкового переходу на Pro

| Ресурс | Ліміт Supabase Free (0 USD) | Ліміт Supabase Pro (25 USD/міс) | Жорсткий тригер переходу на Pro |
| :--- | :--- | :--- | :--- |
| **Database Size** | 500 MB (Shared CPU, 500 MB RAM) | 8 GB (Micro compute включено) | **≥ 350 MB (70%)** або перші стабільні щоденні замовлення |
| **File Storage** | **1 GB** (макс. 50 MB/файл) | **100 GB** (далі 0.0213 USD/GB) | **≥ 700 MB (70%)** |
| **Egress (Bandwidth)** | **5 GB uncached + 5 GB cached / міс** | **250 GB + 250 GB / міс** | **≥ 3.5 GB (70%)** будь-якого egress |
| **Realtime Connections** | **200 concurrent peak** | **500 concurrent peak** (+10 USD/1K) | **> 120 одночасних конектів (60%)** |
| **Realtime Messages** | **2M повідомлень / міс** | **5M повідомлень / міс** (+2.50 USD/1M) | **> 1.2M повідомлень / міс (60%)** |
| **Доступність і бекапи** | Автопауза через 7 днів неактивності, **без бекапів** | Без пауз, щоденні бекапи (7 днів) | Обов'язково після пілотного прогріву / перед першою платною рекламою |

### 7.2. Помісячний кошторис за етапами зростання

| Сервіс | Етап 0: М'який запуск (0–500 MAU, Free-старт) | Етап 1: Активний пілот (500–3K MAU) | Етап 2: Ріст (10K MAU) | Етап 3: Вся Україна (100K MAU) |
| :--- | :---: | :---: | :---: | :---: |
| **Supabase** | Free: **0 USD** | Pro (Micro): **25 USD** | Pro + Small Compute + overage: **45–65 USD** | Pro + Large Compute + Realtime/Egress: **220–350 USD** |
| **Google Maps Platform** (Maps SDK = 0 USD; Essentials = 10K free) | В межах free caps: **0 USD** | В межах free caps + КАТОТТГ fallback: **0–10 USD** | Понад 10K Autocomplete/Details: **40–90 USD** | Оптимізовано КАТОТТГ + квоти / міграція на Mapbox: **250–500 USD** |
| **Український SMS-шлюз** (~1 грн / 0.025 USD за SMS, лише `+380`) | ~300 SMS: **~8 USD** | ~1 500 SMS: **~35 USD** | ~5 000 SMS: **~120 USD** | ~25 000 SMS (+ частка Google/Apple OAuth): **~500–600 USD** |
| **Sentry** (Developer Free: 5K errors/міс, 1 dev) | Developer Free: **0 USD** | Developer Free: **0 USD** | Team (50K errors, >1 dev): **26 USD** | Team + overage: **60–100 USD** |
| **PostHog** (Free: 1M events + 1M flags/міс) | Free: **0 USD** | Free: **0 USD** | Free: **0 USD** | Pay-as-you-go (>1M events): **50–150 USD** |
| **Admin Hosting** (Vercel Hobby / Cloudflare Pages) | Free: **0 USD** | Free: **0 USD** | Pro (20 USD) / CF Pages Free: **0–20 USD** | **20–40 USD** |
| **Expo Push + EAS Build** (Free tier 30 builds/міс) | Free: **0 USD** | Free: **0 USD** | Free / Starter: **0–19 USD** | Production: **99 USD** |
| **Домен + OpenDataBot API** | ~2 USD (домен) + Free/ручний ЄДР | **~10–15 USD** | **~30 USD** | **~60 USD** |
| **РАЗОМ / місяць** | **~10 USD / міс** | **~70–85 USD / міс** | **~260–370 USD / міс** | **~1 260–1 900 USD / міс** |

> *Одноразові / річні збори сторів (поза щомісячним бюджетом):* Google Play Developer (**25 USD** одноразово), Apple Developer Program (**99 USD / рік**).

---

## 8. Етап 2: Платежі, податкові реалії України (ФОП / ПРРО) та план виходу з BaaS

### 8.1. Адаптер платежів і «Безпечна угода» (Етап 2)
Усі платежі Етапу 2 абстрагуються інтерфейсом `PaymentProviderAdapter` у Edge Function `phase2-payment-webhook` із підтримкою:
- **Monobank Acquiring (plata by mono)** — підтримка холдування (`hold` → `finalize` / `cancel`), Apple Pay / Google Pay, швидкі виплати.
- **LiqPay / WayForPay** — резервні шлюзи та спліт-платежі (split payments / маркетплейс-комісія).
- Усі фінансові операції гаманця записуються в ідемпотентний журнал `wallet_transactions` (у копійках `BIGINT`, заборона `UPDATE`/`DELETE`, обов'язковий `idempotency_key`).

### 8.2. Українські податкові та фіскальні нюанси (для запуску монетизації в Етапі 2)
- **Форма оператора платформи:**
  - **ФОП 2-ї групи (єдиний податок):** **НЕ підходить** для надання рекламних/інформаційних послуг юридичним особам та платникам на загальній системі (дозволено лише населенню та платникам ЄП).
  - **ФОП 3-ї групи (5% без ПДВ або 3% + ПДВ):** оптимальний варіант для старту монетизації ePosluga2.0 (робота і з фізособами, і з ФОП, і з ТОВ; ліміт річного доходу 1167 МЗП; при перевищенні або масштабуванні — перехід на **ТОВ**).
- **Фіскалізація (ПРРО):** при прийманні інтернет-еквайрингу (Monobank / LiqPay / WayForPay) за власні послуги платформи (поповнення гаманця, PRO-просування, комісія) обов'язкова видача фіскального чека через **ПРРО** (API **Checkbox** або **Вчасно.Каса**) — інтеграція закладається в `phase2-payment-webhook` перед увімкненням `monetization_wallet_enabled`.
- **Агентська / транзитні кошти для «Безпечної угоди» (escrow):** щоб уся сума послуги майстра не оподатковувалася як дохід платформи (5% від усього обороту замість 5% від комісії), необхідно використовувати **спліт-платіж на боці ліцензованого платіжного провайдера** (кошти майстра йдуть напряму на його рахунок після розблокування холду, а на рахунок платформи — лише комісія) та оформити договір комісії/агентський договір із юристом.

### 8.3. Відсутність Vendor Lock-In (стратегія міграції з Supabase)
Уся бізнес-логіка базується на стандартному **PostgreSQL 17 + PostGIS + SQL RPC**, а не на пропрієтарних NoSQL-форматах. При гіперрості (>100K MAU) можлива поетапна міграція:
1. Винесення Edge Functions у контейнерний **NestJS / Fastify** сервіс на Hetzner / AWS `eu-central-1` без зміни клієнтських контрактів.
2. Винесення публічних фото у **Cloudflare R2** (0 USD egress).
3. Переїзд БД через `pg_dump` / логічну реплікацію на керований PostgreSQL або self-hosted Supabase.
