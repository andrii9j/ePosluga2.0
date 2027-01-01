# 02b. Користувацькі потоки та діаграми станів — ePosluga2.0

## Зміст
1. [Потік 1: Реєстрація, онбординг та перемикання ролей](#1-потік-1-реєстрація-онбординг-та-перемикання-ролей)
2. [Потік 2: Тендерне замовлення (`tender`)](#2-потік-2-тендерне-замовлення-tender)
3. [Потік 3: Каталог, пряме замовлення (`direct`) та петля `contact_reveals → direct_followup`](#3-потік-3-каталог-пряме-замовлення-direct-та-петля-contact_reveals--direct_followup)
4. [Потік 4: Верифікація KYC та бізнесу (ФОП / Компанія)](#4-потік-4-верифікація-kyc-та-бізнесу-фоп--компанія)
5. [Окремі діаграми станів (State Machines)](#5-окремі-діаграми-станів-state-machines)

---

## 1. Потік 1: Реєстрація, онбординг та перемикання ролей

```mermaid
flowchart TD
    Start["Запуск додатку"] --> Guest["Гість: перегляд каталогу і профілів"]
    Guest --> Action{"Потрібна дія (Контакти / Заявка / Виконавець)"}
    Action --> AuthChoice{"Спосіб входу"}
    AuthChoice --> Phone["Вхід за номером +380"]
    AuthChoice --> OAuth["Google / Apple Sign-In"]

    Phone --> ValidUA{"Валідний номер +380 і не в 30-денному cooldown?"}
    ValidUA -- "Ні" --> ErrPhone["Помилка: тільки +380 або зачекайте після видалення"]
    ValidUA -- "Так" --> Hook["auth-send-sms-hook -> Український SMS-шлюз"]
    Hook --> VerifyOTP["Введення 6-значного OTP"]
    VerifyOTP --> OnboardCheck{"Профіль заповнено?"}

    OAuth --> OnboardCheck
    OnboardCheck -- "Ні" --> Onboard["Онбординг: ім'я, місто КАТОТТГ, Оферта, вибір ролі"]
    OnboardCheck -- "Так" --> Mode{"Активний режим profiles.active_mode"}

    Onboard --> RolePick{"Обрана стартова роль"}
    RolePick -- "Замовник" --> ClientHome["Таби Замовника (C-01)"]
    RolePick -- "Виконавець" --> SpecOnboard["Онбординг виконавця (P-01): тип, категорії, контакти +380"]
    SpecOnboard --> SpecFeed["Таби Виконавця (P-02)"]

    Mode -- "client" --> ClientHome
    Mode -- "specialist" --> SpecFeed
    ClientHome <--> Switch["Перемикач ролей у профілі"]
    Switch <--> SpecFeed
```

---

## 2. Потік 2: Тендерне замовлення (`tender`)

Ключова гарантія безпеки: на етапі `open` контакти й точна адреса клієнта фізично ізольовані в таблиці `order_private_details` і стають доступні обраному виконавцю лише після атомарного виклику `accept_proposal`.

```mermaid
sequenceDiagram
    actor Client as Замовник
    participant App as Expo App
    participant RPC as Supabase RPC / DB
    participant Push as Edge: dispatch-push
    actor Spec as Виконавець

    Client->>App: Створює заявку (C-06, до 3 фото <= 300 KB)
    App->>RPC: create_tender_order() -> orders(open) + order_private_details
    RPC-->>Push: Тригер: новий тендер у категорії/місті
    Push-->>Spec: Push: Нова заявка поруч

    Spec->>App: Відкриває стрічку (P-02) -> search_open_tenders()
    Note over Spec,RPC: Бачить місто, район, опис і фото. Телефон і адреса приховані!
    Spec->>App: Подає пропозицію (P-04): ціна, термін, коментар
    App->>RPC: submit_proposal() (rate limit: 5/добу)
    RPC-->>Push: Тригер: нова пропозиція
    Push-->>Client: Push: Отримано відгук від майстра

    Client->>App: Порівнює пропозиції (C-09) і обирає майстра
    App->>RPC: accept_proposal() (атомарно: status=assigned, інші rejected, створення conversation)
    RPC-->>Push: Push майстру: Вас обрано виконавцем!
    Spec->>App: Відкриває замовлення (P-07) -> читає order_private_details (телефон і адреса)

    Client->>App: Спілкування у Broadcast-чаті (chat:{conversation_id})
    Spec->>App: Статус in_progress -> completed
    App->>RPC: transition_order_status()
    Push-->>Client: Push: Майстер завершив роботу. Підтвердьте та залиште відгук
    Client->>App: Залишає верифікований відгук (C-12, вага 1.0)
    App->>RPC: submit_review() -> перерахунок байєсівського рейтингу
```

---

## 3. Потік 3: Каталог, пряме замовлення (`direct`) та петля `contact_reveals → direct_followup`

### 3.1. Пряме замовлення (`direct`) без жорстких слотів
1. Клієнт знаходить майстра через `search_specialists` (`C-03` або карта `C-04`), відкриває `C-05` і натискає «Замовити послугу» (`C-07`).
2. `create_direct_order` створює запис `orders(order_type='direct', status='requested', expires_at=now()+48h)` + `order_private_details` і шле Push майстру.
3. **Захист від «тиші» майстра:**
   - Якщо через **24 год** статус усе ще `requested` → `pg_cron` шле 1 нагадування майстру (`reminder_sent_at`) і відображає клієнту бейдж *«Очікуємо відповідь майстра (залишилось до 24 год)»*.
   - Якщо через **48 год** відповіді немає → `pg_cron` автоматично переводить у `expired`, а клієнт отримує Push *«Майстер не встиг відповісти. Оберіть іншого майстра або створіть тендер в 1 клік»* (із кнопкою копіювання даних у тендер).
4. Майстер через `respond_direct_order` може: **прийняти (`accepted`)**, **відхилити (`declined`)** або **запропонувати інший час (`rescheduled`)**, який клієнт підтверджує або скасовує.

### 3.2. Петля відкритих контактів (`contact_reveals → direct_followup → review`)

Чітка точка входу для `direct_followup` та розмежування верифікованих і софт-відгуків:

```mermaid
sequenceDiagram
    actor Client as Замовник
    participant App as Expo App
    participant DB as Supabase RPC / pg_cron
    participant Push as Edge: dispatch-push
    actor Spec as Виконавець

    Client->>App: Натискає «Показати контакти» у профілі майстра (C-05)
    App->>DB: log_contact_reveal(specialist_id, channel)
    DB-->>App: Повертає телефон / Telegram / Viber + інкремент аналітики майстра
    Note over Client,Spec: Клієнт дзвонить або пише майстру напряму поза платформою

    Note over DB,Push: Через 24–48 год pg_cron знаходить reveal без followup_sent_at (макс. 1 push!)
    DB->>Push: dispatch-push клієнту: «Чи домовилися ви з майстром?»
    Push-->>Client: Push із deep link на C-11

    alt Клієнт натискає «Так, робота виконана»
        Client->>App: Підтверджує факт роботи (C-11)
        App->>DB: confirm_followup_order(contact_reveal_id, category_id, service_date)
        Note over DB: Створює orders(order_type='direct_followup', status='pending_confirmation', expires_at=now()+7d)
        DB->>Push: Push майстру: «Клієнт підтвердив виконану роботу. Підтвердити?»

        alt Майстер підтверджує (respond_followup_order = confirmed)
            Spec->>DB: respond_followup_order(order_id, 'confirmed')
            DB->>Push: Push клієнту: «Замовлення підтверджено — залиште відгук»
            Client->>DB: submit_review() -> Верифікований відгук (is_verified_order=true, вага 1.0)
        else Майстер ігнорує 7 днів (pg_cron -> expired)
            Note over DB: status='expired' автоматично через 7 днів
            DB->>Push: Push клієнту: «Ви можете залишити відгук про роботу майстра»
            Client->>DB: submit_review() -> Софт-відгук (is_verified_order=false, вага 0.35)
        else Майстер відхиляє (respond_followup_order = rejected)
            Spec->>DB: respond_followup_order(order_id, 'rejected', reason)
            Note over Client,DB: Софт-відгук ЗАБЛОКОВАНО. Клієнт може подати скаргу (reports) з доказом
        end
    else Клієнт ігнорує або тисне «Не домовились»
        Note over DB: direct_followup НЕ створюється, софт-відгук НЕ доступний
    end
```

---

## 4. Потік 4: Верифікація KYC та бізнесу (ФОП / Компанія)

```mermaid
flowchart TD
    Start["Виконавець відкриває P-13"] --> Type{"Тип виконавця"}
    Type -- "individual" --> UploadID["Завантаження фото ID + селфі у приватний bucket kyc-documents"]
    Type -- "fop" --> UploadFOP["Фото ID + селфі + введення РНОКПП (10 цифр, у tax_id_private)"]
    Type -- "company" --> UploadComp["Фото ID підписанта + селфі + ЄДРПОУ (8 цифр) + назва юрособи"]

    UploadID --> CreateReq["Створення verification_requests (status=pending, HMAC-SHA256 document_hash)"]
    UploadFOP --> RegistryCheck["Edge: verify-business-registry (OpenDataBot API)"]
    UploadComp --> RegistryCheck

    RegistryCheck --> ApiOk{"OpenDataBot доступний?"}
    ApiOk -- "Так" --> ApiResult["verification_method=api + збереження результату ЄДР"]
    ApiOk -- "Ні (таймаут/помилка)" --> ManualFlag["verification_method=manual (ручна перевірка модератором у ЄДР)"]

    ApiResult --> CreateReq
    ManualFlag --> CreateReq

    CreateReq --> ModQueue["Черга в Next.js адмінці (SLA: 24–48 год у робочі дні)"]
    ModQueue --> ModReview["Модератор переглядає фото через 5-хв signed URL"]
    ModReview --> Decision{"Рішення admin-decide-verification"}

    Decision -- "approved" --> Approved["status=approved, specialist_profiles.is_verified=true, files_purge_after=now()+7d"]
    Decision -- "rejected" --> Rejected["status=rejected + обов'язковий decision_reason, files_purge_after=now()+30d"]

    Approved --> PurgeJob["pg_cron + purge-expired-kyc: автовидалення фото, збереження аудиту і document_hash"]
    Rejected --> PurgeJob
```

---

## 5. Окремі діаграми станів (State Machines)

Оскільки життєві цикли `tender`, `direct` і `direct_followup` мають суттєво різні правила, кожен тип замовлення має власну формальну state-машину, закріплену в БД (`CHECK`-обмеження та `transition_order_status` RPC).

### 5.1. Стан тендерного замовлення (`order_type = 'tender'`)

```mermaid
stateDiagram-v2
    [*] --> draft: Збереження чернетки
    [*] --> open: create_tender_order()
    draft --> open: Публікація заявки
    draft --> cancelled: Видалення чернетки

    open --> assigned: accept_proposal() (відкриття order_private_details)
    open --> cancelled: Клієнт скасував до вибору
    open --> expired: pg_cron (7 днів без вибору виконавця)

    assigned --> in_progress: Виконавець розпочав роботу
    assigned --> cancelled: Взаємна відмова або скасування до старту

    in_progress --> completed: Підтвердження виконання (відкриває верифікований відгук)
    in_progress --> disputed: Подача скарги будь-якою стороною
    in_progress --> cancelled: Скасування за згодою сторін

    disputed --> completed: Рішення модератора (робота виконана)
    disputed --> cancelled: Рішення модератора (замовлення скасовано)

    completed --> [*]
    cancelled --> [*]
    expired --> [*]
```

### 5.2. Стан прямого замовлення (`order_type = 'direct'`)

```mermaid
stateDiagram-v2
    [*] --> requested: create_direct_order() (expires_at = +48h)

    requested --> accepted: respond_direct_order('accepted')
    requested --> declined: respond_direct_order('declined')
    requested --> rescheduled: respond_direct_order('rescheduled', new_time)
    requested --> cancelled: Клієнт скасував до відповіді
    requested --> expired: pg_cron через 48 год (нагадування майстру о 24 год)

    rescheduled --> accepted: Клієнт прийняв новий час
    rescheduled --> cancelled: Клієнт відхилив новий час
    rescheduled --> expired: pg_cron через 48 год без відповіді клієнта

    accepted --> in_progress: Старт виконання робіт
    accepted --> cancelled: Скасування до початку робіт

    in_progress --> completed: Завершення робіт (відкриває верифікований відгук)
    in_progress --> disputed: Відкриття спору
    in_progress --> cancelled: Скасування за згодою

    disputed --> completed: Рішення модератора
    disputed --> cancelled: Рішення модератора

    completed --> [*]
    declined --> [*]
    cancelled --> [*]
    expired --> [*]
```

### 5.3. Стан підтвердження після показу контактів (`order_type = 'direct_followup'`)

```mermaid
stateDiagram-v2
    [*] --> pending_confirmation: confirm_followup_order() клієнтом після contact_reveal (expires_at = +7d)

    pending_confirmation --> confirmed: respond_followup_order('confirmed') майстром
    pending_confirmation --> rejected: respond_followup_order('rejected') майстром
    pending_confirmation --> expired: pg_cron через 7 днів без відповіді майстра

    confirmed --> completed: Автоматично або після залишення верифікованого відгуку (вага 1.0)
    expired --> [*]: Дозволено 1 софт-відгук клієнта (вага 0.35, антифрод phone_hash)
    rejected --> [*]: Відгук заблоковано (можливе оскарження в reports)
    completed --> [*]
```

### 5.4. Стан пропозиції на тендер (`proposals.status`)

```mermaid
stateDiagram-v2
    [*] --> pending: submit_proposal()
    pending --> accepted: accept_proposal() клієнтом
    pending --> rejected: Клієнт обрав іншого або відхилив
    pending --> withdrawn: withdraw_proposal() майстром
    pending --> expired: Тендер скасовано або expired
    accepted --> [*]
    rejected --> [*]
    withdrawn --> [*]
    expired --> [*]
```

### 5.5. Стан заявки на верифікацію (`verification_requests.status`)

```mermaid
stateDiagram-v2
    [*] --> pending: Подача KYC-анкети (P-13)
    pending --> in_review: Модератор взяв заявку в роботу
    in_review --> approved: Схвалення (files_purge_after = +7d)
    in_review --> rejected: Відхилення + decision_reason (files_purge_after = +30d)
    approved --> [*]
    rejected --> [*]
```
