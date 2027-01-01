# ePosluga2.0 — Специфікація та архітектура маркетплейсу послуг

**ePosluga2.0** — універсальний мобільний маркетплейс виключно для послуг на всій території України (інтерфейс і метадані виключно українською мовою, `uk-UA`).

Цей репозиторій на поточному етапі містить повний інженерний, продуктовий, юридичний та операційний пакет документації (**Specification-First**), готовий до передачі в розробку MVP без архітектурних прогалин.

---

## Огляд продукту та стеку

| Напрям | Вибір для ePosluga2.0 |
| :--- | :--- |
| **Формат продукту** | Гібридний маркетплейс послуг: тендери (`tender`), прямі запити з каталогу (`direct`) та верифіковане підтвердження угод після показу контактів (`direct_followup`) |
| **Ролі** | Один застосунок і один акаунт із перемикачем **«Замовник / Виконавець»**; окрема веб-адмінка для `moderator` / `super_admin` |
| **Типи виконавців** | Індивідуальні майстри (`individual`), ФОП (`fop` — РНОКПП) та юридичні особи (`company` — ЄДРПОУ) |
| **Мобільний клієнт і Web-прев'ю** | React Native (**Expo + Expo Router + Expo Router Web + TypeScript**), TanStack Query, Zustand, Zod |
| **Веб-адмінка** | **Next.js App Router** (`apps/admin`), обов'язковий TOTP MFA |
| **Бекенд і БД** | **Supabase** (PostgreSQL + PostGIS + `pg_trgm` + Auth + Realtime Broadcast + Storage + Edge Functions + `pg_cron`) |
| **Географія та карти** | **Google Maps Platform** (Maps SDK mobile + Places/Geocoding Essentials) + локальний довідник **КАТОТТГ** із відкритими координатами (OSM / GeoNames) |
| **Спостережуваність та аналітика** | **Sentry** (помилки та краші) + **PostHog** (продуктова аналітика та UI-експерименти) |
| **Стартова модель витрат** | Запуск на Free-планах (**Supabase Free**, Google Maps у межах free SKU caps, Sentry/PostHog Free, SMS за фактом) із жорсткими тригерами апгрейду на **Supabase Pro (25 USD/міс)** |

---

## Ключові архітектурні інваріанти

Будь-який розробник, який приєднується до проєкту, має дотримуватися цих 10 непорушних правил:

