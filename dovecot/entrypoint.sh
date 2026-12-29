#!/usr/bin/env bash
set -euo pipefail

MAIL_DOMAIN="${MAIL_DOMAIN:-example.com}"
MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.${MAIL_DOMAIN}}"
POSTGRES_HOST="${POSTGRES_HOST:-postgres}"
POSTGRES_DB="${POSTGRES_DB:-mailserver}"
POSTGRES_USER="${POSTGRES_USER:-mailserver}"
POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-mailserver123}"

mkdir -p /var/mail/vmail /var/spool/postfix/private /run/dovecot
chown -R vmail:vmail /var/mail/vmail

sed \
  -e "s|mail\.example\.com|${MAIL_HOSTNAME}|g" \
  /etc/dovecot/templates/dovecot.conf > /etc/dovecot/dovecot.conf

cat > /etc/dovecot/dovecot-sql.conf.ext <<EOF
driver = pgsql
connect = host=${POSTGRES_HOST} dbname=${POSTGRES_DB} user=${POSTGRES_USER} password=${POSTGRES_PASSWORD}

default_pass_scheme = SHA512-CRYPT

password_query = SELECT username AS user, password, '/var/mail/vmail/%d/%n' AS userdb_home, 'maildir:/var/mail/vmail/%d/%n/Maildir' AS userdb_mail, 5000 AS userdb_uid, 5000 AS userdb_gid, CASE WHEN quota > 0 THEN concat('*:bytes=', quota) ELSE '*:bytes=0' END AS userdb_quota_rule FROM mailbox WHERE username = '%u' AND active = true

user_query = SELECT '/var/mail/vmail/%d/%n' AS home, 'maildir:/var/mail/vmail/%d/%n/Maildir' AS mail, 5000 AS uid, 5000 AS gid, CASE WHEN quota > 0 THEN concat('*:bytes=', quota) ELSE '*:bytes=0' END AS quota_rule FROM mailbox WHERE username = '%u' AND active = true

iterate_query = SELECT username AS user FROM mailbox WHERE active = true
EOF

chmod 0600 /etc/dovecot/dovecot-sql.conf.ext
chown root:root /etc/dovecot/dovecot-sql.conf.ext

exec dovecot -F
