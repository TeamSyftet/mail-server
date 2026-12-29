#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

if [ ! -f .env ]; then
    echo "ERROR: .env not found. Run ./scripts/bootstrap.sh and configure .env first." >&2
    exit 1
fi

set -a
# shellcheck disable=SC1091
source .env
set +a

if [ "${MAIL_DOMAIN:-example.com}" = "example.com" ]; then
    echo "ERROR: MAIL_DOMAIN is still set to example.com in .env. Set your real domain before requesting Let's Encrypt certificates." >&2
    exit 1
fi

CERT_DIR="${ROOT_DIR}/certbot/conf/live/${MAIL_HOSTNAME}"
BACKUP_DIR="${ROOT_DIR}/certbot/conf/.self-signed-backup-${MAIL_HOSTNAME}"

# Ensure Nginx is running to serve /.well-known/acme-challenge/ on port 80
docker compose up -d nginx

# Move temporary self-signed cert out of the way so Certbot creates clean live/ symlinks
rm -rf "${BACKUP_DIR}"
if [ -f "${CERT_DIR}/.self-signed" ]; then
    mv "${CERT_DIR}" "${BACKUP_DIR}"
fi

CERTBOT_DOMAINS=(-d "${MAIL_HOSTNAME}")
if [ -n "${ADMIN_HOSTNAME:-}" ] && [ "${ADMIN_HOSTNAME}" != "${MAIL_HOSTNAME}" ]; then
    CERTBOT_DOMAINS+=(-d "${ADMIN_HOSTNAME}")
fi

if docker run --rm \
    -v "${ROOT_DIR}/certbot/conf:/etc/letsencrypt" \
    -v "${ROOT_DIR}/certbot/www:/var/www/certbot" \
    certbot/certbot certonly --webroot \
    -w /var/www/certbot \
    --cert-name "${MAIL_HOSTNAME}" \
    "${CERTBOT_DOMAINS[@]}" \
    --email "${LETSENCRYPT_EMAIL}" \
    --agree-tos --no-eff-email --non-interactive; then
    rm -rf "${BACKUP_DIR}"
    echo "[letsencrypt] Certificate obtained successfully. Reloading services..."
    docker compose exec -T nginx nginx -s reload
    docker compose exec -T postfix postfix reload || docker compose restart postfix
    docker compose exec -T dovecot doveadm reload || docker compose restart dovecot
    echo "[letsencrypt] All services reloaded with Let's Encrypt TLS certificate."
else
    echo "ERROR: Certbot failed. Restoring previous self-signed certificate so services stay online." >&2
    if [ -d "${BACKUP_DIR}" ] && [ ! -e "${CERT_DIR}" ]; then
        mv "${BACKUP_DIR}" "${CERT_DIR}"
    fi
    exit 1
fi
