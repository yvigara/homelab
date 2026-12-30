# bd-serve sidecar image for kubernetes/apps/ai/beads-mcp.
#
# The upstream ghcr.io/nickytonline/beads-mcp image ships bd but not git, and
# its `bd serve` exits without it. This image is bd plus git, and is used for
# the bd-serve container only.
#
# bd can be newer than the one in the beads-mcp image: that container only
# calls `bd serve` over HTTP. A newer bd may migrate the database schema on
# start (BD_ALLOW_REMOTE_MIGRATE in the HelmRelease), which cannot be undone.
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS bd
# renovate: datasource=github-releases depName=gastownhall/beads extractVersion=^v(?<version>.+)$
ARG BEADS_VERSION=1.5.0
ARG TARGETARCH
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /tmp/bd
RUN set -eu; \
    name="beads_${BEADS_VERSION}_linux_${TARGETARCH}.tar.gz"; \
    base="https://github.com/gastownhall/beads/releases/download/v${BEADS_VERSION}"; \
    curl -fsSL -o "$name" "$base/$name"; \
    curl -fsSL -o checksums.txt "$base/checksums.txt"; \
    grep " ${name}\$" checksums.txt | sha256sum -c -; \
    tar -xzf "$name" bd

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c
RUN apt-get update \
 && apt-get install -y --no-install-recommends git ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd --gid 1000 bd \
 && useradd --uid 1000 --gid 1000 --create-home --shell /bin/sh bd \
 && mkdir -p /data/project \
 && chown -R bd:bd /data
COPY --from=bd /tmp/bd/bd /usr/local/bin/bd
USER 1000:1000
WORKDIR /data/project
LABEL org.opencontainers.image.source="https://github.com/yvigara/homelab"