1. **Supabase Auth `rate_limit_sms_sent` за замовчуванням = 30 SMS/год на весь проєкт.** Перед будь-яким публічним чи пілотним запуском ліміт обов'язково піднімається до `150–300/год` через Dashboard або Management API (`PATCH /v1/projects/$PROJECT_REF/config/auth`, працює і на Free, і на Pro). Phone OTP дозволено **виключно для українських номерів `+380`**; користувачі за кордоном входять через Google / Apple Sign-In.
2. **RLS у PostgreSQL фільтрує рядки, а не колонки.** Приватні контакти й точна адреса клієнта фізично винесені в окрему таблицю `order_private_details` із власною RLS-політикою. Так само `specialist_profiles.tax_id_public` зберігає **лише публічний ЄДРПОУ юросіб**, тоді як **РНОКПП ФОП** ізольовано в `verification_requests.tax_id_private`.
3. **Публічний пошук каталогу й тендерів працює через `SECURITY DEFINER` RPC** (`search_specialists`, `search_open_tenders`), щоб уникнути per-row RLS-навантаження на PostGIS-запитах при масштабуванні, повертаючи строго білий список публічних полів.
4. **Realtime-чат — виключно Broadcast, не `postgres_changes`.** Повідомлення спершу атомарно зберігається через `send_chat_message` RPC і транслюється у приватний канал `chat:{conversation_id}` (авторизація через RLS на `realtime.messages`). `postgres_changes` використовується тільки для низькочастотних статусів `orders` і `proposals`; `Presence` — лише для typing indicator (TTL 10 с із fallback).
5. **Обов'язкова компресія медіа та жорсткі ліміти для захисту Supabase Storage (1 GB на Free).** Усі фото стискаються на клієнті через `expo-image-manipulator` до **≤ 300 KB** (WebP/JPEG `q=80`, макс. `1600px`). Ліміти: макс. **10 фото** в портфоліо, макс. **5 вкладень** на замовлення (з них макс. **3** при створенні заявки).
6. **Відкриті контакти майстра + петля відгуків (`contact_reveals`).** У каталозі майстер не може приховати контакти; кнопка «Показати контакти» фіксує `contact_reveals` і запускає одноразовий фоллоу-ап через 24–48 год → `direct_followup` → верифікований відгук (вага `1.0`) або 7-денний софт-відгук (вага `0.35`, захист від перереєстрації через `phone_hash`).
7. **Google Maps ToS та квоти (після березня 2025).** `place_id` зберігається постійно (`ua_settlements.google_place_id`), координати `lat`/`lng` із Google Geocoding кешуються в `geocoding_cache` **не довше 30 днів** (`pg_cron`). Довідник `ua_settlements` (КАТОТТГ) наповнюється виключно з відкритих джерел (OSM/GeoNames) і слугує circuit-breaker fallback при 85% безкоштовної квоти Google Autocomplete.
8. **PRO/TOP-просування та Apple App Store Guideline 3.1.1.** В iOS-білді повністю відсутні кнопки купівлі PRO, цінники чи зовнішні лінки оплати (лише статус / активація промокоду). Реальні послуги в Етапі 2 («Безпечна угода») звільнені від IAP за правилом 3.1.3(e).
9. **Розмежування Feature Flags без дублювання.** Таблиця PostgreSQL `feature_flags` — єдине джерело істини для серверної бізнес-логіки та RPC-обмежень (включно з аварійним `admin_use_roles_table_override`); PostHog Flags — виключно для UI/A-B експериментів.
10. **Ізоляція KYC-документів (без Дія та BankID).** Файли в приватному бакеті `kyc-documents` доступні лише через 5-хв signed URL модераторам і автоматично видаляються через **7 днів після схвалення** або **30 днів після відхилення** (для оскарження), зі збереженням `HMAC-SHA256` хешу документа та повного аудиту рішення.

---

## Навігація по документації

