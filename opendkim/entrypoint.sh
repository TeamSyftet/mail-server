#!/usr/bin/env bash
set -euo pipefail

MAIL_DOMAIN="${MAIL_DOMAIN:-example.com}"
MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.${MAIL_DOMAIN}}"
DKIM_SELECTOR="${DKIM_SELECTOR:-mail}"

SRC_KEY="/etc/opendkim/keys/${MAIL_DOMAIN}/${DKIM_SELECTOR}.private"
RUN_KEY_DIR="/run/opendkim/keys/${MAIL_DOMAIN}"
RUN_KEY="${RUN_KEY_DIR}/${DKIM_SELECTOR}.private"

mkdir -p /etc/opendkim "${RUN_KEY_DIR}"
cp /etc/opendkim/templates/opendkim.conf /etc/opendkim/opendkim.conf

if [ -f "${SRC_KEY}" ]; then
    cp "${SRC_KEY}" "${RUN_KEY}"
else
    echo "WARNING: ${SRC_KEY} not found; generating ephemeral DKIM key in ${RUN_KEY}. Run ./scripts/bootstrap.sh on host for persistent keys." >&2
    openssl genrsa -out "${RUN_KEY}" 2048 2>/dev/null
fi

cat > /etc/opendkim/KeyTable <<EOF
${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN} ${MAIL_DOMAIN}:${DKIM_SELECTOR}:${RUN_KEY}
EOF

cat > /etc/opendkim/SigningTable <<EOF
*@${MAIL_DOMAIN} ${DKIM_SELECTOR}._domainkey.${MAIL_DOMAIN}
EOF

cat > /etc/opendkim/TrustedHosts <<EOF
127.0.0.1
::1
localhost
10.0.0.0/8
172.16.0.0/12
192.168.0.0/16
${MAIL_HOSTNAME}
.${MAIL_DOMAIN}
EOF

chown -R opendkim:opendkim /run/opendkim /etc/opendkim/KeyTable /etc/opendkim/SigningTable /etc/opendkim/TrustedHosts
chmod 0600 "${RUN_KEY}"

exec opendkim -f -x /etc/opendkim/opendkim.conf
