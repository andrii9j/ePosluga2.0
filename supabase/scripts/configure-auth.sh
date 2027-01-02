#!/usr/bin/env bash
# =============================================================================
# Sprint 0 Mandatory Auth Configuration via Supabase Management API
# Reference: docs/09-runbook.md §1 & §3
#
# Configures:
#   1. Custom Access Token Hook (pg-functions://postgres/public/custom_access_token_hook)
#   2. Project-wide rate_limit_sms_sent (default 30/hr -> 200/hr; works on Free & Pro)
#
# Usage:
#   export SUPABASE_ACCESS_TOKEN="sbp_..."
#   export SUPABASE_PROJECT_REF="abcdefghijklmnopqrst"
#   ./supabase/scripts/configure-auth.sh
# =============================================================================
set -euo pipefail

: "${SUPABASE_ACCESS_TOKEN:?Set SUPABASE_ACCESS_TOKEN (personal access token)}"
: "${SUPABASE_PROJECT_REF:?Set SUPABASE_PROJECT_REF (20-char project ref)}"
SMS_RATE_LIMIT="${SMS_RATE_LIMIT:-200}"

echo "Configuring Auth Hook & rate_limit_sms_sent=${SMS_RATE_LIMIT} for project ${SUPABASE_PROJECT_REF}..."

HTTP_CODE=$(curl -sS -o /tmp/supabase_auth_patch_resp.json -w "%{http_code}" \
  -X PATCH "https://api.supabase.com/v1/projects/${SUPABASE_PROJECT_REF}/config/auth" \
  -H "Authorization: Bearer ${SUPABASE_ACCESS_TOKEN}" \
  -H "Content-Type: application/json" \
  -d "{
    \"hook_custom_access_token_enabled\": true,
    \"hook_custom_access_token_uri\": \"pg-functions://postgres/public/custom_access_token_hook\",
    \"rate_limit_sms_sent\": ${SMS_RATE_LIMIT},
    \"mfa_totp_enroll_enabled\": true,
    \"mfa_totp_verify_enabled\": true
  }")

if [[ "${HTTP_CODE}" -lt 200 || "${HTTP_CODE}" -ge 300 ]]; then
  echo "[ERROR] Supabase Management API returned HTTP ${HTTP_CODE}:" >&2
  cat /tmp/supabase_auth_patch_resp.json >&2
  rm -f /tmp/supabase_auth_patch_resp.json
  exit 1
fi

rm -f /tmp/supabase_auth_patch_resp.json
echo "[OK] Auth Hook enabled, TOTP MFA enabled, and rate_limit_sms_sent set to ${SMS_RATE_LIMIT}/hr."
