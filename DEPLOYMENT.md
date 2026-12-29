# Ubuntu VPS Deployment Guidelines

This guide covers deploying the mail server stack on a fresh Ubuntu VPS (22.04 / 24.04 LTS), including DNS, TLS certificates, DKIM signing, storage quotas, and admin/member management.

---

## 1. VPS Prerequisites & Firewall

1. **System requirements**:
   - Ubuntu 22.04 or 24.04 LTS with a static public IPv4 (and optional IPv6) address.
   - Verify outbound port **25** is not blocked by your VPS provider (many cloud providers block TCP 25 by default until you request unblocking).
   - Set the server hostname to your mail FQDN:
     ```bash
     sudo hostnamectl set-hostname mail.yourdomain.com
     ```

2. **Install Docker & Docker Compose**:
   ```bash
   sudo apt update && sudo apt install -y ca-certificates curl gnupg ufw
   curl -fsSL https://get.docker.com | sudo sh
   sudo usermod -aG docker $USER
   ```

3. **Configure UFW firewall**:
   ```bash
   sudo ufw allow 22/tcp     # SSH
   sudo ufw allow 80/tcp     # HTTP (Certbot + redirect)
   sudo ufw allow 443/tcp    # HTTPS (Roundcube + PostfixAdmin)
   sudo ufw allow 25/tcp     # SMTP (incoming/outgoing MTA)
   sudo ufw allow 587/tcp    # Submission (STARTTLS for mail clients)
   sudo ufw allow 465/tcp    # SMTPS (implicit TLS, optional)
   sudo ufw allow 143/tcp    # IMAP (STARTTLS)
   sudo ufw allow 993/tcp    # IMAPS
   sudo ufw enable
   ```

---

## 2. DNS Configuration

Configure the following records at your DNS provider (and PTR at your VPS provider) **before** requesting certificates or sending mail:

| Type | Host / Name | Value | Notes |
| --- | --- | --- | --- |
| **A** | `mail` | `<VPS_PUBLIC_IP>` | Points `mail.yourdomain.com` to your VPS |
| **MX** | `@` | `10 mail.yourdomain.com.` | Routes domain mail to your mail server |
| **PTR (rDNS)** | `<VPS_PUBLIC_IP>` | `mail.yourdomain.com` | **Critical**: Set in your VPS provider's control panel; must match `myhostname` in `postfix/main.cf` |
| **TXT (SPF)** | `@` | `v=spf1 mx a:mail.yourdomain.com -all` | Authorizes your server IP/MX to send for `@yourdomain.com` |
| **TXT (DKIM)** | `mail._domainkey` | `v=DKIM1; k=rsa; p=<PUBLIC_KEY_BASE64>` | Generated in Section 5 (`mail` is the selector) |
| **TXT (DMARC)** | `_dmarc` | `v=DMARC1; p=quarantine; rua=mailto:dmarc@yourdomain.com; fo=1` | Start with `p=none` or `p=quarantine`, then move to `p=reject` once verified |

---

## 3. Replace Placeholders & Secure Credentials

Before building or starting containers, replace all placeholder values across the repo:

1. **Domain & hostname**:
   - `nginx/nginx.conf`: replace `mail.example.com` with `mail.yourdomain.com`.
   - `postfix/main.cf`: update `myhostname = mail.yourdomain.com` and `mydomain = yourdomain.com`.
2. **Database password**:
   - Replace `mailserver123` with a strong random password (or `.env` substitution where supported) in:
     - `docker-compose.yml` (`POSTGRES_PASSWORD`, `POSTFIXADMIN_DB_PASSWORD`, `ROUNDCUBEMAIL_DB_PASSWORD`)
     - `dovecot/dovecot-sql.conf.ext`
     - `postfix/sql/virtual_aliases.cf`, `postfix/sql/virtual_domains.cf`, `postfix/sql/virtual_mailboxes.cf`

---

## 4. SSL / TLS Certificates (Let's Encrypt + Certbot)

`nginx/nginx.conf` is configured to serve `/.well-known/acme-challenge/` from `/var/www/certbot` and load certs from `/etc/letsencrypt/live/mail.yourdomain.com/`.

