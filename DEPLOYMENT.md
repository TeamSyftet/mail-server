# Ubuntu VPS Deployment Guidelines

This guide walks through deploying and testing the mail server stack on an Ubuntu VPS (22.04 / 24.04 LTS), covering firewall setup, DNS (A, MX, PTR, SPF, DKIM, DMARC), Let's Encrypt TLS certificates, admin/member mailbox provisioning with storage quotas, and live deliverability checks.

---

## 1. Infrastructure Requirements, Prerequisites & Firewall

### Minimum vs. Recommended VPS / Cloud Specs

The stack runs 7 lightweight containers (`postgres`, `postfix`, `dovecot`, `opendkim`, `postfixadmin`, `roundcube`, `nginx`) with no heavy JVM or bundled antivirus daemon. Size your VPS based on active users and total mailbox quota allocation:

| Resource | Minimum (Testing / 1–10 Mailboxes) | Recommended (Production / 10–100 Mailboxes) | Scale / Future Add-ons (100+ Mailboxes or Rspamd/ClamAV) |
| --- | --- | --- | --- |
| **CPU** | 1 vCPU (`amd64` or `arm64`) | 2 vCPU | 4+ vCPU |
| **RAM** | 1 GB RAM (+ 1–2 GB swap for `docker build` & PHP workers) | 2–4 GB RAM | 8+ GB RAM |
| **Disk (NVMe / SSD)** | 20 GB base + sum of member quotas | 50+ GB NVMe/SSD (or expandable block volume) + 25% headroom over total quotas | Dedicated expandable SSD volume + automated snapshots / S3 backups |
| **OS** | Ubuntu 22.04 LTS or 24.04 LTS | Ubuntu 24.04 LTS | Ubuntu 24.04 LTS |
| **Network** | 1 static public IPv4, 100 Mbps+ | 1 clean static public IPv4 (optional static IPv6 with matching PTR), 1 Gbps | Dedicated clean IPv4/IPv6 + off-host backup network |

### Mandatory Cloud / VPS Provider Capabilities

Not every cloud instance can run an outbound mail server. Confirm your provider supports all four items before provisioning:

1. **Unblocked TCP Port 25 (Inbound & Outbound)**: Many providers (AWS, GCP, Azure, DigitalOcean, Hetzner, Vultr, Linode) block outbound TCP `25` on new accounts or basic tiers until requested via support or account verification.
2. **Custom Reverse DNS (PTR Record)**: You must be able to set the PTR record of the VPS public IPv4 (and IPv6, if used) to `mail.yourdomain.com` in the provider's control panel.
3. **Dedicated Static Public IPv4**: Shared NAT / CGNAT or dynamic IPs cannot reliably send or receive email.
4. **Clean IP Reputation**: Immediately after provisioning a VPS, check its IPv4 against major DNSBLs (e.g., Spamhaus, Barracuda, Spamcop via `mxtoolbox.com/blacklists.aspx`). If a recycled cloud IP is already blacklisted, destroy and recreate the instance to obtain a clean IP before configuring DNS.

### Host Setup & Firewall

1. **Verify outbound port 25 is open**:
   - Many cloud providers block outbound TCP `25` by default to prevent spam. Test from your VPS before proceeding:

     ```bash
     sudo apt update && sudo apt install -y netcat-openbsd dnsutils ca-certificates curl ufw openssl
     nc -zv -w 5 gmail-smtp-in.l.google.com 25
     ```

   - If this times out, open a support ticket with your VPS provider to unblock outbound TCP `25`.

2. **Set the VPS system hostname** to match your mail FQDN:

   ```bash
   sudo hostnamectl set-hostname mail.yourdomain.com
   ```

3. **Install Docker & Docker Compose**:

   ```bash
   curl -fsSL https://get.docker.com | sudo sh
   sudo usermod -aG docker "$USER"
   newgrp docker
   ```

