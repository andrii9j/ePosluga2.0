import tokens from '../../design/design-tokens.json';

const config = {
  content: ['./src/**/*.{ts,tsx}'],
  theme: {
    extend: {
      colors: {
        brand: tokens.color.brand,
        canvas: 'var(--ep-canvas)',
        surface: 'var(--ep-surface)',
        subtle: 'var(--ep-subtle)',
        border: 'var(--ep-border)',
        'text-primary': 'var(--ep-text)',
        'text-secondary': 'var(--ep-text-sec)',
        'text-muted': 'var(--ep-text-muted)',
        primary: 'var(--ep-primary)',
        'primary-fill': 'var(--ep-primary-fill)',
        'primary-soft': 'var(--ep-primary-soft)',
        verified: 'var(--ep-verified)',
        'verified-soft': 'var(--ep-verified-soft)',
        danger: 'var(--ep-danger)',
        'danger-fill': 'var(--ep-danger-fill)',
        'danger-soft': 'var(--ep-danger-soft)',
      },
    },
  },
};

export default config;
