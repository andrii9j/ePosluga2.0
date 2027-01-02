# 06. Дорожня карта, беклог, CI/CD та стратегія запуску — ePosluga2.0

## Зміст
1. [Цільова структура монорепозиторію](#1-цільова-структура-монорепозиторію)
2. [12-тижневий план реалізації MVP (Sprint 0–5) та Етап 2](#2-12-тижневий-план-реалізації-mvp-sprint-05-та-етап-2)
3. [Стратегія міграцій бази даних та `pg_cron`](#3-стратегія-міграцій-бази-даних-та-pg_cron)
4. [CI/CD та ізоляція середовищ (`local` / `staging` / `prod`)](#4-cicd-та-ізоляція-середовищ-local--staging--prod)
5. [Тестова стратегія (Unit, DB/RLS, E2E)](#5-тестова-стратегія-unit-dbrls-e2e)
6. [Стратегія холодного старту по 5 пілотних містах та матриця ризиків](#6-стратегія-холодного-старту-по-5-пілотних-містах-та-матриця-ризиків)

---

## 1. Цільова структура монорепозиторію

Рекомендований стек монорепозиторію для команди **1–3 розробників**: `pnpm` workspaces + **Turborepo**.

```text
ePosluga2.0/
├── docs/                          # Поточна специфікація (12 файлів: 01, 02a-inv, 02a–02c, 03–09)
├── apps/
│   ├── mobile/                    # Expo + React Native + Expo Router (+ Expo Router Web)
│   │   ├── app/                   # Маршрути (auth), (client), (specialist), chats, settings
│   │   ├── components/            # UI-кіт (WCAG 2.1 AA)
│   │   ├── features/              # Доменні модулі (catalog, orders, chat, kyc, reviews)
│   │   └── e2e/                   # Maestro E2E сценарії (.yaml)
│   └── admin/                     # Легка веб-адмінка (Next.js App Router + shadcn/ui)
├── packages/
│   └── shared/                    # Спільні Zod-схеми (+380, ліміти), згенеровані типи Supabase, константи
├── supabase/
│   ├── config.toml                # Локальна конфігурація Supabase CLI
│   ├── migrations/                # Версіоновані SQL-міграції (DDL, RLS, RPC, індекси)
│   ├── seed/                      # Сіди: 10 категорій, відкритий довідник КАТОТТГ, feature_flags
│   ├── cron/                      # Ідемпотентний скрипт реєстрації pg_cron (поза pg_dump)
│   ├── functions/                 # Deno/TS Edge Functions (10 функцій з docs/05)
│   ├── scripts/                   # Management API скрипти (auth-config, rate_limit_sms_sent, hooks)
│   └── tests/                     # pgTAP тести RLS, ізоляції PII та Rate Limits
└── .github/workflows/             # CI/CD (lint, typecheck, Vitest, pgTAP, deploy, EAS)
```

---

## 2. 12-тижневий план реалізації MVP (Sprint 0–5) та Етап 2

Прив'язка мобільних екранів відповідає реєстру [02a-screen-inventory.md](02a-screen-inventory.md) (деталі кожного екрана — у [02a-mobile-screens.md](02a-mobile-screens.md)), адмінки — [02c-admin-panel.md](02c-admin-panel.md).

### Фаза MVP v1.0 (12 тижнів, 1–3 розробники)

| Спринт | Тижні | Ключові задачі та Deliverables | Екрани / Модулі |
| :--- | :-: | :--- | :--- |
| **Sprint 0: Фундамент** | 1–2 | Ініціалізація монорепо (`pnpm` + Turbo), створення Supabase `staging`/`prod`, застосування повної схеми БД з `04` (включно з `order_private_details`, `contact_reveals`, `admin_roles`, `data_export_jobs`, `feature_flags`), імпорт КАТОТТГ із відкритими координатами OSM, налаштування `Custom Access Token Hook` і **підняття `rate_limit_sms_sent` (30 → 200/год)** через Management API скрипт, bootstrap `super_admin`, CI/CD GitHub Actions | Infra, БД, UI-кіт (WCAG 2.1 AA) |
| **Sprint 1: Вхід і ролі** | 3–4 | `auth-send-sms-hook` (`+380` + TurboSMS/AlphaSMS), Google & Apple Sign-In, онбординг, перемикач ролей `client ↔ specialist`, базовий профіль виконавця, перші pgTAP тести RLS | `S-01`..`S-03`, `C-14`, `P-01` |
| **Sprint 2: Каталог, Карти та Заявки** | 5–6 | `search_specialists` (`SECURITY DEFINER`), `search_open_tenders`, `maps-autocomplete` (з 85% circuit-breaker на КАТОТТГ) + `maps-geocode` (30d cache), Google Maps SDK, профіль майстра з «Показати контакти» (`log_contact_reveal`), редагування послуг/зон/портфоліо (≤ 300 KB, макс. 10), створення `tender` і `direct` (макс. 3 фото), оффлайн-кеш TanStack Query + MMKV | `C-01`..`C-08`, `P-02`, `P-08`..`P-12` |
| **Sprint 3: Угоди, Чат, Фоллоу-ап і Відгуки** | 7–8 | `submit_proposal`, `accept_proposal`, `respond_direct_order`, `transition_order_status`, Broadcast-чат (`send_chat_message` + `realtime.messages` RLS + Presence 10s з fallback), `dispatch-push`, `pg_cron` (24h/48h `direct`, 24–48h `contact_reveals` follow-up, 7d `direct_followup`), `confirm_followup_order`, `respond_followup_order`, `submit_review` (верифіковані `1.0` + софт-відгуки `0.35` з перевіркою `phone_hash`) | `S-04`, `M-01`, `M-02`, `C-09`..`C-12`, `P-03`..`P-07` |
| **Sprint 4: Верифікація, Приватність і Адмінка** | 9–10 | KYC-форма (`P-13`), `verify-business-registry` (РНОКПП/ЄДРПОУ + `manual` fallback), `admin-decide-verification`, `purge-expired-kyc` (7d/30d), `export-my-data` (sync ≤ 500 записів + 5-хв signed URL), `delete-account` + `request_account_deletion` (read-only чати, 30d cooldown), скарги/блокування, Next.js веб-адмінка з TOTP MFA | `S-05`, `S-06`, `C-13`, `P-13`, `A-01`..`A-09` |
| **Sprint 5: QA, Безпека та Реліз** | 11–12 | Повний аудит RLS і pgTAP, Maestro E2E прогони на iOS/Android, підключення Sentry + PostHog (події з `03`), заповнення юридичних документів із `07` після рев'ю юристом, TestFlight & Google Play Internal Beta, перевірка Apple 3.1.1 (відсутність PRO-кнопок в iOS), публікація **v1.0** | Release v1.0 |

### Етап 2: Пост-MVP (v1.5 → v2.0)

| Версія | Ціль | Ключові фічі та умови запуску |
| :--- | :--- | :--- |
| **v1.2 (Апгрейд інфраструктури)** | Готовність до маркетингового сплеску | Перехід на **Supabase Pro (25 USD/міс)** за тригерами з `03`/`08`; активація **`export_jobs_enabled = true`** (асинхронний воркер `data_export_jobs` для акаунтів із **> 500 записами** в `orders + messages` + Push «Ваш експорт готовий») |
| **v1.5 (Монетизація)** | Перша виручка | Запуск веб-кабінету майстра (`cabinet.eposluga.ua`, поза iOS IAP), активація `monetization_wallet_enabled` (плата за тендерний відгук), `pro_promotions_enabled` (PRO/TOP у видачі), інтеграція ПРРО (Checkbox / Вчасно.Каса) на ФОП 3-ї групи |
| **v2.0 (Масштаб на всю Україну)** | Безпека угод і бронювання | Активація `safe_deal_escrow_enabled` («Безпечна угода» через спліт-платежі Monobank / LiqPay / WayForPay), повноцінний календар вільних часових слотів для категорій краси/репетиторів/СТО, винесення великих публічних медіа в Cloudflare R2 (за потреби >250 GB egress) |

---

## 3. Стратегія міграцій бази даних та `pg_cron`

1. **Workflow міграцій:** усі зміни схеми розробляються локально (`supabase start`), фіксуються через `supabase db diff -f <timestamp>_<descriptive_name>` і проходять code review у Pull Request. Ручні зміни DDL через SQL Editor на `prod` **заборонені** (крім аварійних процедур із [09-runbook.md](09-runbook.md)).
2. **Zero-Downtime (Expand-Contract):** оскільки старі версії мобільного додатку ще кілька тижнів працюють у користувачів після релізу:
   - Спочатку додаються нові колонки (`NULL` або з `DEFAULT`) та нові версії RPC (**Expand**).
   - Лише після оновлення ≥ 95% активних клієнтів (або примусового мінімального version-gate) видаляються застарілі поля (**Contract**).
   - Індекси на живих таблицях створюються з `CREATE INDEX CONCURRENTLY`.
3. **Ідемпотентність `pg_cron`:** розклади `pg_cron` зберігаються в `supabase/cron/register_jobs.sql` (викликається після деплою, не дублюється при `pg_dump`/restore). Кожна SQL-функція, що викликається кроном, використовує `IF NOT pg_try_advisory_xact_lock(<job_id>) THEN RETURN; END IF;` для захисту від накладання запусків.

---

## 4. CI/CD та ізоляція середовищ (`local` / `staging` / `prod`)

### 4.1. Матриця середовищ

| Середовище | Supabase проєкт | Конфігурація env | Призначення |
| :--- | :--- | :--- | :--- |
| **`local`** | Docker (`supabase start`) | `.env.local` (mock SMS у консоль) | Розробка, pgTAP, локальний Expo |
| **`staging`** | Окремий Supabase Free (`eposluga-staging`) | `.env.staging` + GitHub Environment `staging` | Інтеграційне тестування, TestFlight / Play Internal |
| **`prod`** | Supabase Free → Pro (`eposluga-prod`) | `.env.production` + GitHub Environment `production` (manual approval) | Продакшен користувачі |

### 4.2. Пайплайн GitHub Actions
- **На кожен Pull Request (`ci.yml`):**
  1. `pnpm lint` + `pnpm typecheck` (`apps/mobile`, `apps/admin`, `packages/shared`).
  2. `pnpm lint:tokens` — перевірка (ESLint/grep) відсутності захардкоджених `#HEX`-кольорів у компонентах `apps/mobile/components` та `apps/admin/components` (дозволені лише семантичні токени з `design/design-tokens.json`).
  3. `pnpm test` (Vitest unit-тести) + `pnpm test:a11y` (автоматизовані тести доступності RNTL + `jest-axe`).
  4. Запуск локального Supabase у CI → `supabase db reset` → `supabase test db` (pgTAP тести RLS та інваріантів).
- **На merge у `main` (`deploy-staging.yml`):**
  1. `supabase link --project-ref $SUPABASE_STAGING_PROJECT_REF` → `supabase db push` → `supabase functions deploy`.
  2. Автодеплой `apps/admin` на Vercel/CF Preview (`staging-admin.eposluga.ua`).
  3. EAS Update / Preview Build для внутрішніх тестувальників.
- **На git tag `v*` (`deploy-prod.yml`, ручне підтвердження фаундера):**
  1. `supabase link --project-ref $SUPABASE_PROD_PROJECT_REF` → `supabase db push` → `supabase functions deploy` → `register_jobs.sql`.
  2. Деплой `apps/admin` (`admin.eposluga.ua`).
  3. `eas build --platform all --profile production` + `eas submit`.

---

## 5. Тестова стратегія (Unit, DB/RLS, E2E)

| Рівень тестування | Інструмент | Що обов'язково покривається |
| :--- | :--- | :--- |
| **Unit-тести** | **Vitest** (`packages/shared`, `apps/mobile`, `apps/admin`) | Валідація `+380`, Zod-схеми форм, форматування цін/дат, байєсівський рейтинг, парсинг помилок API, логіка fallback КАТОТТГ |
| **Автоматизовані тести доступності (Sprint 0–1+)** | **`@testing-library/react-native`** (a11y matchers) + **`jest-axe` / `axe-core`** (Expo Router Web, `apps/admin`) | Обов'язкові `accessibilityLabel`/`accessibilityRole` на кожному з 44 екранів, відсутність порушень WCAG 2.1 AA у CI, перевірка `:focus-visible`, touch targets (`44pt`/`48dp`), `accessibilityLiveRegion` на таймері `S-02` |
| **DB / RLS / RPC інтеграційні тести** | **`supabase test db` (pgTAP)** на локальному Supabase | 1) Неможливість прочитати `order_private_details` чужим виконавцем; 2) Неможливість прочитати `verification_requests.tax_id_private` (РНОКПП) у каталозі; 3) Відсутність ескалації в `admin_roles`; 4) Спрацьовування лімітів фото (10/5/3) і Rate Limits (5/10/20/60/3); 5) Всі переходи `tender`, `direct`, `direct_followup`; 6) Заборона повторного софт-відгуку за `reviewer_phone_hash`; 7) Read-only чати після `request_account_deletion` |
| **Mobile E2E тести** | **Maestro** (YAML-сценарії для React Native/Expo) | 5 критичних шляхів на емуляторах iOS/Android: вхід OTP → перемикач ролей → створення тендера + подача/прийняття пропозиції → показ контактів + чат → видалення акаунту |
| **Модероване юзабіліті-тестування (до Sprint 3)** | **5–6 реальних сесій** (Замовники + Майстри) + перевірка VoiceOver / TalkBack | Наскрізні сценарії `S-01 → S-02 → S-03 → C-01 → C-06 → C-09 → M-02` і `S-01 → S-03 → P-01 → P-02 → P-04` із перевіркою 3 ключових гіпотез бенчмарку: (1) розуміння різниці між тендером (`C-06`) і прямим запитом (`C-07`), (2) перемикач ролей на старті (`S-03`), (3) 5-секундна помітність пошуку на `C-01`, а також ясність фільтрів (`C-03`) і формату ціни (`P-04`) |

