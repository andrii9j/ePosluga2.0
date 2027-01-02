import { Platform } from 'react-native';
import { designTokens } from '@eposluga/shared';

export type ButtonVariant = 'primary' | 'secondary' | 'danger';

export interface AccessibleButtonSpec {
  accessibilityRole: 'button';
  accessibilityLabel: string;
  accessibilityState: { disabled: boolean; busy: boolean };
  minHeight: number;
  className: string;
  maxFontSizeMultiplier: number;
}

/**
 * Platform-aware WCAG 2.1 AA touch target & semantic token helper (docs/10).
 * Uses zero raw hex literals — all colors come strictly from semantic NativeWind tokens.
 */
export function getAccessibleButtonSpec(params: {
  label: string;
  variant?: ButtonVariant;
  disabled?: boolean;
  loading?: boolean;
}): AccessibleButtonSpec {
  const variant = params.variant ?? 'primary';
  const variantClass =
    variant === 'primary'
      ? 'bg-primary-fill text-white'
      : variant === 'danger'
        ? 'bg-danger-fill text-white'
        : 'bg-subtle text-text-primary border border-border';

  const minHeight =
    Platform.OS === 'android'
      ? designTokens.touchTarget.androidMinDp
      : designTokens.touchTarget.crossPlatformMinPx;

  return {
    accessibilityRole: 'button',
    accessibilityLabel: params.label,
    accessibilityState: {
      disabled: Boolean(params.disabled || params.loading),
      busy: Boolean(params.loading),
    },
    minHeight,
    className: `${variantClass} rounded-control px-4 items-center justify-center font-semibold text-sm`,
    maxFontSizeMultiplier: designTokens.typography.maxFontScale,
  };
}
