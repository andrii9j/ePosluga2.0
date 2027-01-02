import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import axe from 'axe-core';
import { describe, expect, it } from 'vitest';
import { AdminShell } from '../components/AdminShell.js';
import { evaluateAdminAccess, isSessionReplayAllowedOnAdminRoute } from '../lib/auth-guard.js';

describe('@eposluga/admin Sprint 0 security & axe-core WCAG 2.1 AA tests', () => {
  it('blocks access without AAL2 TOTP MFA or required admin role', () => {
    expect(evaluateAdminAccess('/kyc', null).allowed).toBe(false);
    expect(
      evaluateAdminAccess('/kyc', { userId: 'u1', aal: 'aal1', adminRole: 'super_admin' }),
    ).toEqual({ allowed: false, reason: 'ERR_MFA_REQUIRED', redirectTo: '/mfa-verify' });

    expect(
      evaluateAdminAccess('/flags', { userId: 'u1', aal: 'aal2', adminRole: 'moderator' }).allowed,
    ).toBe(false);

    expect(
      evaluateAdminAccess('/flags', { userId: 'u1', aal: 'aal2', adminRole: 'super_admin' }).allowed,
    ).toBe(true);
  });

  it('disables PostHog Session Replay on KYC and Users PII admin routes', () => {
    expect(isSessionReplayAllowedOnAdminRoute('/kyc/123')).toBe(false);
    expect(isSessionReplayAllowedOnAdminRoute('/users/456')).toBe(false);
    expect(isSessionReplayAllowedOnAdminRoute('/flags')).toBe(true);
  });

  it('passes axe-core WCAG 2.1 AA checks on rendered AdminShell HTML with 0 violations', async () => {
    const html = renderToStaticMarkup(
      <AdminShell title="Дашборд операцій і квот" activePath="/">
        <section aria-label="Стан квот платформи">
          <p>Усі квоти Supabase Free в межах норми (&lt; 70%).</p>
        </section>
      </AdminShell>,
    );

    document.documentElement.lang = 'uk';
    document.title = 'ePosluga2.0 Admin';
    document.body.innerHTML = html;

    const results = await axe.run(document.body, {
      rules: {
        // jsdom does not compute CSS layout colors; color contrast is verified mathematically in @eposluga/shared
        'color-contrast': { enabled: false },
      },
    });

    expect(results.violations, JSON.stringify(results.violations, null, 2)).toEqual([]);
  });
});
