import designTokens from '../../../design/design-tokens.json';

export { designTokens };

/**
 * Canonical media & anti-fraud limits (docs/01, docs/04, docs/05).
 */
export const MEDIA_LIMITS = {
  MAX_IMAGE_SIZE_KB: 300,
  MAX_IMAGE_SIZE_BYTES: 300 * 1024,
  MAX_IMAGE_DIMENSION_PX: 1600,
  JPEG_WEBP_QUALITY: 0.8,
  MAX_PORTFOLIO_PHOTOS: 10,
  MAX_ORDER_ATTACHMENTS: 5,
  MAX_INITIAL_ORDER_PHOTOS: 3,
  MAX_REVIEW_PHOTOS: 3,
  MAX_REPORT_EVIDENCE_PHOTOS: 3,
} as const;

export const RATE_LIMITS = {
  SMS_PROJECT_HOURLY_TARGET: 200,
  SMS_COOLDOWN_SEC: 60,
  SMS_PER_PHONE_HOURLY: 5,
  SMS_PER_IP_HOURLY: 20,
  PROPOSALS_PER_DAY: 5,
  ORDERS_PER_DAY: 10,
  CONTACT_REVEALS_PER_HOUR: 20,
  CHAT_MESSAGES_PER_MIN: 60,
  REVIEWS_PER_HOUR: 3,
} as const;

export const RETENTION_DAYS = {
  KYC_APPROVED_PURGE: 7,
  KYC_REJECTED_PURGE: 30,
  GEOCODING_CACHE_TTL: 30,
  DELETED_PHONE_COOLDOWN: 30,
  TENDER_EXPIRY: 7,
  DIRECT_ORDER_EXPIRY_HOURS: 48,
  DIRECT_FOLLOWUP_EXPIRY_DAYS: 7,
} as const;

export const RATING_WEIGHTS = {
  VERIFIED_ORDER: 1.0,
  SOFT_REVIEW: 0.35,
  BAYESIAN_PRIOR_MEAN: 4.5,
  BAYESIAN_PRIOR_WEIGHT: 3.0,
} as const;

export const DATA_EXPORT_LIMITS = {
  SYNC_MAX_RECORDS: 500,
  SIGNED_URL_EXPIRES_SEC: 300,
} as const;

export const ERROR_CODES = {
  INVALID_UA_PHONE: 'ERR_INVALID_UA_PHONE',
  PHONE_COOLDOWN_ACTIVE: 'ERR_PHONE_COOLDOWN_ACTIVE',
  RATE_LIMITED: 'ERR_RATE_LIMITED',
  PORTFOLIO_LIMIT_EXCEEDED: 'ERR_PORTFOLIO_LIMIT_EXCEEDED',
  INITIAL_PHOTOS_LIMIT: 'ERR_INITIAL_PHOTOS_LIMIT',
  ORDER_ATTACHMENTS_LIMIT: 'ERR_ORDER_ATTACHMENTS_LIMIT',
  INVALID_STATUS_TRANSITION: 'ERR_INVALID_STATUS_TRANSITION',
  ORDER_NOT_OPEN: 'ERR_ORDER_NOT_OPEN',
  DUPLICATE_PROPOSAL: 'ERR_DUPLICATE_PROPOSAL',
  CONVERSATION_READ_ONLY: 'ERR_CONVERSATION_READ_ONLY',
  MESSAGE_VALIDATION: 'ERR_MESSAGE_VALIDATION',
  SOFT_REVIEW_NOT_ELIGIBLE: 'ERR_SOFT_REVIEW_NOT_ELIGIBLE',
  MAPS_QUOTA_FALLBACK: 'ERR_MAPS_QUOTA_FALLBACK',
  MFA_REQUIRED: 'ERR_MFA_REQUIRED',
} as const;

export type ErrorCode = (typeof ERROR_CODES)[keyof typeof ERROR_CODES];

export interface WeightedReviewSample {
  ratingOverall: number;
  isVerifiedOrder: boolean;
}

/**
 * Bayesian weighted specialist rating (docs/01 & docs/05):
 * Verified reviews carry weight 1.00; 7-day soft reviews carry weight 0.35.
 */
export function computeBayesianRating(reviews: WeightedReviewSample[]): number {
  if (reviews.length === 0) return 0;
  let weightedSum = 0;
  let totalWeight = 0;
  for (const r of reviews) {
    const w = r.isVerifiedOrder ? RATING_WEIGHTS.VERIFIED_ORDER : RATING_WEIGHTS.SOFT_REVIEW;
    weightedSum += r.ratingOverall * w;
    totalWeight += w;
  }
  const score =
    (RATING_WEIGHTS.BAYESIAN_PRIOR_WEIGHT * RATING_WEIGHTS.BAYESIAN_PRIOR_MEAN + weightedSum) /
    (RATING_WEIGHTS.BAYESIAN_PRIOR_WEIGHT + totalWeight);
  return Math.round(score * 100) / 100;
}

/**
 * Allowed status transitions per order_type (docs/02b).
 */
export const ORDER_TRANSITIONS = {
  tender: {
    draft: ['open', 'cancelled'],
    open: ['assigned', 'cancelled', 'expired'],
    assigned: ['in_progress', 'cancelled', 'disputed'],
    in_progress: ['completed', 'disputed'],
    disputed: ['completed', 'cancelled'],
    completed: [],
    cancelled: [],
    expired: [],
  },
  direct: {
    requested: ['accepted', 'declined', 'rescheduled', 'cancelled', 'expired'],
    rescheduled: ['accepted', 'cancelled', 'expired'],
    accepted: ['in_progress', 'cancelled', 'disputed'],
    in_progress: ['completed', 'disputed'],
    disputed: ['completed', 'cancelled'],
    completed: [],
    declined: [],
    cancelled: [],
    expired: [],
  },
  direct_followup: {
    pending_confirmation: ['confirmed', 'rejected', 'expired'],
    confirmed: ['completed'],
    completed: [],
    rejected: [],
    expired: [],
  },
} as const;

export function canTransitionOrder(
  orderType: keyof typeof ORDER_TRANSITIONS,
  fromStatus: string,
  toStatus: string,
): boolean {
  const map = ORDER_TRANSITIONS[orderType] as Record<string, readonly string[]>;
  const allowed = map[fromStatus];
  return Array.isArray(allowed) ? allowed.includes(toStatus) : false;
}

export function formatPriceUah(amount: number | null | undefined): string {
  if (amount == null) return 'Договірна';
  return `${amount.toLocaleString('uk-UA').replace(/,/g, ' ')} ₴`;
}
