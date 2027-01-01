# 02c. Веб-адмінка модерації та модель безпеки адміністраторів — ePosluga2.0

## Зміст
1. [Призначення та стек веб-адмінки (`apps/admin`)](#1-призначення-та-стек-веб-адмінки-appsadmin)
2. [Модель ролей, bootstrap `super_admin` та аварійний відкат](#2-модель-ролей-bootstrap-super_admin-та-аварійний-відкат)
3. [Каталог екранів веб-адмінки](#3-каталог-екранів-веб-адмінки)
4. [Регламент модерації KYC, скарг і відгуків](#4-регламент-модерації-kyc-скарг-і-відгуків)

---

## 1. Призначення та стек веб-адмінки (`apps/admin`)

Веб-адмінка — це легкий, ізольований від публічного мобільного додатку застосунок на **Next.js App Router + TypeScript + Tailwind CSS + shadcn/ui**, розгорнутий на окремому піддомені (`admin.eposluga.ua`, Vercel Hobby або Cloudflare Pages — 0 USD/міс на старті).

**Ключові принципи:**
- Жодного прямого доступу до бази даних в обхід аутентифікації: адмінка використовує **Supabase SSR Client** + JWT із роллю адміністратора; критичні операції (рішення по KYC, видалення контенту, блокування користувачів) виконуються через **Supabase Edge Functions** із обов'язковим записом у `admin_audit_logs`.
- Обов'язковий **TOTP MFA (Authenticator App)** для всіх акаунтів у `admin_roles` — без проходження MFA (`aal2`) Next.js middleware не пускає далі сторінки `/mfa-verify`.
- На етапі MVP адмінка оптимізована під **одного модератора (фаундера)** із простою FIFO-чергою та SLA розгляду KYC **24–48 год у робочі дні**.

---

## 2. Модель ролей, bootstrap `super_admin` та аварійний відкат

### 2.1. Чому не можна зберігати адмін-роль у `profiles`
Таблиця `profiles` редагується самими користувачами, тому зберігання прапорця `is_admin` у ній створює ризик ескалації привілеїв. Натомість:
1. Ролі адміністраторів зберігаються в ізольованій таблиці **`public.admin_roles`** (`user_id`, `role: 'moderator' | 'super_admin'`, `granted_by`, `created_at`, `revoked_at`), де RLS повністю блокує будь-які `INSERT`/`UPDATE`/`DELETE` від клієнтських ролей (`anon`, `authenticated`).
2. **`Custom Access Token Hook`** (Postgres-функція `public.custom_access_token_hook`) перед кожною видачею JWT додає `app_metadata.admin_role` (`'moderator'` або `'super_admin'`), якщо користувач має активний рядок у `admin_roles` (`revoked_at IS NULL`).

### 2.2. Точний порядок ініціалізації першого `super_admin` (Sprint 0)
Налаштування `Custom Access Token Hook` у Supabase виконується **через Management API** (або CLI-скрипт у Sprint 0) і має суворий порядок:

```mermaid
sequenceDiagram
    participant Dev as Фаундер (CLI / SQL)
    participant Auth as Supabase Auth / Management API
    participant DB as PostgreSQL

    Dev->>Auth: 1. Створити акаунт фаундера (email + надійний пароль)
    Dev->>DB: 2. SQL seed (service_role): INSERT INTO public.admin_roles(user_id, role) VALUES (..., 'super_admin')
    Dev->>DB: 3. Міграція: створити public.custom_access_token_hook() + GRANT supabase_auth_admin
    Dev->>Auth: 4. PATCH /v1/projects/$PROJECT_REF/config/auth (увімкнути Custom Access Token Hook)
    Dev->>Auth: 5. Повторний логін у admin.eposluga.ua -> JWT отримує app_metadata.admin_role='super_admin'
    Dev->>Auth: 6. Прив'язати TOTP MFA (aal2) -> повний доступ до адмінки
```

> **Увага щодо додавання нових модераторів:** нових модераторів може додавати лише активний `super_admin` через захищену Edge Function (перевірка `is_super_admin()` + `aal2` + запис в `admin_audit_logs`).

### 2.3. Аварійний відкат `admin_use_roles_table_override`
Якщо `Custom Access Token Hook` на продакшені вийде з ладу або не видасть `admin_role` у JWT, адміністратор втратить доступ до UI адмінки й **не зможе перемкнути жоден флаг через інтерфейс**.

Тому передбачено аварійний механізм через **SQL / CLI**:
1. Фаундер виконує через `supabase db query` / `psql` / Supabase SQL Editor:
   ```sql
   UPDATE public.feature_flags
   SET enabled = true, updated_at = now()
   WHERE key = 'admin_use_roles_table_override';
   ```
2. Функція `public.is_moderator()` (і аналогічно `is_super_admin()`), описана в [04-database-schema.md](04-database-schema.md), перевіряє:
   - Основна гілка: `app_metadata.admin_role IN ('moderator', 'super_admin')` з JWT (нуль запитів до БД у штатному режимі).
   - Аварійна гілка (активна **виключно**, коли `feature_flags.admin_use_roles_table_override = true`): пряма перевірка `EXISTS (SELECT 1 FROM public.admin_roles WHERE user_id = auth.uid() AND revoked_at IS NULL)`.
3. Після відновлення Hook флаг повертається в `false` (покрокова інструкція — у [09-runbook.md](09-runbook.md)).

---

## 3. Каталог екранів веб-адмінки

| ID | Екран | Маршрут Next.js | Доступ | Ключовий функціонал |
| :-: | :--- | :--- | :--- | :--- |
| `A-01` | Вхід та перевірка TOTP MFA | `/login`, `/mfa-verify` | `moderator`, `super_admin` | Email/Password + обов'язковий 6-значний TOTP код (`aal2`) |
| `A-02` | Дашборд операцій | `/` | `moderator`, `super_admin` | Кількість заявок KYC у черзі (+ лічильник прострочених > 48 год), відкриті скарги, активні замовлення за добу, статус квот і `feature_flags` |
| `A-03` | Черга верифікації KYC / ЄДР | `/verifications` | `moderator`, `super_admin` | FIFO-список `pending` / `in_review`, фільтр за типом (`individual`, `fop`, `company`) і `verification_method` (`api` / `manual`) |
| `A-04` | Картка розгляду KYC | `/verifications/[id]` | `moderator`, `super_admin` | Перегляд `id_front`, `id_back`, `selfie` через **5-хв signed URL**; перегляд `tax_id_private` (РНОКПП для ФОП / ЄДРПОУ для компанії); результат OpenDataBot або кнопка ручної перевірки в ЄДР (`manual`); індикатор збігів `document_hash` із заблокованими акаунтами; кнопки «Схвалити» (видалення фото через 7д) та «Відхилити» (обов'язковий `decision_reason`, видалення фото через 30д) |
| `A-05` | Модерація скарг і спорів | `/reports` | `moderator`, `super_admin` | Черга `reports` (скарги на профілі, чати, спам-тендери, фейкові/софт-відгуки та оскарження `rejected` `direct_followup`); перегляд доказів; приховування відгуку (`is_hidden`), закриття спору по замовленню, блокування користувача |
| `A-06` | Користувачі та виконавці | `/users`, `/users/[id]` | `moderator`, `super_admin` | Пошук за ім'ям / ID / ЄДРПОУ / `phone_hash`; перегляд історії замовлень, відгуків, `contact_reveals`; тимчасове або постійне блокування; ручне призначення промо-статусу `PRO` (з датою `pro_until`) |
| `A-07` | Редактор категорій і КАТОТТГ | `/categories` | `super_admin` | CRUD категорій і підкатегорій (`name_uk`, `slug`, `allowed_service_modes`, `sort_order`, `is_active`), перегляд пілотних міст (`ua_settlements.is_pilot_city`) |
| `A-08` | Feature Flags і системні перемикачі | `/feature-flags` | `super_admin` | Керування таблицею `public.feature_flags` (зокрема `maps_autocomplete_enabled`, `soft_reviews_enabled`, флаги Етапу 2) з миттєвим записом в аудит-лог |
| `A-09` | Журнал аудиту (`admin_audit_logs`) | `/audit-logs` | `super_admin` | Незмінний (append-only) журнал усіх дій модераторів: хто, коли, над ким, яка дія, причина, IP |

---

## 4. Регламент модерації KYC, скарг і відгуків

### 4.1. Чекліст перевірки KYC (`A-04`)
1. Перевірити відсутність збігу `document_hash` із раніше заблокованими акаунтами.
2. Звірити чіткість фото документа, збіг ПІБ із профілем та відповідність обличчя на селфі документу.
3. Для `fop` / `company`:
   - Якщо `verify-business-registry` повернув статус з OpenDataBot (`verification_method = 'api'`) — перевірити, що статус у ЄДР «зареєстровано» (не «припинено») і ПІБ співпадає з документом (для `company` — перевірити, що особа є керівником/підписантом).
   - Якщо OpenDataBot був недоступний — відкрити відкритий портал ЄДР вручну, перевірити запис і зафіксувати `verification_method = 'manual'`.
4. При відхиленні обрати стандартизовану причину українською (наприклад: *«Розмите фото документа»*, *«Обличчя на селфі не співпадає з документом»*, *«ФОП має статус припинено в ЄДР»*) — текст автоматично прийде користувачу у Push та на екрані `P-13`.

### 4.2. Розгляд оскаржень `direct_followup` та софт-відгуків
- Якщо майстер відхилив `direct_followup` (`rejected`), а клієнт подав скаргу (`reports`) зі скриншотом переписки/чеком оплати — модератор перевіряє докази та за підтвердження може примусово перевести `direct_followup` у `confirmed` або застосувати санкцію до майстра за зловживання.
- Якщо майстер поскаржився на софт-відгук (`is_verified_order = false`) як на атаку конкурента — модератор перевіряє `contact_reveals`, вік акаунту, історію `reports` та може приховати відгук (`reviews.is_hidden = true`) із миттєвим перерахунком рейтингу.