4. **Configure UFW firewall**:

   ```bash
   sudo ufw allow 22/tcp     # SSH
   sudo ufw allow 80/tcp     # HTTP (Certbot ACME + HTTPS redirect)
   sudo ufw allow 443/tcp    # HTTPS (Roundcube + PostfixAdmin)
   sudo ufw allow 25/tcp     # SMTP (MTA-to-MTA delivery)
   sudo ufw allow 465/tcp    # SMTPS (implicit TLS submission)
   sudo ufw allow 587/tcp    # Submission (STARTTLS for mail clients)
   sudo ufw allow 143/tcp    # IMAP (STARTTLS)
   sudo ufw allow 993/tcp    # IMAPS (implicit TLS)
   sudo ufw enable
   ```

---

## 2. Bootstrap Environment, DKIM Keys & Initial Certs

1. **Clone the repository on your VPS**:

   ```bash
   git clone git@github.com:TeamSyftet/mail-server.git
   cd mail-server
   ```

2. **Create `.env` and configure your domain**:

   ```bash
   ./scripts/bootstrap.sh
   nano .env
   ```

   Set:
   - `MAIL_DOMAIN=yourdomain.com`
   - `MAIL_HOSTNAME=mail.yourdomain.com`
   - `ADMIN_HOSTNAME=admin.yourdomain.com`
   - `LETSENCRYPT_EMAIL=postmaster@yourdomain.com`
   *(Note: `POSTGRES_PASSWORD` and `POSTFIXADMIN_SETUP_PASSWORD` are automatically populated with strong random secrets on first run.)*

3. **Re-run `./scripts/bootstrap.sh` for your configured domain**:

   ```bash
   ./scripts/bootstrap.sh
   ```

   This generates:
   - A temporary self-signed TLS certificate in `certbot/conf/live/<MAIL_HOSTNAME>/` so all services can start immediately.
   - A 2048-bit RSA DKIM keypair in `opendkim/keys/<MAIL_DOMAIN>/<DKIM_SELECTOR>.private` and prints the exact DNS records to publish.

---

## 3. DNS & Reverse DNS (PTR) Configuration

Publish every record printed by `./scripts/bootstrap.sh` before requesting Let's Encrypt certificates or testing external mail delivery:

| Type | Host / Name | Value | Notes |
| --- | --- | --- | --- |
| **A** | `mail` | `<VPS_PUBLIC_IPV4>` | Points `mail.yourdomain.com` to your VPS |
| **A** | `admin` | `<VPS_PUBLIC_IPV4>` | Points `admin.yourdomain.com` (PostfixAdmin UI) to your VPS |
| **MX** | `@` | `10 mail.yourdomain.com.` | Routes `@yourdomain.com` inbound email to your mail server |
| **PTR (rDNS)** | `<VPS_PUBLIC_IPV4>` | `mail.yourdomain.com` | **Critical**: Set in your VPS provider's networking panel; must match `MAIL_HOSTNAME` |
| **TXT (SPF)** | `@` | `v=spf1 mx a:mail.yourdomain.com -all` | Authorizes your server IP/MX to send mail for `@yourdomain.com` |
| **TXT (DKIM)** | `mail._domainkey` | `v=DKIM1; k=rsa; p=<BASE64_KEY>` | Copy exact value from `opendkim/keys/yourdomain.com/mail.dns.txt` |
| **TXT (DMARC)** | `_dmarc` | `v=DMARC1; p=quarantine; rua=mailto:postmaster@yourdomain.com; fo=1` | Start with `p=quarantine` (or `p=none`), tighten to `p=reject` once verified |

> **Tip**: Some DNS providers limit single TXT string chunks to 255 characters and automatically split long 2048-bit DKIM values; others require pasting the unquoted `v=DKIM1; k=rsa; p=...` string into the Value box. Verify propagation with `dig +short TXT mail._domainkey.yourdomain.com`.

---

## 4. Build Stack & Issue Let's Encrypt TLS Certificates

1. **Build and launch all containers**:

   ```bash
   docker compose up -d --build
   docker compose ps
   ```

2. **Obtain production Let's Encrypt certificates** (once `A` records for `MAIL_HOSTNAME` and `ADMIN_HOSTNAME` resolve to your VPS IP):

   ```bash
   ./scripts/obtain-letsencrypt.sh
   ```

   This obtains a multi-SAN certificate covering both `MAIL_HOSTNAME` and `ADMIN_HOSTNAME`, replaces the temporary bootstrap cert, and reloads `nginx`, `postfix`, and `dovecot` with zero downtime.

