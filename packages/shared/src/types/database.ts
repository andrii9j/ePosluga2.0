/**
 * Canonical TypeScript domain types mirrored from docs/04-database-schema.md
 * and docs/05-api-and-realtime-spec.md.
 * In Sprint 0+, `pnpm db:types` generates full Supabase client types alongside these domain contracts.
 */

export type AppMode = 'client' | 'specialist';
export type AdminRole = 'moderator' | 'super_admin';
export type SpecialistType = 'individual' | 'fop' | 'company';
export type TaxIdType = 'rnokpp' | 'edrpou';
export type ServiceMode = 'at_client' | 'at_specialist' | 'online';
export type PricingType = 'fixed' | 'hourly' | 'negotiable';
export type OrderType = 'tender' | 'direct' | 'direct_followup';
export type OrderStatus =
  | 'draft'
  | 'open'
  | 'assigned'
  | 'requested'
  | 'accepted'
  | 'declined'
  | 'rescheduled'
  | 'pending_confirmation'
  | 'confirmed'
  | 'rejected'
  | 'in_progress'
  | 'completed'
  | 'cancelled'
  | 'expired'
  | 'disputed';

export type ProposalStatus = 'pending' | 'accepted' | 'rejected' | 'withdrawn' | 'expired';
export type VerificationStatus = 'pending' | 'in_review' | 'approved' | 'rejected';
export type VerificationMethod = 'api' | 'manual';
export type ContactChannel = 'phone' | 'telegram' | 'viber';
export type AttachmentStage = 'initial' | 'progress' | 'completion';
export type ReportStatus = 'open' | 'in_review' | 'resolved' | 'dismissed';
export type ExportJobStatus = 'queued' | 'processing' | 'ready' | 'failed' | 'expired';

export type FeatureFlagKey =
  | 'maps_autocomplete_enabled'
  | 'soft_reviews_enabled'
  | 'admin_use_roles_table_override'
  | 'export_jobs_enabled'
  | 'monetization_wallet_enabled'
  | 'pro_promotions_enabled'
  | 'safe_deal_escrow_enabled';

export interface SearchSpecialistItem {
  user_id: string;
  display_name: string;
  specialist_type: SpecialistType;
  /** Strictly company 8-digit EDRPOU only; always null for FOP and individual. */
  tax_id_public: string | null;
  is_verified: boolean;
  is_pro: boolean;
  rating_avg: number;
  reviews_count: number;
  verified_reviews_count: number;
  price_from: number | null;
  distance_km: number | null;
  avatar_url: string | null;
  base_settlement_name: string | null;
}

export interface SearchOpenTenderItem {
  order_id: string;
  category_id: number;
  title: string;
  description: string | null;
  service_mode: ServiceMode;
  settlement_name: string | null;
  district_name: string | null;
  budget_from: number | null;
  budget_to: number | null;
  pricing_type: PricingType;
  proposals_count: number;
  preview_photo: string | null;
  already_proposed: boolean;
  created_at: string;
}

export interface ContactRevealResponse {
  contact_reveal_id: string;
  phone_public: string | null;
  telegram_username: string | null;
  viber_phone: string | null;
}
