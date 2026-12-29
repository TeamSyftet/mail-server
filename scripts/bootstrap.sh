#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

if [ ! -f .env ]; then
    cp .env.example .env
    DB_PASS="$(openssl rand -hex 16)"
    SETUP_PASS="$(openssl rand -hex 12)"
    sed -i "s|CHANGE_ME_STRONG_DB_PASSWORD|${DB_PASS}|g" .env
    sed -i "s|CHANGE_ME_STRONG_SETUP_PASSWORD|${SETUP_PASS}|g" .env
    echo "[bootstrap] Created .env with generated database and PostfixAdmin setup passwords."
    echo "[bootstrap] Edit .env to set MAIL_DOMAIN, MAIL_HOSTNAME, ADMIN_HOSTNAME, and LETSENCRYPT_EMAIL, then re-run ./scripts/bootstrap.sh."
fi

set -a
# shellcheck disable=SC1091
source .env
set +a

MAIL_DOMAIN="${MAIL_DOMAIN:-example.com}"
MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.${MAIL_DOMAIN}}"
ADMIN_HOSTNAME="${ADMIN_HOSTNAME:-admin.${MAIL_DOMAIN}}"
DKIM_SELECTOR="${DKIM_SELECTOR:-mail}"

# 1. Bootstrap self-signed TLS cert if Let's Encrypt cert does not exist yet
CERT_DIR="${ROOT_DIR}/certbot/conf/live/${MAIL_HOSTNAME}"
mkdir -p "${ROOT_DIR}/certbot/www"

if [ ! -f "${CERT_DIR}/fullchain.pem" ] || [ ! -f "${CERT_DIR}/privkey.pem" ]; then
    mkdir -p "${CERT_DIR}"
    openssl req -x509 -nodes -newkey rsa:2048 -days 30 \
        -keyout "${CERT_DIR}/privkey.pem" \
        -out "${CERT_DIR}/fullchain.pem" \
        -subj "/CN=${MAIL_HOSTNAME}" \
        -addext "subjectAltName=DNS:${MAIL_HOSTNAME},DNS:${ADMIN_HOSTNAME}" \
        2>/dev/null
    touch "${CERT_DIR}/.self-signed"
    echo "[bootstrap] Generated temporary self-signed TLS certificate for ${MAIL_HOSTNAME} and ${ADMIN_HOSTNAME}."
else
    echo "[bootstrap] Existing TLS certificate found at ${CERT_DIR}."
fi

# 2. Generate 2048-bit RSA DKIM keypair if not present
DKIM_DIR="${ROOT_DIR}/opendkim/keys/${MAIL_DOMAIN}"
PRIVATE_KEY="${DKIM_DIR}/${DKIM_SELECTOR}.private"
PUBLIC_KEY="${DKIM_DIR}/${DKIM_SELECTOR}.public"
DNS_RECORD_FILE="${DKIM_DIR}/${DKIM_SELECTOR}.dns.txt"

mkdir -p "${DKIM_DIR}"

if [ ! -f "${PRIVATE_KEY}" ]; then
    openssl genrsa -out "${PRIVATE_KEY}" 2048 2>/dev/null
    openssl rsa -in "${PRIVATE_KEY}" -pubout -outform PEM -out "${PUBLIC_KEY}" 2>/dev/null
    chmod 0600 "${PRIVATE_KEY}"
    echo "[bootstrap] Generated 2048-bit DKIM keypair for ${MAIL_DOMAIN} (selector: ${DKIM_SELECTOR})."
else
    echo "[bootstrap] Existing DKIM private key found at ${PRIVATE_KEY}."
fi

PUB_B64="$(grep -v '^-----' "${PUBLIC_KEY}" | tr -d '\r\n')"
cat > "${DNS_RECORD_FILE}" <<EOF
${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN}. IN TXT "v=DKIM1; k=rsa; p=${PUB_B64}"
EOF

cat <<EOF

========================================================================
REQUIRED DNS RECORDS FOR ${MAIL_DOMAIN}
========================================================================
A      ${MAIL_HOSTNAME}                  -> <YOUR_VPS_IPV4>
A      ${ADMIN_HOSTNAME}                 -> <YOUR_VPS_IPV4>
MX     ${MAIL_DOMAIN}                    -> 10 ${MAIL_HOSTNAME}.
PTR    <YOUR_VPS_IPV4> (in VPS panel)    -> ${MAIL_HOSTNAME}
TXT    ${MAIL_DOMAIN}                    -> v=spf1 mx a:${MAIL_HOSTNAME} -all
TXT    _dmarc.${MAIL_DOMAIN}             -> v=DMARC1; p=quarantine; rua=mailto:postmaster@${MAIL_DOMAIN}; fo=1
TXT    ${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN} ->
v=DKIM1; k=rsa; p=${PUB_B64}
========================================================================
Saved DKIM record to: ${DNS_RECORD_FILE}

Next steps:
  1. Start stack:        docker compose up -d --build
  2. Issue real TLS:     ./scripts/obtain-letsencrypt.sh
  3. Admin setup UI:     https://${ADMIN_HOSTNAME}/setup.php
  4. Member webmail UI:  https://${MAIL_HOSTNAME}/
  5. Run checks:         ./scripts/verify.sh
EOF
