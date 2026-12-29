#!/usr/bin/env bash
set -euo pipefail

MAIL_DOMAIN="${MAIL_DOMAIN:-example.com}"
MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.${MAIL_DOMAIN}}"
POSTGRES_HOST="${POSTGRES_HOST:-postgres}"
POSTGRES_DB="${POSTGRES_DB:-mailserver}"
POSTGRES_USER="${POSTGRES_USER:-mailserver}"
POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-mailserver123}"
MAX_MESSAGE_SIZE_MB="${MAX_MESSAGE_SIZE_MB:-25}"
MESSAGE_SIZE_BYTES=$(( MAX_MESSAGE_SIZE_MB * 1048576 ))

cp /etc/postfix/templates/main.cf /etc/postfix/main.cf
cp /etc/postfix/templates/master.cf /etc/postfix/master.cf

mkdir -p /etc/postfix/sql /var/mail/vmail /var/spool/postfix/private
chown -R vmail:vmail /var/mail/vmail
chown postfix:root /var/spool/postfix/private
chmod 0700 /var/spool/postfix/private

cat > /etc/postfix/sql/virtual_domains.cf <<EOF
user = ${POSTGRES_USER}
password = ${POSTGRES_PASSWORD}
dbname = ${POSTGRES_DB}
hosts = ${POSTGRES_HOST}
query = SELECT domain FROM domain WHERE domain='%s' AND active = true
EOF

cat > /etc/postfix/sql/virtual_mailboxes.cf <<EOF
user = ${POSTGRES_USER}
password = ${POSTGRES_PASSWORD}
dbname = ${POSTGRES_DB}
hosts = ${POSTGRES_HOST}
query = SELECT maildir FROM mailbox WHERE username='%s' AND active = true
EOF

cat > /etc/postfix/sql/virtual_aliases.cf <<EOF
user = ${POSTGRES_USER}
password = ${POSTGRES_PASSWORD}
dbname = ${POSTGRES_DB}
hosts = ${POSTGRES_HOST}
query = SELECT goto FROM alias WHERE address='%s' AND active = true
EOF

chmod 0640 /etc/postfix/sql/*.cf
chown root:postfix /etc/postfix/sql/*.cf

postconf -e "myhostname = ${MAIL_HOSTNAME}"
postconf -e "mydomain = ${MAIL_DOMAIN}"
postconf -e "message_size_limit = ${MESSAGE_SIZE_BYTES}"
postconf -e "smtpd_tls_cert_file = /etc/letsencrypt/live/${MAIL_HOSTNAME}/fullchain.pem"
postconf -e "smtpd_tls_key_file = /etc/letsencrypt/live/${MAIL_HOSTNAME}/privkey.pem"

if [ -n "${OPENDKIM_HOST:-opendkim}" ]; then
    postconf -e "smtpd_milters = inet:${OPENDKIM_HOST:-opendkim}:${OPENDKIM_PORT:-8891}"
    postconf -e "non_smtpd_milters = inet:${OPENDKIM_HOST:-opendkim}:${OPENDKIM_PORT:-8891}"
fi

newaliases || true

exec postfix start-fg
