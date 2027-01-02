-- =============================================================================
-- Migration 0003: Indexes (PostGIS GIST, pg_trgm GIN, Rate Limits) (docs/04 §4)
-- =============================================================================

-- Geospatial PostGIS GIST indexes
CREATE INDEX idx_settlements_center_gist ON public.ua_settlements USING GIST (center_point);
CREATE INDEX idx_specialists_loc_gist    ON public.specialist_profiles USING GIST (base_location) WHERE is_active = true;
CREATE INDEX idx_orders_open_loc_gist    ON public.orders USING GIST (approx_location) WHERE order_type = 'tender' AND status = 'open';

-- Fuzzy Ukrainian text search (pg_trgm GIN)
CREATE INDEX idx_settlements_name_trgm   ON public.ua_settlements USING GIN (name_uk extensions.gin_trgm_ops);
CREATE INDEX idx_specialists_name_trgm   ON public.specialist_profiles USING GIN (display_name extensions.gin_trgm_ops);
CREATE INDEX idx_specialists_bio_trgm    ON public.specialist_profiles USING GIN (bio extensions.gin_trgm_ops);
CREATE INDEX idx_orders_open_title_trgm  ON public.orders USING GIN (title extensions.gin_trgm_ops) WHERE status = 'open';

-- Hot catalog & tender feed filters + scheduled retention indexes
CREATE INDEX idx_spec_cat_catid          ON public.specialist_categories (category_id, specialist_id);
CREATE INDEX idx_orders_tender_feed      ON public.orders (category_id, settlement_id, created_at DESC) WHERE order_type = 'tender' AND status = 'open';
CREATE INDEX idx_orders_expiring         ON public.orders (expires_at) WHERE status IN ('open', 'requested', 'rescheduled', 'pending_confirmation');
CREATE INDEX idx_messages_conv_created   ON public.messages (conversation_id, created_at DESC);
CREATE INDEX idx_geocoding_expires       ON public.geocoding_cache (expires_at) WHERE lat IS NOT NULL;
CREATE INDEX idx_kyc_purge_due           ON public.verification_requests (files_purge_after) WHERE files_purged_at IS NULL AND files_purge_after IS NOT NULL;
CREATE INDEX idx_reveals_followup_due    ON public.contact_reveals (created_at) WHERE followup_sent_at IS NULL AND followup_dismissed_at IS NULL;

-- Composite (user_id, created_at DESC) indexes for Redis-free RPC Rate Limits
CREATE INDEX idx_proposals_rate_limit    ON public.proposals (specialist_id, created_at DESC);
CREATE INDEX idx_orders_rate_limit       ON public.orders (client_id, created_at DESC);
CREATE INDEX idx_reveals_rate_limit      ON public.contact_reveals (client_id, created_at DESC);
CREATE INDEX idx_messages_rate_limit     ON public.messages (sender_id, created_at DESC);
CREATE INDEX idx_reviews_rate_limit      ON public.reviews (author_id, created_at DESC);
