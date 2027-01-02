import { describe, expect, it, vi } from 'vitest';

vi.mock('react-native', () => ({
  Platform: { OS: 'android' },
}));

import { getAccessibleButtonSpec } from '../../components/ui/Button.js';
import { getStatusBadgeSpec } from '../../components/ui/StatusBadge.js';
import { POSTHOG_SESSION_REPLAY_CONFIG, sanitizeAnalyticsProperties } from '../../lib/analytics.js';

describe('@eposluga/mobile Sprint 0 a11y & PII invariants', () => {
  it('enforces 48dp touch target, accessibilityRole, and 1.5x maxFontScale on Button', () => {
    const spec = getAccessibleButtonSpec({ label: 'Показати контакти', variant: 'primary' });
    expect(spec.accessibilityRole).toBe('button');
    expect(spec.accessibilityLabel).toBe('Показати контакти');
    expect(spec.minHeight).toBeGreaterThanOrEqual(48);
    expect(spec.maxFontSizeMultiplier).toBe(1.5);
    expect(spec.className).toContain('bg-primary-fill');
  });

  it('always pairs icon + Ukrainian label on StatusBadge (WCAG 1.4.1)', () => {
    const badge = getStatusBadgeSpec('pending_confirmation');
    expect(badge.labelUk).toBe('Чекає підтвердження');
    expect(badge.icon).toBe('clock');
    expect(badge.accessibilityLabel).toContain('Чекає підтвердження');
  });

  it('masks text inputs and strips forbidden PII fields from PostHog events', () => {
    expect(POSTHOG_SESSION_REPLAY_CONFIG.maskAllTextInputs).toBe(true);
    expect(POSTHOG_SESSION_REPLAY_CONFIG.piiBlockedFields).toContain('tax_id_private');
    const clean = sanitizeAnalyticsProperties({
      order_type: 'tender',
      phone: '+380671234567',
      tax_id_private: '3145609821',
      exact_address: 'Київ, пр-т Івасюка, 24',
      photos_count: 2,
    });
    expect(clean).toEqual({ order_type: 'tender', photos_count: 2 });
  });
});
