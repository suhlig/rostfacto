# Build stage: compile with the checked-in sqlx offline query cache (.sqlx),
# so no database is needed. Askama templates and the static assets are
# compiled into the binary.
# Base images are pinned by digest so a rebuilt image is reproducible and a
# compromised tag cannot change what ships. The builder base tracks the
# toolchain pinned in rust-toolchain.toml; bump both together.
FROM rust:1.100.1-slim-trixie@sha256:391b75c3f92c9be38199a8c5b93a4e05394f1b33e288aac99f327706f918a578 AS builder

WORKDIR /app
ENV SQLX_OFFLINE=true

# Install sqlx-cli so a later stage can run migrations. Pinned to the exact
# version and cached before the source copy so the tool layer stays stable
# across routine code changes.
RUN cargo install sqlx-cli --version 0.9.0 --no-default-features --features rustls,postgres

COPY Cargo.toml Cargo.lock ./
COPY .sqlx .sqlx
COPY templates templates
# Embedded at compile time by rust-embed (see src/assets.rs).
COPY static static
COPY src src

RUN cargo build --release

# Migration stage: a small image that runs `sqlx migrate run` against a database.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS migrator

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /usr/local/cargo/bin/sqlx /usr/local/bin/sqlx
COPY migrations /app/migrations

WORKDIR /app
ENTRYPOINT ["sqlx"]
CMD ["migrate", "run"]

# Runtime stage: just the binary and CA roots (for the GitHub API).
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

LABEL org.opencontainers.image.source="https://github.com/suhlig/rostfacto" \
      org.opencontainers.image.description="Team retrospectives, inspired by Postfacto" \
      org.opencontainers.image.licenses="AGPL-3.0-only"

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --user-group rostfacto

WORKDIR /app

COPY --from=builder /app/target/release/rostfacto /usr/local/bin/rostfacto

USER rostfacto
EXPOSE 3000

# Requires DATABASE_URL; run `sqlx migrate run` against the database separately.
ENTRYPOINT ["/usr/local/bin/rostfacto"]
