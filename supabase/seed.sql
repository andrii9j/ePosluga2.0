-- =============================================================================
-- ePosluga2.0 Seed Data: 10 Base Categories, Ukrainian Settlements (KATOTTG + OSM
-- open coordinates — NEVER Google Geocoding), and 7 Canonical Feature Flags.
-- =============================================================================

-- 1. 7 Canonical Server Feature Flags (docs/03 §6.1)
INSERT INTO public.feature_flags (key, enabled, description) VALUES
  ('maps_autocomplete_enabled',       true,  'Google Places Autocomplete; при false або >85% квоти — миттєвий КАТОТТГ fallback'),
  ('soft_reviews_enabled',            true,  'Дозволяє 7-денні софт-відгуки (вага 0.35) після expired direct_followup'),
  ('admin_use_roles_table_override',  false, 'Аварійний SQL-відкат Custom Access Token Hook (docs/09 Runbook §2). Заблоковано в UI.'),
  ('export_jobs_enabled',             false, 'Асинхронний експорт data_export_jobs для акаунтів із >500 записами (Етап 2)'),
  ('monetization_wallet_enabled',     false, 'Плата за тендерні пропозиції з гаманця виконавця (Етап 2)'),
  ('pro_promotions_enabled',          false, 'Пріоритет PRO/TOP у search_specialists (Етап 2)'),
  ('safe_deal_escrow_enabled',        false, 'Безпечна угода (escrow) через Monobank/LiqPay/WayForPay (Етап 2)')
ON CONFLICT (key) DO NOTHING;

-- 2. 10 Base Service Categories + MVP Subcategories (docs/01)
INSERT INTO public.categories (slug, name_uk, icon, sort_order, allowed_service_modes, default_pricing_type) VALUES
  ('repair',      'Ремонт і будівництво',          'hammer',      1,  ARRAY['at_client']::public.service_mode[], 'negotiable'),
  ('handyman',    'Майстер на годину, сантехніка', 'wrench',      2,  ARRAY['at_client']::public.service_mode[], 'fixed'),
  ('cleaning',    'Клінінг і догляд за домом',     'sparkles',    3,  ARRAY['at_client']::public.service_mode[], 'fixed'),
  ('moving',      'Перевезення та вантажники',     'truck',       4,  ARRAY['at_client']::public.service_mode[], 'hourly'),
  ('appliances',  'Ремонт техніки та електроніки', 'cpu',         5,  ARRAY['at_client','at_specialist']::public.service_mode[], 'negotiable'),
  ('auto',        'Автопослуги та СТО',            'car',         6,  ARRAY['at_specialist','at_client']::public.service_mode[], 'negotiable'),
  ('beauty',      'Краса та здоров’я',             'heart',       7,  ARRAY['at_specialist','at_client']::public.service_mode[], 'fixed'),
  ('tutors',      'Репетитори та навчання',        'book-open',   8,  ARRAY['online','at_specialist','at_client']::public.service_mode[], 'hourly'),
  ('it',          'IT, дизайн та маркетинг',       'code',        9,  ARRAY['online','at_specialist']::public.service_mode[], 'fixed'),
  ('legal',       'Юридичні та бухпослуги',        'scale',       10, ARRAY['online','at_specialist']::public.service_mode[], 'fixed')
ON CONFLICT (slug) DO NOTHING;

-- Sample subcategories for Pilot Categories
INSERT INTO public.categories (parent_id, slug, name_uk, icon, sort_order, allowed_service_modes, default_pricing_type)
SELECT id, 'plumbing', 'Сантехнічні роботи', 'droplet', 1, ARRAY['at_client']::public.service_mode[], 'fixed'
FROM public.categories WHERE slug = 'handyman'
ON CONFLICT (slug) DO NOTHING;

INSERT INTO public.categories (parent_id, slug, name_uk, icon, sort_order, allowed_service_modes, default_pricing_type)
SELECT id, 'electrical', 'Електрика та розетки', 'zap', 2, ARRAY['at_client']::public.service_mode[], 'fixed'
FROM public.categories WHERE slug = 'handyman'
ON CONFLICT (slug) DO NOTHING;

