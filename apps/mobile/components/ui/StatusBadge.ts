import { designTokens, type OrderStatus } from '@eposluga/shared';

export interface StatusBadgeSpec {
  labelUk: string;
  icon: string;
  toneClass: string;
  accessibilityLabel: string;
}

const TONE_CLASS_MAP: Record<string, string> = {
  primary: 'bg-primary-soft text-primary',
  verified: 'bg-verified-soft text-verified',
  accent: 'bg-accent-soft text-accent',
  warning: 'bg-accent-soft text-accent',
  danger: 'bg-danger-soft text-danger',
  info: 'bg-info-soft text-info',
  muted: 'bg-subtle text-text-secondary',
};

/**
 * WCAG 1.4.1 compliant status badge (always combines icon + Ukrainian text + semantic tone).
 * Zero raw hex colors allowed (enforced by pnpm lint:tokens).
 */
export function getStatusBadgeSpec(status: Exclude<OrderStatus, 'draft'>): StatusBadgeSpec {
  const entry = designTokens.statusBadges[status];
  return {
    labelUk: entry.labelUk,
    icon: entry.icon,
    toneClass: TONE_CLASS_MAP[entry.tone] ?? TONE_CLASS_MAP.muted!,
    accessibilityLabel: `Статус замовлення: ${entry.labelUk}`,
  };
}
