# 09. Операційний Runbook фаундера — ePosluga2.0

Цей документ містить покрокові, готові до виконання процедури на випадок критичних операційних задач та інцидентів. Усі змінні середовища беруться зі сховища секретів команди (ніколи не комітяться в Git).

## Зміст
1. [Bootstrap першого `super_admin` та налаштування `Custom Access Token Hook`](#1-bootstrap-першого-super_admin-та-налаштування-custom-access-token-hook)
2. [Аварійний відкат `Custom Access Token Hook` (`admin_use_roles_table_override`)](#2-аварійний-відкат-custom-access-token-hook-admin_use_roles_table_override)
3. [Підміна SMS-провайдера та підняття `rate_limit_sms_sent`](#3-підміна-sms-провайдера-та-підняття-rate_limit_sms_sent)
4. [Екстрене видалення компрометованого KYC-файлу](#4-екстрене-видалення-компрометованого-kyc-файлу)
5. [Опрацювання скарги на фейковий акаунт або атаку софт-відгуків](#5-опрацювання-скарги-на-фейковий-акаунт-або-атаку-софт-відгуків)
6. [Безшовний перехід із Supabase Free на Supabase Pro (25 USD/міс)](#6-безшовний-перехід-із-supabase-free-на-supabase-pro-25-usdміс)
7. [Відкат проблемного PR / міграції / Edge Function та ручний КАТОТТГ-fallback](#7-відкат-проблемного-pr--міграції--edge-function-та-ручний-катоттг-fallback)

---

## 1. Bootstrap першого `super_admin` та налаштування `Custom Access Token Hook`

Виконується один раз у Sprint 0 для `staging` і `prod` у суворому порядку:

1. **Створити користувача-фаундера** у Supabase Dashboard (`Authentication → Users → Add user`, email + надійний пароль, `Auto Confirm User = true`) і скопіювати його `UUID` (`<FOUNDER_UUID>`).
2. **Додати роль у `public.admin_roles`** через SQL Editor або `supabase db query` (`service_role`):
   ```sql
   INSERT INTO public.admin_roles (user_id, role)
   VALUES ('<FOUNDER_UUID>', 'super_admin')
   ON CONFLICT (user_id) DO UPDATE SET role = 'super_admin', revoked_at = NULL;
   ```
3. **Переконатися, що міграція з `public.custom_access_token_hook`** застосована та має `GRANT EXECUTE ... TO supabase_auth_admin`.
4. **Активувати `Custom Access Token Hook` через Management API** (у тому ж скрипті піднімаємо `rate_limit_sms_sent` з дефолтних 30 до 200/год):
   ```bash
   export SUPABASE_ACCESS_TOKEN="<personal_access_token>"
   export PROJECT_REF="<project_ref>"

   curl -X PATCH "https://api.supabase.com/v1/projects/${PROJECT_REF}/config/auth" \
     -H "Authorization: Bearer ${SUPABASE_ACCESS_TOKEN}" \
     -H "Content-Type: application/json" \
     -d '{
       "hook_custom_access_token_enabled": true,
       "hook_custom_access_token_uri": "pg-functions://postgres/public/custom_access_token_hook",
       "rate_limit_sms_sent": 200
     }'
   ```
5. **Перевірити токен і увімкнути TOTP MFA:** залогінитись на `https://admin.eposluga.ua`, перевірити наявність `app_metadata.admin_role = "super_admin"` у JWT та завершити прив'язку Authenticator App (`aal2`).

---

## 2. Аварійний відкат `Custom Access Token Hook` (`admin_use_roles_table_override`)

**Симптом:** після оновлення БД або збою Hook адміністратор отримує 403 в адмінці, оскільки JWT не містить `app_metadata.admin_role` → увійти в UI адмінки й змінити флаг через інтерфейс **неможливо**.

**Дії (виконуються через SQL / CLI, не через UI):**
1. Підключитися до БД через `supabase db query`, `psql` або Supabase Dashboard → SQL Editor та увімкнути аварійний override:
   ```sql
   UPDATE public.feature_flags
   SET enabled = true, updated_at = now()
   WHERE key = 'admin_use_roles_table_override';
   ```
2. За потреби тимчасово вимкнути зламаний Hook через Management API, щоб користувачі не отримували помилок логіну:
   ```bash
   curl -X PATCH "https://api.supabase.com/v1/projects/${PROJECT_REF}/config/auth" \
     -H "Authorization: Bearer ${SUPABASE_ACCESS_TOKEN}" \
     -H "Content-Type: application/json" \
     -d '{"hook_custom_access_token_enabled": false}'
   ```
3. Функції `is_moderator()` та `is_super_admin()` негайно перейдуть на резервну гілку читання `public.admin_roles` — доступ до `admin.eposluga.ua` відновлено.
4. **Після виправлення й перевірки Hook** обов'язково повернути принцип найменших привілеїв:
   ```sql
   UPDATE public.feature_flags
   SET enabled = false, updated_at = now()
   WHERE key = 'admin_use_roles_table_override';
   ```
5. Записати інцидент у `admin_audit_logs`.

---

## 3. Підміна SMS-провайдера та підняття `rate_limit_sms_sent`

### 3.1. Аварійна підміна провайдера (наприклад, TurboSMS → AlphaSMS / eSputnik)
Edge Function `auth-send-sms-hook` підтримує адаптери за змінною середовища `SMS_PROVIDER` (`turbosms` | `alphasms` | `esputnik`). Секрети резервного провайдера завчасно додаються в Supabase Secrets.

```bash
supabase secrets set SMS_PROVIDER=alphasms --project-ref "$PROJECT_REF"
# Edge Functions підхоплюють нові секрети автоматично (за потреби перевірити тестовим OTP на свій +380)
```

### 3.2. Підняття `rate_limit_sms_sent` при рекламному сплеску (429 `over_sms_send_rate_limit`)
1. Перевірити у логах `auth-send-sms-hook`, що це реальні українські користувачі (різні IP та префікси `+380`), а не SMS-бомбінг.
2. Підняти годинний project-wide ліміт (працює на Free і Pro):
   ```bash
   curl -X PATCH "https://api.supabase.com/v1/projects/${PROJECT_REF}/config/auth" \
     -H "Authorization: Bearer ${SUPABASE_ACCESS_TOKEN}" \
     -H "Content-Type: application/json" \
     -d '{"rate_limit_sms_sent": 500}'
   ```
3. Якщо виявлено атаку з конкретних IP — заблокувати IP у конфігурації `auth-send-sms-hook` або тимчасово увімкнути CAPTCHA (Cloudflare Turnstile) у `Supabase Auth → Bot Protection`.

---

## 4. Екстрене видалення компрометованого KYC-файлу

**Симптом:** користувач помилково завантажив чужий документ, або отримано запит на негайне видалення до спливу 7/30 днів.

1. Знайти заявку та шляхи файлів:
   ```sql
   SELECT id, user_id, id_front_path, id_back_path, selfie_path, status
   FROM public.verification_requests
   WHERE id = '<REQUEST_UUID>';
   ```
2. Видалити файли з приватного бакету `kyc-documents` через Supabase Dashboard (`Storage → kyc-documents`) або CLI/API (`service_role`).
3. Обнулити посилання в БД і зафіксувати аудит:
   ```sql
   UPDATE public.verification_requests
   SET id_front_path = NULL,
       id_back_path = NULL,
       selfie_path = NULL,
       files_purged_at = now()
   WHERE id = '<REQUEST_UUID>';

   INSERT INTO public.admin_audit_logs (actor_id, action, target_type, target_id, details)
   VALUES ('<FOUNDER_UUID>', 'emergency_kyc_purge', 'verification_request', '<REQUEST_UUID>',
           '{"reason": "Manual emergency purge per incident/user request"}'::JSONB);
   ```

---

## 5. Опрацювання скарги на фейковий акаунт або атаку софт-відгуків

1. **Перевірка у `A-05` / SQL:** переглянути `profiles.created_at`, `phone_hash`, `contact_reveals`, кількість відгуків за 24 год і збіги `document_hash`.
2. **Приховати фейкові відгуки та перерахувати рейтинг виконавця:**
   ```sql
   UPDATE public.reviews
   SET is_hidden = true
   WHERE id IN ('<REVIEW_UUID_1>', '<REVIEW_UUID_2>');
   -- Тригер або RPC перерахунку оновлює specialist_profiles.rating_avg та reviews_count
   ```
3. **Заблокувати порушника та ревокувати активні сесії:**
   ```sql
   UPDATE public.profiles
   SET is_banned = true, ban_reason = 'Порушення Правил: накрутка/фейкові відгуки'
   WHERE id = '<ABUSER_UUID>';

   UPDATE public.specialist_profiles SET is_active = false WHERE user_id = '<ABUSER_UUID>';
   UPDATE public.push_tokens SET is_active = false WHERE user_id = '<ABUSER_UUID>';
   ```
   Після цього виконати примусовий `Sign out user` у Supabase Auth (`Authentication → Users`) та записати рішення в `reports` і `admin_audit_logs`.

---

## 6. Безшовний перехід із Supabase Free на Supabase Pro (25 USD/міс)

**Тригери запуску процедури:** досягнення **70% Storage (700 MB)**, **70% Egress (3.5 GB)**, **70% DB (350 MB)**, **>120 одночасних Realtime конектів / >1.2M повідомлень/міс**, або старт першої платної реклами.

1. **Перед апгрейдом:** зробити контрольний логічний дамп схеми та даних локально:
   ```bash
   supabase db dump --project-ref "$PROJECT_REF" -f backup_pre_pro_$(date +%F).sql
   ```
2. **У Supabase Dashboard:** `Organization → Billing → Change Plan → Pro (25 USD/mo)`. Апгрейд виконується без зміни URL, API-ключів або DNS; можливий короткий рестарт БД (~30–60 с) при переході на Micro Compute — планувати в нічне вікно **03:00–04:00 за Києвом**.
3. **Пост-перевірка (5 хвилин):**
   - Переконатися, що **Spend Cap = ON** (запобігає неконтрольованим overage-витратам) і налаштовані email-алерти білінгу.
   - Перевірити `Database → Backups` — підтвердити активацію щоденних бекапів (7 днів).
   - Прогнати smoke-тест: вхід, `search_specialists`, відправка повідомлення в чаті, перевірка активності джобів у `cron.job`.

---

## 7. Відкат проблемного PR / міграції / Edge Function та ручний КАТОТТГ-fallback

### 7.1. Відкат Edge Function або `apps/admin`
- **`apps/admin` (Vercel / Cloudflare Pages):** миттєвий 1-клік **Instant Rollback** на попередній успішний деплой у панелі хостингу.
- **Edge Function:** `git checkout <last_good_commit> -- supabase/functions/<fn_name>` → `supabase functions deploy <fn_name> --project-ref "$PROJECT_REF"`.

### 7.2. Відкат міграції БД
- Через стратегію **Expand-Contract** більшість міграцій є зворотно-сумісними, тому замість деструктивного `DROP` застосовується **forward-fix міграція** (виправлення RPC/RLS новою міграцією + `supabase db push`).
- При критичному пошкодженні даних на Pro — відновлення з щоденного бекапу або Point-in-Time Recovery (якщо увімкнено PITR).

### 7.3. Ручне перемикання Google Maps у локальний КАТОТТГ-fallback
Якщо Google Maps API повернув помилку білінгу або спостерігається аномальний спайк викликів `maps-autocomplete`:
```sql
UPDATE public.feature_flags
SET enabled = false, updated_at = now()
WHERE key = 'maps_autocomplete_enabled';
```
Мобільний додаток миттєво (без оновлення білду) переходить на вибір міста/району з локального `ua_settlements` + ручне введення вулиці (0 USD витрат на Google Places).