---

## 6. Стратегія холодного старту по 5 пілотних містах та матриця ризиків

### 6.1. Supply-First запуск по 5 пілотних містах (замість розпилення на всю Україну)
Хоча довідник КАТОТТГ і технічна платформа підтримують **всю Україну з першого дня**, маркетинговий запуск фокусується хвилями на 5 пілотних містах (`ua_settlements.is_pilot_city = true`):
- **Хвиля 1 (Місяці 1–2): Київ + Львів** — найвища щільність платоспроможного попиту й майстрів.
  - Тижні 1–3: ручний онбординг перших **150–200 виконавців** у 4 найгарячіших категоріях (майстер на годину/сантехніка, клінінг, ремонт техніки, перевезення) із проходженням верифікації («Перевірений майстер»).
  - Тиждень 4+: запуск локальної реклами на замовників, контроль метрики **TTFP < 45 хв**.
- **Хвиля 2 (Місяці 3–4): Дніпро + Одеса + Вінниця** — повторення перевіреного плейбуку після досягнення `Tender Fill Rate ≥ 65%` у Хвилі 1 (на цьому етапі вже очікується перехід на **Supabase Pro**).
- **Хвиля 3 (Місяць 5+):** органічне масштабування на всі обласні центри та громади України.

### 6.2. Матриця ризиків та контрзаходів

