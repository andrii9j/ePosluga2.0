import { describe, expect, it } from 'vitest';
import { designTokens } from '../constants.js';

function relativeLuminance(hex: string): number {
  const clean = hex.replace('#', '');
  const rgb = [0, 2, 4].map((i) => parseInt(clean.slice(i, i + 2), 16) / 255);
  const lin = rgb.map((c) => (c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)));
  return 0.2126 * lin[0]! + 0.7152 * lin[1]! + 0.0722 * lin[2]!;
}

function contrastRatio(a: string, b: string): number {
  const [l1, l2] = [relativeLuminance(a), relativeLuminance(b)].sort((x, y) => y - x);
  return (l1! + 0.05) / (l2! + 0.05);
}

describe('Design Tokens WCAG 2.1 AA automated contrast guard', () => {
  for (const theme of ['light', 'dark'] as const) {
    it(`passes >= 4.5:1 on all 18 semantic pairs in ${theme} theme`, () => {
      const c = designTokens.color.semantic[theme];
      const pairs: [string, string, string][] = [
        ['textPrimary/bgSurface', c.textPrimary, c.bgSurface],
        ['textPrimary/bgCanvas', c.textPrimary, c.bgCanvas],
        ['textSecondary/bgSurface', c.textSecondary, c.bgSurface],
        ['textSecondary/bgCanvas', c.textSecondary, c.bgCanvas],
        ['textSecondary/bgSubtle', c.textSecondary, c.bgSubtle],
        ['textMuted/bgSurface', c.textMuted, c.bgSurface],
        ['textMuted/bgCanvas', c.textMuted, c.bgCanvas],
        ['textMuted/bgSubtle', c.textMuted, c.bgSubtle],
        ['white/primaryFill', '#FFFFFF', c.primaryFill],
        ['white/dangerFill', '#FFFFFF', c.dangerFill],
        ['white/verifiedFill', '#FFFFFF', c.verifiedFill],
        ['primary/bgSurface', c.primary, c.bgSurface],
        ['primary/primarySoft', c.primary, c.primarySoft],
        ['verified/verifiedSoft', c.verified, c.verifiedSoft],
        ['accent/accentSoft', c.accent, c.accentSoft],
        ['danger/dangerSoft', c.danger, c.dangerSoft],
        ['info/infoSoft', c.info, c.infoSoft],
        ['softReviewText/softReviewBg', c.softReviewText, c.softReviewBg],
      ];

      for (const [label, fg, bg] of pairs) {
        expect(contrastRatio(fg, bg), `${theme}.${label} (${fg} on ${bg})`).toBeGreaterThanOrEqual(4.5);
      }
    });
  }

  it('enforces 48px cross-platform touch target and focus-visible / reduced-motion tokens', () => {
    expect(designTokens.touchTarget.crossPlatformMinPx).toBeGreaterThanOrEqual(48);
    expect(designTokens.touchTarget.androidMinDp).toBeGreaterThanOrEqual(48);
    expect(designTokens.touchTarget.iosMinPt).toBeGreaterThanOrEqual(44);
    expect(designTokens.accessibility.focusRing.widthPx).toBeGreaterThanOrEqual(2);
    expect(designTokens.accessibility.reducedMotion.disableSkeletonShimmer).toBe(true);
  });
});