3. **Configure automatic certificate renewal** (add via `sudo crontab -e`):

   ```cron
   15 3 * * * cd /path/to/mail-server && docker run --rm -v "$(pwd)/certbot/conf:/etc/letsencrypt" -v "$(pwd)/certbot/www:/var/www/certbot" certbot/certbot renew --quiet && docker compose exec -T nginx nginx -s reload && docker compose exec -T postfix postfix reload && docker compose exec -T dovecot doveadm reload
   ```

---

## 5. Admin Setup, Member Mailboxes & Storage Allocation

1. **Create the Superadmin account**:
   - Retrieve `POSTFIXADMIN_SETUP_PASSWORD` from `.env`:

     ```bash
     grep POSTFIXADMIN_SETUP_PASSWORD .env
     ```

   - Open `https://admin.yourdomain.com/setup.php` in your browser.
   - Scroll to **Add Admin**, enter the setup password from `.env`, your admin email (e.g., `admin@yourdomain.com`), and a strong admin password, then submit.

2. **Add your mail domain**:
   - Log in at `https://admin.yourdomain.com/login.php`.
   - Go to **Domain List -> New Domain**.
   - Enter `yourdomain.com`, configure maximum mailboxes/quota limits if desired, and click **Add Domain**.

3. **Create member mailboxes & allocate storage**:
   - Go to **Virtual List -> Add Mailbox**.
   - Set:
     - **Username**: e.g., `alice` (`@yourdomain.com`)
     - **Password**: hashed automatically with `SHA512-CRYPT` (`php_crypt:SHA512`)
     - **Name**: `Alice`
     - **Quota**: e.g., `1024` (MB). PostfixAdmin stores bytes (`quota * 1048576`) in PostgreSQL, and Dovecot enforces the quota on both IMAP and incoming LMTP delivery (`0` = unlimited).

4. **Log in to Roundcube Webmail**:
   - Open `https://mail.yourdomain.com/`.
   - Sign in with `alice@yourdomain.com` and her password.
   - Confirm the storage quota indicator appears in the bottom-left corner of Roundcube and standard folders (`Inbox`, `Drafts`, `Sent`, `Junk`, `Trash`) are subscribed.

---

## 6. Verification & End-to-End Testing

1. **Run the automated verification script**:

   ```bash
   ./scripts/verify.sh
   ```

   Confirm all 7 containers, 6 TLS listeners (`443`, `25`, `587`, `465`, `143`, `993`), and DNS records pass.

2. **Test outbound deliverability (SPF + DKIM + DMARC)**:
   - Open [mail-tester.com](https://www.mail-tester.com), copy the temporary test recipient address, and send an email to it from Roundcube.
   - Also send a test email to a personal Gmail or Outlook account and click **Show original** / **View message source** to confirm:
     - `spf=pass`
     - `dkim=pass header.d=yourdomain.com header.s=mail`
     - `dmarc=pass`

3. **Test inbound delivery & external mail clients**:
   - Reply from Gmail/Outlook back to `alice@yourdomain.com` and verify instant arrival in Roundcube.
   - Optionally connect Thunderbird / Apple Mail / mobile mail client:
     - **IMAP**: `mail.yourdomain.com`, port `993` (SSL/TLS) or `143` (STARTTLS), username = full email address.
     - **SMTP**: `mail.yourdomain.com`, port `587` (STARTTLS) or `465` (SSL/TLS), normal password authentication.

---

## 7. Backups & Troubleshooting

- **Inspect live mail logs**:

  ```bash
  docker compose logs -f postfix dovecot opendkim
  ```

- **Inspect Postfix mail queue**:

  ```bash
  docker compose exec postfix mailq
  ```

- **Back up persistent data**:
  Back up `.env`, `opendkim/keys/`, `certbot/conf/`, a `pg_dumpall` from `postgres`, and the `maildata` Docker volume (`/var/mail/vmail`).
