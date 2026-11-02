FROM alpine:3.20

RUN apk add --no-cache \
    bash \
    curl \
    gzip \
    openssl \
    postgresql16-client \
    mysql-client \
    python3 \
    tzdata

WORKDIR /opt/pg-backup-kit
COPY bin/ ./bin/
COPY src/ ./src/
RUN chmod +x /opt/pg-backup-kit/bin/*.sh

ENV BACKUP_DIR=/backups
VOLUME ["/backups"]

ENTRYPOINT ["/opt/pg-backup-kit/bin/db-backup.sh"]