INSERT INTO public.categories (parent_id, slug, name_uk, icon, sort_order, allowed_service_modes, default_pricing_type)
SELECT id, 'furniture-assembly', 'Збірка та ремонт меблів', 'box', 3, ARRAY['at_client']::public.service_mode[], 'fixed'
FROM public.categories WHERE slug = 'handyman'
ON CONFLICT (slug) DO NOTHING;

INSERT INTO public.categories (parent_id, slug, name_uk, icon, sort_order, allowed_service_modes, default_pricing_type)
SELECT id, 'deep-cleaning', 'Генеральне прибирання', 'sparkles', 1, ARRAY['at_client']::public.service_mode[], 'fixed'
FROM public.categories WHERE slug = 'cleaning'
ON CONFLICT (slug) DO NOTHING;

-- 3. Ukrainian Settlements (KATOTTG + OpenStreetMap centroids — 5 Pilot Cities + All Oblast Centers)
INSERT INTO public.ua_settlements (katottg_code, name_uk, settlement_type, hromada_uk, raion_uk, oblast_uk, population, center_point, is_pilot_city) VALUES
  -- 5 Pilot Cities (docs/06 §6.1)
  ('UA80000000000093317', 'Київ',             'місто', 'Київська',             NULL,               'м. Київ',                  2952301, extensions.ST_SetSRID(extensions.ST_MakePoint(30.5234, 50.4501), 4326)::extensions.GEOGRAPHY, true),
  ('UA46060250010015970', 'Львів',            'місто', 'Львівська',            'Львівський',       'Львівська область',         717273, extensions.ST_SetSRID(extensions.ST_MakePoint(24.0316, 49.8429), 4326)::extensions.GEOGRAPHY, true),
  ('UA12020010010037010', 'Дніпро',           'місто', 'Дніпровська',          'Дніпровський',     'Дніпропетровська область',  968502, extensions.ST_SetSRID(extensions.ST_MakePoint(35.0462, 48.4647), 4326)::extensions.GEOGRAPHY, true),
  ('UA51100270010076757', 'Одеса',            'місто', 'Одеська',              'Одеський',         'Одеська область',          1010537, extensions.ST_SetSRID(extensions.ST_MakePoint(30.7233, 46.4825), 4326)::extensions.GEOGRAPHY, true),
  ('UA05020030010063857', 'Вінниця',          'місто', 'Вінницька',            'Вінницький',       'Вінницька область',         369739, extensions.ST_SetSRID(extensions.ST_MakePoint(28.4682, 49.2331), 4326)::extensions.GEOGRAPHY, true),
  -- Regional Centers across all of Ukraine
  ('UA63120270010096107', 'Харків',           'місто', 'Харківська',           'Харківський',      'Харківська область',       1421125, extensions.ST_SetSRID(extensions.ST_MakePoint(36.2304, 49.9935), 4326)::extensions.GEOGRAPHY, false),
  ('UA23060070010069526', 'Запоріжжя',        'місто', 'Запорізька',           'Запорізький',      'Запорізька область',        710052, extensions.ST_SetSRID(extensions.ST_MakePoint(35.1396, 47.8388), 4326)::extensions.GEOGRAPHY, false),
  ('UA26040190010045761', 'Івано-Франківськ', 'місто', 'Івано-Франківська',    'Івано-Франківський','Івано-Франківська область',238196, extensions.ST_SetSRID(extensions.ST_MakePoint(24.7111, 48.9226), 4326)::extensions.GEOGRAPHY, false),
  ('UA61040490010069060', 'Тернопіль',        'місто', 'Тернопільська',        'Тернопільський',   'Тернопільська область',     225004, extensions.ST_SetSRID(extensions.ST_MakePoint(25.5948, 49.5535), 4326)::extensions.GEOGRAPHY, false),
  ('UA53080370010073240', 'Полтава',          'місто', 'Полтавська',           'Полтавський',      'Полтавська область',        279593, extensions.ST_SetSRID(extensions.ST_MakePoint(34.5514, 49.5883), 4326)::extensions.GEOGRAPHY, false),
  ('UA71080490010043381', 'Черкаси',          'місто', 'Черкаська',            'Черкаський',       'Черкаська область',         269836, extensions.ST_SetSRID(extensions.ST_MakePoint(32.0598, 49.4444), 4326)::extensions.GEOGRAPHY, false),
  ('UA68040470010049039', 'Хмельницький',     'місто', 'Хмельницька',          'Хмельницький',     'Хмельницька область',       274452, extensions.ST_SetSRID(extensions.ST_MakePoint(26.9871, 49.4230), 4326)::extensions.GEOGRAPHY, false),
  ('UA18040190010057814', 'Житомир',          'місто', 'Житомирська',          'Житомирський',     'Житомирська область',       261624, extensions.ST_SetSRID(extensions.ST_MakePoint(28.6587, 50.2547), 4326)::extensions.GEOGRAPHY, false),
  ('UA56060470010027994', 'Рівне',            'місто', 'Рівненська',           'Рівненський',      'Рівненська область',        243873, extensions.ST_SetSRID(extensions.ST_MakePoint(26.2516, 50.6199), 4326)::extensions.GEOGRAPHY, false),
  ('UA07080190010077289', 'Луцьк',            'місто', 'Луцька',               'Луцький',          'Волинська область',         215986, extensions.ST_SetSRID(extensions.ST_MakePoint(25.3254, 50.7472), 4326)::extensions.GEOGRAPHY, false),
  ('UA73060610010033137', 'Чернівці',         'місто', 'Чернівецька',          'Чернівецький',     'Чернівецька область',       264298, extensions.ST_SetSRID(extensions.ST_MakePoint(25.9358, 48.2921), 4326)::extensions.GEOGRAPHY, false),
  ('UA21100230010039990', 'Ужгород',          'місто', 'Ужгородська',          'Ужгородський',     'Закарпатська область',      115449, extensions.ST_SetSRID(extensions.ST_MakePoint(22.2879, 48.6208), 4326)::extensions.GEOGRAPHY, false),
  ('UA74100390010085686', 'Чернігів',         'місто', 'Чернігівська',         'Чернігівський',    'Чернігівська область',      282747, extensions.ST_SetSRID(extensions.ST_MakePoint(31.2893, 51.4982), 4326)::extensions.GEOGRAPHY, false),
  ('UA59080270010064234', 'Суми',             'місто', 'Сумська',              'Сумський',         'Сумська область',           256474, extensions.ST_SetSRID(extensions.ST_MakePoint(34.7981, 50.9077), 4326)::extensions.GEOGRAPHY, false),
  ('UA48060150010023991', 'Миколаїв',         'місто', 'Миколаївська',         'Миколаївський',    'Миколаївська область',      470011, extensions.ST_SetSRID(extensions.ST_MakePoint(31.9946, 46.9750), 4326)::extensions.GEOGRAPHY, false),
  ('UA35040210010057896', 'Кропивницький',    'місто', 'Кропивницька',         'Кропивницький',    'Кіровоградська область',    219676, extensions.ST_SetSRID(extensions.ST_MakePoint(32.2623, 48.5079), 4326)::extensions.GEOGRAPHY, false),
  ('UA65100150010079803', 'Херсон',           'місто', 'Херсонська',           'Херсонський',      'Херсонська область',        279131, extensions.ST_SetSRID(extensions.ST_MakePoint(32.6169, 46.6354), 4326)::extensions.GEOGRAPHY, false),
  ('UA71080370010099115', 'Сміла',            'місто', 'Смілянська',           'Черкаський',       'Черкаська область',          65675, extensions.ST_SetSRID(extensions.ST_MakePoint(31.8731, 49.2225), 4326)::extensions.GEOGRAPHY, false)
ON CONFLICT (katottg_code) DO NOTHING;
