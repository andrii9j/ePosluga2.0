# 08. Спостережуваність, SLO та алерти — ePosluga2.0

## Зміст
1. [Цільові SLO (Service Level Objectives) для MVP](#1-цільові-slo-service-level-objectives-для-mvp)
2. [Стек спостережуваності та стандарт логування (без PII)](#2-стек-спостережуваності-та-стандарт-логування-без-pii)
3. [Матриця алертів (Severity P1–P3 та пороги Free-квот)](#3-матриця-алертів-severity-p1p3-та-пороги-free-квот)
4. [Концепт операційного дашборду фаундера](#4-концепт-операційного-дашборду-фаундера)

---

## 1. Цільові SLO (Service Level Objectives) для MVP

| Сервіс / Потік | SLI (Індикатор) | Цільовий SLO (MVP) | Джерело вимірювання |
| :--- | :--- | :---: | :--- |
| **Пошук каталогу (`search_specialists`)** | Серверний час виконання PostGIS RPC | **p95 < 500 мс**, p99 < 1 200 мс | Supabase Postgres Logs + Sentry Performance |
| **Стрічка тендерів (`search_open_tenders`)** | Серверний час виконання RPC | **p95 < 400 мс** | Supabase Postgres Logs |
| **Доставка чату (Realtime Broadcast)** | Час від `send_chat_message` до отримання другим клієнтом | **p95 < 2 с** | PostHog (`chat_message_sent.delivery_ms`) |
| **Доставка Push-сповіщень (`dispatch-push`)** | Час від події в БД до прийняття Expo Push API | **p95 < 30 с** | Edge Function structured logs |
| **Доставка SMS OTP (`auth-send-sms-hook`)** | Успішний HTTP 200 від українського SMS-шлюзу | **≥ 99.0%**, p95 < 5 с | Edge Function logs + баланс шлюзу |
| **Доступність API / БД** | Частка запитів без `5xx` (за 30 днів) | **≥ 99.5%** (після переходу на Pro — ≥ 99.9%) | Uptime check (Sentry Uptime Monitor Free — 1 монітор включено) |
| **Стабільність мобільного додатку** | Crash-free sessions (iOS + Android) | **≥ 99.5%** | Sentry React Native |
| **Модерація KYC (операційний SLA)** | Час від подачі `P-13` до рішення в `A-04` | **≤ 48 год у робочі дні** (ціль — 24 год) | `verification_requests.decided_at - created_at` |

---

## 2. Стек спостережуваності та стандарт логування (без PII)

### 2.1. Інструменти (0 USD/міс на старті)
1. **Sentry (Developer Free):** `5 000 errors/міс`, `5M spans`, `50 replays`, `5 GB logs`, `1 uptime monitor`, `1 cron monitor`, 1 користувач (при розширенні команди до 2+ розробників — перехід на Team 26 USD/міс). Покриває `apps/mobile`, `apps/admin` і критичні Edge Functions.
2. **PostHog (Free Tier):** `1 000 000 events/міс`, `1M feature flag requests/міс`. Продуктові воронки, anomaly detection (різке падіння реєстрацій або замовлень), UI A/B-експерименти.
3. **Supabase Dashboard & Postgres Logs:** моніторинг квот DB, Storage, Egress, Realtime Peak Connections, Edge Functions errors, повільних SQL-запитів (`pg_stat_statements`).

### 2.2. Стандарт Structured JSON Logging (Edge Functions)
Кожна Edge Function логує події у форматі одного JSON-рядка на подію:

```json
{
  "ts": "2027-01-12T10:15:02.310Z",
  "level": "info",
  "fn": "auth-send-sms-hook",
  "request_id": "req_9f2a1b",
  "action": "sms_sent",
  "provider": "turbosms",
  "latency_ms": 412,
  "status": "ok"
}
```

> **Сувора заборона PII у логах (Sentry, PostHog, Supabase Logs):**
> Заборонено логувати в чистому вигляді: номери телефонів `+380`, SMS OTP-коди, `tax_id_private` (РНОКПП), `exact_address`, signed URLs із токенами доступу, текст приватних повідомлень чату та JWT-токени. Для кореляції використовуються лише `user_id` (UUID), `order_id`, `request_id` або перші 8 символів `phone_hash`.

---

## 3. Матриця алертів (Severity P1–P3 та пороги Free-квот)

Усі критичні алерти доставляються фаундеру в приватний **Telegram-бот сповіщень** (через вебхук Sentry / Edge Function) та на e-mail.

| Код | Тригер / Умова | Severity | Канал | Негайна дія (посилання на Runbook) |
| :-: | :--- | :-: | :--- | :--- |
| `AL-01` | Health-check Supabase або `apps/admin` недоступний > 2 хв (включно з ризиком автопаузи Free) | **P1** | Telegram + Email | Перевірити статус Supabase; якщо Free — переходити на Pro (`09-runbook.md` §6) |
| `AL-02` | `auth-send-sms-hook` error rate > 10% за 10 хв або 0 баланс SMS-шлюзу | **P1** | Telegram + Email | Поповнити баланс або перемкнути `SMS_PROVIDER` (`09-runbook.md` §3) |
| `AL-03` | `rate_limit_sms_sent` досягнуто ≥ 80% годинного ліміту або `429 over_sms_send_rate_limit` | **P1** | Telegram | Перевірити фрод vs рекламу; підняти ліміт через Management API (`09-runbook.md` §3) |
| `AL-04` | Збій `Custom Access Token Hook` (адмін не отримує `admin_role` у JWT) | **P1** | Telegram | Виконати SQL-активацію `admin_use_roles_table_override` (`09-runbook.md` §2) |
| `AL-05` | **Supabase Free Storage ≥ 700 MB (70% від 1 GB)** або **Egress ≥ 3.5 GB (70% від 5 GB)** | **P2** | Telegram + Email | Запустити перехід на **Supabase Pro (25 USD/міс)** (`09-runbook.md` §6) |
| `AL-06` | **Supabase Free Realtime > 120 concurrent peak (60% від 200)** або **> 1.2M msgs/міс (60% від 2M)** | **P2** | Telegram + Email | Запустити перехід на **Supabase Pro (25 USD/міс)** (`09-runbook.md` §6) |
| `AL-07` | **Supabase Free DB ≥ 350 MB (70% від 500 MB)** | **P2** | Telegram + Email | Перевірити очищення `geocoding_cache`/логів + перехід на Pro |
| `AL-08` | **Google Maps Autocomplete ≥ 8 500 запитів/міс (85% від 10K free cap)** | **P2** | Telegram | Автоматичний circuit-breaker ставить `maps_autocomplete_enabled = false` → КАТОТТГ fallback (`09-runbook.md` §7) |
| `AL-09` | Зростання Sentry crashes (> 1% сесій) або `5xx` Edge Functions > 2% за 15 хв | **P2** | Telegram + Email | Проаналізувати stacktrace; за потреби відкотити реліз (`09-runbook.md` §7) |
| `AL-10` | `purge-expired-kyc` не виконувався > 26 год (Sentry Cron Monitor) | **P2** | Email + Telegram | Запустити функцію вручну й перевірити `pg_cron` (комплаєнс 7/30 днів KYC!) |
| `AL-11` | Заявки KYC очікують розгляду > 40 год (наближення до SLA 48 год) | **P3** | Telegram | Опрацювати чергу `A-03` в адмінці |
| `AL-12` | Аномальний сплеск софт-відгуків (> 5 негативних на одного майстра за добу) | **P3** | Telegram | Перевірити атаку конкурентів (`09-runbook.md` §5) |

---

## 4. Концепт операційного дашборду фаундера

При інциденті фаундер спершу перевіряє 6 ключових індикаторів (об'єднаних у головному екрані `A-02` адмінки + закладки Supabase/Sentry/PostHog):

1. **Здоров'я квот Supabase Free/Pro:** 4 прогрес-бари (`DB MB`, `Storage MB`, `Egress GB`, `Realtime Peak Connections & Msgs`) із жовтою зоною на 60–70%.
2. **Пульс реєстрацій і SMS:** реєстрації за останню годину (`+380` vs Google/Apple), % доставки SMS, поточний `rate_limit_sms_sent` і залишок балансу SMS-шлюзу.
3. **Квота Google Maps (поточний місяць):** `Autocomplete`, `Place Details Essentials`, `Geocoding` відносно безкоштовної квоти 10 000 + статус `maps_autocomplete_enabled`.
4. **Воронка дня (PostHog):** `order_created` (`tender`/`direct`) → `proposal_submitted` → `contact_revealed` → `order_completed` → `review_left`.
5. **Черга довіри та безпеки:** активні заявки KYC (та найстаріша в годинах до SLA 48 год), відкриті скарги `reports`, останній успішний запуск `purge-expired-kyc`.
6. **Помилки та латентність (Sentry):** Crash-free rate iOS/Android, топ-3 нові помилки, p95 `search_specialists`.
