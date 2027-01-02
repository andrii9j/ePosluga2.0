import type { AdminRole } from '@eposluga/shared';

export interface AdminSessionClaims {
  userId: string;
  aal: 'aal1' | 'aal2' | null;
  adminRole: AdminRole | null;
  rolesTableOverrideActive?: boolean;
}

export type AdminGuardResult =
  | { allowed: true; role: AdminRole }
  | { allowed: false; reason: 'ERR_UNAUTHENTICATED' | 'ERR_MFA_REQUIRED' | 'ERR_FORBIDDEN_ROLE'; redirectTo: string };

/**
 * Enforces docs/02c & docs/09 security invariants:
 *  - Every admin route (except /login & /mfa-verify) requires valid adminRole
 *    ('moderator' | 'super_admin') AND AAL2 TOTP MFA.
 *  - /flags and /audit additionally require 'super_admin'.
 *  - Session Replay is strictly disabled on /kyc and /users routes (docs/03 §6.3).
 */
export function evaluateAdminAccess(pathname: string, session: AdminSessionClaims | null): AdminGuardResult {
  if (!session || !session.userId) {
    return { allowed: false, reason: 'ERR_UNAUTHENTICATED', redirectTo: '/login' };
  }
  if (!session.adminRole) {
    return { allowed: false, reason: 'ERR_FORBIDDEN_ROLE', redirectTo: '/login?error=no_admin_role' };
  }
  if (session.aal !== 'aal2') {
    return { allowed: false, reason: 'ERR_MFA_REQUIRED', redirectTo: '/mfa-verify' };
  }
  const superAdminOnly = pathname.startsWith('/flags') || pathname.startsWith('/audit') || pathname.startsWith('/categories');
  if (superAdminOnly && session.adminRole !== 'super_admin') {
    return { allowed: false, reason: 'ERR_FORBIDDEN_ROLE', redirectTo: '/' };
  }
  return { allowed: true, role: session.adminRole };
}

export function isSessionReplayAllowedOnAdminRoute(pathname: string): boolean {
  return !pathname.startsWith('/kyc') && !pathname.startsWith('/users');
}
