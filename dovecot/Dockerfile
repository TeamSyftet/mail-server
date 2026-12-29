FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    dovecot-core \
    dovecot-imapd \
    dovecot-pop3d \
    dovecot-lmtpd \
    dovecot-pgsql \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -g 5000 vmail && \
    useradd -g vmail -u 5000 vmail -d /var/mail/vmail -m -s /usr/sbin/nologin

COPY dovecot.conf /etc/dovecot/templates/dovecot.conf
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 24 110 143 993 995

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
