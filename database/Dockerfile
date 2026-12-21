# QuickBite database image: PostgreSQL 16 with the schema and seed data built in.
FROM postgres:16-alpine
LABEL org.opencontainers.image.title="quickbite-db" \
      org.opencontainers.image.description="PostgreSQL 16 with QuickBite schema and seed data"
# Scripts in this folder run once, the first time the data directory is empty.
COPY schema.sql /docker-entrypoint-initdb.d/01-schema.sql
EXPOSE 5432
# -h 127.0.0.1 makes the check pass only once the real server is up,
# not while the temporary init server (unix socket only) is running.
HEALTHCHECK --interval=5s --timeout=3s --retries=10 \
  CMD pg_isready -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" || exit 1
