-- =============================================================================
-- Idempotent pg_cron Job Registration (run post-deploy; kept outside pg_dump)
-- Reference: docs/04 §6.2 & docs/06 §3
-- =============================================================================

-- 1. Expire open tenders (+7d), direct orders (+48h), rescheduled (+24h), direct_followup (+7d)
CREATE OR REPLACE FUNCTION public.cron_expire_orders()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count INTEGER := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(701001) THEN
    RETURN 0;
  END IF;

  WITH expired AS (
    UPDATE public.orders
    SET status = 'expired', updated_at = now()
    WHERE status IN ('open', 'requested', 'rescheduled', 'pending_confirmation')
      AND expires_at IS NOT NULL
      AND expires_at <= now()
    RETURNING id, status
  )
  SELECT COUNT(*) INTO v_count FROM expired;

  RETURN v_count;
END;
$$;

-- 2. Nullify lat/lng in geocoding_cache after 30 days (Google Maps ToS §3.2.3)
CREATE OR REPLACE FUNCTION public.cron_cleanup_geocoding_cache()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count INTEGER := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(701002) THEN
    RETURN 0;
  END IF;

  WITH cleaned AS (
    UPDATE public.geocoding_cache
    SET lat = NULL, lng = NULL
    WHERE expires_at < now() AND (lat IS NOT NULL OR lng IS NOT NULL)
    RETURNING address_text_hash
  )
  SELECT COUNT(*) INTO v_count FROM cleaned;

  RETURN v_count;
END;
$$;

-- 3. Remove expired 30-day deleted phone cooldowns
CREATE OR REPLACE FUNCTION public.cron_cleanup_phone_cooldowns()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count INTEGER := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(701003) THEN
    RETURN 0;
  END IF;

  WITH deleted AS (
    DELETE FROM public.deleted_phone_cooldowns
    WHERE blocked_until <= now()
    RETURNING phone_hash
  )
  SELECT COUNT(*) INTO v_count FROM deleted;

  RETURN v_count;
END;
$$;

-- Idempotent schedule registration (safe to run repeatedly after migrations/restores)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'cron') THEN
    PERFORM cron.unschedule(jobid)
    FROM cron.job
    WHERE jobname IN (
      'eposluga_expire_orders',
      'eposluga_cleanup_geocoding_cache',
      'eposluga_cleanup_phone_cooldowns'
    );

    PERFORM cron.schedule('eposluga_expire_orders', '*/15 * * * *', 'SELECT public.cron_expire_orders();');
    PERFORM cron.schedule('eposluga_cleanup_geocoding_cache', '0 3 * * *', 'SELECT public.cron_cleanup_geocoding_cache();');
    PERFORM cron.schedule('eposluga_cleanup_phone_cooldowns', '15 3 * * *', 'SELECT public.cron_cleanup_phone_cooldowns();');
  END IF;
END;
$$;
