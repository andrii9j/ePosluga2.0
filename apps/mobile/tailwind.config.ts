import tokens from '../../design/design-tokens.json';

/**
 * NativeWind v4 / Tailwind config driven strictly by design/design-tokens.json (docs/10).
 */
const config = {
  content: ['./app/**/*.{ts,tsx}', './components/**/*.{ts,tsx}', './features/**/*.{ts,tsx}'],
  theme: {
    extend: {
      colors: {
        brand: tokens.color.brand,
        canvas: 'var(--ep-canvas)',
        surface: 'var(--ep-surface)',
        subtle: 'var(--ep-subtle)',
        border: 'var(--ep-border)',
        'border-strong': 'var(--ep-border-strong)',
        'text-primary': 'var(--ep-text)',
        'text-secondary': 'var(--ep-text-sec)',
        'text-muted': 'var(--ep-text-muted)',
        primary: 'var(--ep-primary)',
        'primary-fill': 'var(--ep-primary-fill)',
        'primary-soft': 'var(--ep-primary-soft)',
        accent: 'var(--ep-accent)',
        'accent-soft': 'var(--ep-accent-soft)',
        verified: 'var(--ep-verified)',
        'verified-fill': 'var(--ep-verified-fill)',
        'verified-soft': 'var(--ep-verified-soft)',
        danger: 'var(--ep-danger)',
        'danger-fill': 'var(--ep-danger-fill)',
        'danger-soft': 'var(--ep-danger-soft)',
        info: 'var(--ep-info)',
        'info-soft': 'var(--ep-info-soft)',
      },
      borderRadius: {
        card: `${tokens.radius.lg}px`,
        control: `${tokens.radius.md}px`,
        sheet: `${tokens.radius.xl}px`,
      },
    },
  },
};

export default config;
