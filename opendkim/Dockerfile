FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    opendkim \
    opendkim-tools \
    openssl \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY opendkim.conf /etc/opendkim/templates/opendkim.conf
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 8891

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