1. **Bootstrap HTTP-only Nginx first** (since `fullchain.pem` does not exist yet, Nginx will fail to start if the `443` server block is active before the first cert is issued). Temporarily comment out the `listen 443` server block in `nginx/nginx.conf`, start `nginx`, and run Certbot:
   ```bash
   mkdir -p certbot/conf certbot/www nginx/conf.d
   docker compose up -d nginx

   docker run --rm \
     -v "$(pwd)/certbot/conf:/etc/letsencrypt" \
     -v "$(pwd)/certbot/www:/var/www/certbot" \
     certbot/certbot certonly --webroot \
     -w /var/www/certbot \
     -d mail.yourdomain.com \
     --email admin@yourdomain.com \
     --agree-tos --no-eff-email
   ```
2. **Re-enable the `443` server block** in `nginx/nginx.conf` and reload Nginx:
   ```bash
   docker compose exec nginx nginx -s reload
   ```
3. **Mount certificates into Postfix and Dovecot** in `docker-compose.yml`:
   - Postfix:
     ```yaml
     - ./certbot/conf/live/mail.yourdomain.com/fullchain.pem:/etc/postfix/ssl/cert.pem:ro
     - ./certbot/conf/live/mail.yourdomain.com/privkey.pem:/etc/postfix/ssl/key.pem:ro
     ```
   - Dovecot:
     ```yaml
     - ./certbot/conf/live/mail.yourdomain.com/fullchain.pem:/etc/dovecot/private/dovecot.pem:ro
     - ./certbot/conf/live/mail.yourdomain.com/privkey.pem:/etc/dovecot/private/dovecot.key:ro
     ```
4. **Auto-renewal cron** (on the Ubuntu host):
   ```cron
   0 3 * * * docker run --rm -v /path/to/mail-server/certbot/conf:/etc/letsencrypt -v /path/to/mail-server/certbot/www:/var/www/certbot certbot/certbot renew --quiet && docker compose -f /path/to/mail-server/docker-compose.yml exec -T nginx nginx -s reload && docker compose -f /path/to/mail-server/docker-compose.yml exec -T postfix postfix reload && docker compose -f /path/to/mail-server/docker-compose.yml exec -T dovecot dovecot reload
   ```

---

## 5. DKIM Signing (OpenDKIM)

DKIM is required by major providers (Gmail, Outlook) to avoid spam filtering.

1. **Generate a 2048-bit RSA DKIM keypair**:
   ```bash
   mkdir -p opendkim/keys/yourdomain.com
   openssl genrsa -out opendkim/keys/yourdomain.com/mail.private 2048
   openssl rsa -in opendkim/keys/yourdomain.com/mail.private -pubout -outform PEM -out opendkim/keys/yourdomain.com/mail.public
   chmod 600 opendkim/keys/yourdomain.com/mail.private
   ```
2. **Publish the DNS TXT record**:
   - Strip the `-----BEGIN PUBLIC KEY-----`, `-----END PUBLIC KEY-----`, and newlines from `mail.public`, and set `mail._domainkey.yourdomain.com` TXT to:
     ```
     v=DKIM1; k=rsa; p=<BASE64_PUBLIC_KEY>
     ```
3. **Add OpenDKIM service** (e.g., `instrumentisto/opendkim` or `linode/opendkim` or a custom container) listening on `inet:8891` on the Docker network, with:
   - `KeyTable`: `mail._domainkey.yourdomain.com yourdomain.com:mail:/etc/opendkim/keys/yourdomain.com/mail.private`
   - `SigningTable`: `*@yourdomain.com mail._domainkey.yourdomain.com`
   - `TrustedHosts`: `127.0.0.1`, `localhost`, `172.16.0.0/12`, `mail.yourdomain.com`
4. **Wire Postfix to OpenDKIM** in `postfix/main.cf`:
   ```ini
   milter_default_action = accept
   milter_protocol = 6
   smtpd_milters = inet:opendkim:8891
   non_smtpd_milters = inet:opendkim:8891
   ```

---

## 6. Required Fixes to Complete the Docker Stack

Before running `docker compose up -d`, complete these items missing from the current repo:

1. **Provide Dockerfiles / images**:
   - Add `postfix/Dockerfile` (Ubuntu/Alpine + `postfix`, `postfix-pgsql`, `ca-certificates`) and `postfix/master.cf` (enabling `submission` on port `587` with `smtpd_sasl_auth_enable=yes` and `smtpd_tls_security_level=encrypt`).
   - Add `dovecot/Dockerfile` (Ubuntu/Alpine + `dovecot-core`, `dovecot-imapd`, `dovecot-pop3d`, `dovecot-lmtpd`, `dovecot-pgsql`) or use an existing image.
   - Add `postfixadmin/Dockerfile` or use the official `postfixadmin:latest` image without a local `build:` block.
