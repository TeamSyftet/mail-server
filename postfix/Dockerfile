FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    postfix \
    postfix-pgsql \
    ca-certificates \
    libsasl2-modules \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -g 5000 vmail && \
    useradd -g vmail -u 5000 vmail -d /var/mail/vmail -m -s /usr/sbin/nologin

COPY main.cf /etc/postfix/templates/main.cf
COPY master.cf /etc/postfix/templates/master.cf
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 25 465 587

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
