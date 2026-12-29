#!/usr/bin/env bash
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

if [ -f .env ]; then
    set -a
    # shellcheck disable=SC1091
    source .env
    set +a
fi

MAIL_DOMAIN="${MAIL_DOMAIN:-example.com}"
MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.${MAIL_DOMAIN}}"
ADMIN_HOSTNAME="${ADMIN_HOSTNAME:-admin.${MAIL_DOMAIN}}"
DKIM_SELECTOR="${DKIM_SELECTOR:-mail}"

PASS=0
WARN=0
FAIL=0

ok()   { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
warn() { echo "  [WARN] $*"; WARN=$((WARN + 1)); }
fail() { echo "  [FAIL] $*"; FAIL=$((FAIL + 1)); }

echo "=== 1. Docker Compose Service Status ==="
for svc in postgres opendkim dovecot postfix postfixadmin roundcube nginx; do
    if docker compose ps --status running --services 2>/dev/null | grep -qx "${svc}"; then
        ok "Container '${svc}' is running"
    else
        fail "Container '${svc}' is NOT running"
    fi
done

echo ""
echo "=== 2. Local Port & TLS Handshake Checks ==="
check_tls() {
    local label="$1" host="$2" port="$3" extra_args="${4:-}"
    # shellcheck disable=SC2086
    if timeout 5 openssl s_client -connect "${host}:${port}" -servername "${MAIL_HOSTNAME}" ${extra_args} </dev/null 2>/dev/null | grep -q "BEGIN CERTIFICATE"; then
        ok "${label} (${host}:${port}) TLS handshake succeeded"
    else
        fail "${label} (${host}:${port}) TLS handshake failed"
    fi
}

check_tls "HTTPS Webmail"     "127.0.0.1" "443"
check_tls "SMTP STARTTLS"     "127.0.0.1" "25"  "-starttls smtp"
check_tls "Submission 587"    "127.0.0.1" "587" "-starttls smtp"
check_tls "SMTPS 465"         "127.0.0.1" "465"
check_tls "IMAP STARTTLS 143" "127.0.0.1" "143" "-starttls imap"
check_tls "IMAPS 993"         "127.0.0.1" "993"

echo ""
echo "=== 3. DNS Record Checks (${MAIL_DOMAIN}) ==="
if command -v dig >/dev/null 2>&1; then
    A_MAIL="$(dig +short A "${MAIL_HOSTNAME}" | head -n1)"
    [ -n "${A_MAIL}" ] && ok "A ${MAIL_HOSTNAME} -> ${A_MAIL}" || warn "A record missing for ${MAIL_HOSTNAME}"

    A_ADMIN="$(dig +short A "${ADMIN_HOSTNAME}" | head -n1)"
    [ -n "${A_ADMIN}" ] && ok "A ${ADMIN_HOSTNAME} -> ${A_ADMIN}" || warn "A record missing for ${ADMIN_HOSTNAME}"

    MX_REC="$(dig +short MX "${MAIL_DOMAIN}" | head -n1)"
    [ -n "${MX_REC}" ] && ok "MX ${MAIL_DOMAIN} -> ${MX_REC}" || warn "MX record missing for ${MAIL_DOMAIN}"

    SPF_REC="$(dig +short TXT "${MAIL_DOMAIN}" | grep -i 'v=spf1' || true)"
    [ -n "${SPF_REC}" ] && ok "SPF ${MAIL_DOMAIN} -> ${SPF_REC}" || warn "SPF TXT record missing for ${MAIL_DOMAIN}"

    DKIM_REC="$(dig +short TXT "${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN}" | grep -i 'v=DKIM1' || true)"
    [ -n "${DKIM_REC}" ] && ok "DKIM ${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN} present" || warn "DKIM TXT record missing at ${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN}"

    DMARC_REC="$(dig +short TXT "_dmarc.${MAIL_DOMAIN}" | grep -i 'v=DMARC1' || true)"
    [ -n "${DMARC_REC}" ] && ok "DMARC _dmarc.${MAIL_DOMAIN} -> ${DMARC_REC}" || warn "DMARC TXT record missing at _dmarc.${MAIL_DOMAIN}"

    if [ -n "${A_MAIL}" ]; then
        PTR_REC="$(dig +short -x "${A_MAIL}" | head -n1)"
        if [ "${PTR_REC}" = "${MAIL_HOSTNAME}." ]; then
            ok "PTR ${A_MAIL} -> ${PTR_REC}"
        else
            warn "PTR for ${A_MAIL} is '${PTR_REC:-<empty>}' (expected '${MAIL_HOSTNAME}.')"
        fi
    fi
else
    warn "'dig' not installed (sudo apt install -y dnsutils); skipping DNS checks"
fi

echo ""
echo "Summary: ${PASS} passed, ${WARN} warnings, ${FAIL} failed"
[ "${FAIL}" -eq 0 ]
