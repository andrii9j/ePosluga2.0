/**
 * PostHog Analytics & PII-Safe Session Replay Configuration (docs/03 §6.2 & §6.3).
 * Complies with Law of Ukraine "Про захист персональних даних".
 */

export const POSTHOG_SESSION_REPLAY_CONFIG = {
  maskAllTextInputs: true,
  maskAllSandboxedViews: true,
  maskAllImages: false,
  /** Screens & fields that must NEVER be captured in session replay */
  piiBlockedRoutes: ['/settings/privacy-data', '/(specialist)/verification', '/chats'],
  piiBlockedFields: [
    'phone',
    'phone_public',
    'contact_phone',
    'tax_id_private',
    'exact_address',
    'apartment_details',
    'access_notes',
  ] as const,
} as const;

export type AnalyticsEventName =
  | 'auth_completed'
  | 'role_switched'
  | 'specialist_search_executed'
  | 'contact_revealed'
  | 'order_created'
  | 'proposal_submitted'
  | 'proposal_accepted'
  | 'followup_confirmed'
  | 'order_completed'
  | 'review_left'
  | 'chat_message_sent'
  | 'kyc_submitted';

const PII_FORBIDDEN_KEYS = new Set<string>([
  'phone',
  'phone_public',
  'contact_phone',
  'tax_id',
  'tax_id_private',
  'rnokpp',
  'exact_address',
  'full_name',
  'message_body',
]);

/**
 * Strips any accidental PII keys before sending events to PostHog.
 */
export function sanitizeAnalyticsProperties(
  props: Record<string, string | number | boolean | null | undefined>,
): Record<string, string | number | boolean | null> {
  const safe: Record<string, string | number | boolean | null> = {};
  for (const [k, v] of Object.entries(props)) {
    if (v === undefined) continue;
    if (PII_FORBIDDEN_KEYS.has(k.toLowerCase())) continue;
    safe[k] = v;
  }
  return safe;
}