2. **Expose mail ports in `docker-compose.yml`**:
   - `postfix`: `25:25`, `587:587`, `465:465`
   - `dovecot`: `143:143`, `993:993`
3. **Share Postfix–Dovecot UNIX sockets**:
   - Add a shared volume (e.g., `postfix_private:/var/spool/postfix/private`) to both `postfix` and `dovecot` in `docker-compose.yml`.
   - In `dovecot/dovecot.conf`:
     - Add `lmtp` to `protocols = imap pop3 lmtp`.
     - Add `service lmtp` with `unix_listener /var/spool/postfix/private/dovecot-lmtp` (`mode = 0660`, `user = postfix`, `group = postfix`).
   - Mount `./dovecot/dovecot-sql.conf.ext:/etc/dovecot/dovecot-sql.conf.ext:ro` into the `dovecot` service.
4. **Enable per-member storage quotas**:
   - `postgres/init.sql` already stores `mailbox.quota` (in bytes or MB depending on PostfixAdmin config).
   - In `dovecot/dovecot.conf`, enable the quota plugin (`mail_plugins = $mail_plugins quota` globally, and `imap_quota` under `protocol imap`) and configure `plugin { quota = maildir:User quota }`.
   - Update `user_query` in `dovecot/dovecot-sql.conf.ext` to return the quota rule:
     ```ini
     user_query = SELECT '/var/mail/vmail/%d/%n' as home, 'maildir:/var/mail/vmail/%d/%n' as mail, 5000 as uid, 5000 as gid, concat('*:bytes=', quota) AS quota_rule FROM mailbox WHERE username = '%u' AND active = true
     ```
     *(If `mailbox.quota` is stored in MB by PostfixAdmin, use `*:storage=' || quota || 'M'` or `concat('*:storage=', quota, 'M')` instead of `bytes=`.)*
5. **Harden TLS in `postfix/main.cf`**:
   ```ini
   smtpd_tls_protocols = !SSLv2, !SSLv3, !TLSv1, !TLSv1.1
   smtpd_tls_mandatory_protocols = !SSLv2, !SSLv3, !TLSv1, !TLSv1.1
   ```

---

## 7. Admin Setup, Member Mailboxes & Storage Allocation

1. **Start the stack**:
   ```bash
   docker compose up -d --build
   ```
2. **Create superadmin & domain**:
   - Access PostfixAdmin at `https://mail.yourdomain.com/admin` (or run `/admin/setup.php` to generate the setup password hash and create the first `superadmin` in the `admin` table).
   - Log in as admin and add your domain (`yourdomain.com`) under **Domain List -> New Domain**.
3. **Add members & allocate storage**:
   - In PostfixAdmin, go to **Virtual List -> Add Mailbox**.
   - Enter the member's local part (e.g., `alice`), password (hashed with `SHA512-CRYPT` to match `dovecot-sql.conf.ext`), and **Quota** (storage allocation).
   - Note: `nginx/nginx.conf` proxies `/admin` directly to `http://postfixadmin:80`; if assets or redirects point to `/`, add a rewrite or serve PostfixAdmin on a separate subdomain (e.g., `admin.yourdomain.com`).
4. **Member webmail login**:
   - Members log in at `https://mail.yourdomain.com/` (Roundcube) using their full email address (`alice@yourdomain.com`) and password.

---

## 8. Verification Checklist

Run these checks after deployment:

- **DNS & rDNS**:
  ```bash
  dig +short MX yourdomain.com
  dig +short TXT yourdomain.com
  dig +short TXT mail._domainkey.yourdomain.com
  dig +short TXT _dmarc.yourdomain.com
  dig +short -x <VPS_PUBLIC_IP>
  ```
- **SMTP / STARTTLS & Auth**:
  ```bash
  openssl s_client -starttls smtp -connect mail.yourdomain.com:587
  ```
- **IMAPS**:
  ```bash
  openssl s_client -connect mail.yourdomain.com:993
  ```
- **Deliverability**:
  - Send a test email from Roundcube to a Gmail/Outlook account or [mail-tester.com](https://www.mail-tester.com) and inspect the message headers (`Authentication-Results`) to confirm **SPF=pass**, **DKIM=pass**, and **DMARC=pass**.
- **Backup**:
  - Back up the `postgres_data` and `maildata` Docker volumes plus `opendkim/keys` and `certbot/conf` regularly.