| № | Документ | Опис вмісту |
| :-: | :--- | :--- |
| **01** | [Продуктові вимоги (PRD)](docs/01-product-requirements.md) | Візія, персони, 10 категорій, матриця MVP vs Етап 2, політика довіри/KYC (SLA 24–48 год), правила відгуків і медіа, Apple/Google compliance, WCAG 2.1 AA, `+380` |
| **02a-inv** | [Реєстр усіх 35 екранів](docs/02a-screen-inventory.md) | Єдиний інвентар мобільних екранів: ID → Назва → Маршрут → Роль → Призначення → Sprint (6 спільних + 2 чату + 14 Замовника + 13 Виконавця) |
| **02a** | [Детальна специфікація мобільних екранів](docs/02a-mobile-screens.md) | Навігація Expo Router (+ Expo Router Web), повна специфікація всіх 35 екранів (поля, стани, edge cases, deep links, PostHog, WCAG), оффлайн-режим |
| **02b** | [Користувацькі потоки та діаграми станів](docs/02b-user-flows-and-states.md) | Потоки тендеру, каталогу, `contact_reveals → direct_followup`, KYC; окремі `stateDiagram-v2` для `tender`, `direct`, `direct_followup`, `proposal`, `verification_request` |
| **02c** | [Веб-адмінка та безпека адмінів](docs/02c-admin-panel.md) | Екрани Next.js Admin, черга KYC/РНОКПП/ЄДРПОУ (`api`/`manual` fallback), `admin_roles`, bootstrap `super_admin`, `Custom Access Token Hook`, MFA |
| **03** | [Системна архітектура](docs/03-system-architecture.md) | C4-діаграми, стек Expo + Supabase, `SECURITY DEFINER` пошук, Google Maps SKU-таблиця і fallback, Broadcast-чат, Feature Flags, PostHog події, бюджет Free → Pro → Scale, ПРРО/ФОП Етапу 2 |
| **04** | [Схема бази даних та RLS](docs/04-database-schema.md) | Повна ERD-діаграма, SQL DDL усіх 32 таблиць, PostGIS/`pg_trgm` індекси, повна RLS для всіх 32 таблиць (`order_private_details`, `tax_id_private`, `is_moderator()`), Data Lifecycle |
| **05** | [Специфікація API, RPC та Realtime](docs/05-api-and-realtime-spec.md) | Типізовані SQL-сигнатури всіх 15 PostgreSQL RPC, 10 Edge Functions, JSON-приклади, коди помилок, Broadcast/Presence/`postgres_changes`, Rate Limits без Redis, матриця Push |
| **06** | [Дорожня карта та беклог](docs/06-roadmap-and-backlog.md) | Структура монорепозиторію, 12-тижневий план MVP по спринтах (Sprint 0–5), міграції БД, CI/CD (`staging`/`prod`), тестова стратегія (Vitest + pgTAP + Maestro), пілотний запуск у 5 містах, Етап 2 |
| **07** | [Юридичний пакет і комплаєнс](docs/07-legal-and-compliance.md) | Чернетки Публічної оферти, Політики конфіденційності, Згоди на обробку ПД, Правил користування (UGC), процедури експорту/видалення даних, чекліст App Store / Google Play та App Review Notes |
| **08** | [Спостережуваність, SLO та алерти](docs/08-observability-and-slo.md) | Цільові SLO (пошук, чат, push, доступність, SLA KYC), structured logging без PII, матриця алертів (пороги 70% Free-квот і 85% Google Maps), дашборд фаундера |
| **09** | [Операційний Runbook фаундера](docs/09-runbook.md) | Покрокові інструкції на інциденти: bootstrap `super_admin`, SQL-активація `admin_use_roles_table_override`, підміна SMS-шлюзу і `rate_limit_sms_sent`, екстрене видалення KYC-файлу, перехід Free → Pro, відкат релізу |
| **10** | [Дизайн-система та візуалізація](docs/10-design-system.md) | Довірчий український стиль (Light + Dark), матриця контрастності WCAG 2.1 AA, компоненти, статуси, NativeWind v4 config; токени: [design-tokens.json](design/design-tokens.json); **інтерактивний прототип усіх 44 екранів**: [design/prototype.html](design/prototype.html) |

---

## Поетапний план розвитку

```mermaid
flowchart LR
    P0["Етап 0: Специфікація, архітектура та 44-екранна візуалізація (Поточний стан)"] --> P1["Етап 1: MVP v1.0 (12 тижнів, пілот у 5 містах, Free-старт)"]
    P1 --> P2["Етап 1.5: Перехід на Supabase Pro + Монетизація (Гаманець, платні відгуки, PRO веб-кабінет)"]
    P2 --> P3["Етап 2: v2.0 Вся Україна (Безпечна угода escrow, ПРРО, календар слотів)"]
```

---

## Статус проєкту

- [x] Продуктове інтерв'ю та фіксація вимог
- [x] Архітектурне рев'ю (v1 → v4) та верифікація тарифів/обмежень платформ
- [x] Повний пакет документації (`docs/01` – `docs/09`, `02a-screen-inventory`)
- [x] Дизайн-система (`docs/10-design-system.md`, `design/design-tokens.json`) та інтерактивна візуалізація всіх 44 екранів (`design/prototype.html`)
- [ ] Sprint 0: ініціалізація монорепозиторію, Supabase-проєкту, міграцій і CI/CD