| Ризик | Ймовірність / Вплив | Контрзахід, закладений в архітектуру |
| :--- | :---: | :--- |
| **Вичерпання 1 GB Storage / 5 GB Egress або 200 Realtime конектів на Supabase Free** | Висока / Високий | Компресія ≤ 300 KB, ліміти 10/5/3 фото, відписка Realtime у background, жорсткі 70% / 60% алерти в `08` та 15-хвилинний runbook переходу на Pro (25 USD/міс) у `09` |
| **Блокування реєстрацій через `rate_limit_sms_sent = 30/год`** | Висока / Критичний | Обов'язковий скрипт Sprint 0 (підняття до 200/год) + інваріант у `README.md` і `09-runbook.md` |
| **Перевитрата бюджету Google Maps або SMS-фрод** | Середня / Високий | Circuit-breaker 85% → КАТОТТГ fallback, Budget Alerts, `+380`-only OTP, per-phone/per-IP ліміти |
| **Відмова App Store через PRO-монетизацію або UGC** | Середня / Критичний | Повна відсутність PRO-кнопок/лінків в iOS-білді, скарги/блокування для всього UGC, in-app `delete-account`, Apple Sign-In |
| **Порожні рейтинги через відкриті контакти майстра** | Висока / Середній | `contact_reveals` → 24–48h push → `direct_followup` → верифікований (`1.0`) або 7-денний софт-відгук (`0.35`) |
| **Атаки фейковими софт-відгуками від конкурентів** | Середня / Середній | Підтверджений `+380`, вік акаунту ≥ 24 год, `reviewer_phone_hash` (1 назавжди), 30-денний cooldown після видалення, вага `0.35`, блокування при `rejected` |
