-- =============================================================================
-- Migration 0001: Extensions & Domain ENUM Types (docs/04-database-schema.md §2)
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS extensions;

CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- Domain ENUM types
CREATE TYPE public.app_mode AS ENUM ('client', 'specialist');
CREATE TYPE public.admin_role AS ENUM ('moderator', 'super_admin');
CREATE TYPE public.specialist_type AS ENUM ('individual', 'fop', 'company');
CREATE TYPE public.tax_id_type AS ENUM ('rnokpp', 'edrpou');
CREATE TYPE public.service_mode AS ENUM ('at_client', 'at_specialist', 'online');
CREATE TYPE public.pricing_type AS ENUM ('fixed', 'hourly', 'negotiable');

CREATE TYPE public.order_type AS ENUM ('tender', 'direct', 'direct_followup');
CREATE TYPE public.order_status AS ENUM (
  -- tender
  'draft', 'open', 'assigned',
  -- direct
  'requested', 'accepted', 'declined', 'rescheduled',
  -- direct_followup
  'pending_confirmation', 'confirmed', 'rejected',
  -- shared
  'in_progress', 'completed', 'cancelled', 'expired', 'disputed'
);

CREATE TYPE public.proposal_status AS ENUM ('pending', 'accepted', 'rejected', 'withdrawn', 'expired');
CREATE TYPE public.verification_status AS ENUM ('pending', 'in_review', 'approved', 'rejected');
CREATE TYPE public.verification_method AS ENUM ('api', 'manual');
CREATE TYPE public.contact_channel AS ENUM ('phone', 'telegram', 'viber');
CREATE TYPE public.attachment_stage AS ENUM ('initial', 'progress', 'completion');
CREATE TYPE public.report_status AS ENUM ('open', 'in_review', 'resolved', 'dismissed');
CREATE TYPE public.export_job_status AS ENUM ('queued', 'processing', 'ready', 'failed', 'expired');
