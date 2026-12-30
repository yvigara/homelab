# Image for kubernetes/apps/ai/beads-mcp: the official beads-mcp server, which
# only speaks stdio, served over streamable HTTP by mcp-proxy, plus the bd CLI
# and git that it shells out to. Published to ghcr.io/yvigara/beads-mcp by
# .github/workflows/beads-mcp-image.yaml, tagged with BEADS_MCP_VERSION.
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS bd
# A newer bd may migrate the database schema on start (BD_ALLOW_REMOTE_MIGRATE
# in the HelmRelease), which cannot be undone.
# renovate: datasource=github-releases depName=gastownhall/beads extractVersion=^v(?<version>.+)$
ARG BEADS_VERSION=1.5.1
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

FROM python:3.13-slim-bookworm@sha256:e7eb637a371cde6969075753238611dfda78dc9eeea4b5790708ebf4f1addee7
# renovate: datasource=pypi depName=beads-mcp
ARG BEADS_MCP_VERSION=1.5.0
# renovate: datasource=pypi depName=mcp-proxy
ARG MCP_PROXY_VERSION=0.15.4

# One virtualenv each: they require incompatible major versions of `mcp`.
RUN apt-get update \
 && apt-get install -y --no-install-recommends git ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && python -m venv /opt/beads-mcp \
 && /opt/beads-mcp/bin/pip install --no-cache-dir "beads-mcp==${BEADS_MCP_VERSION}" \
 && python -m venv /opt/mcp-proxy \
 && /opt/mcp-proxy/bin/pip install --no-cache-dir "mcp-proxy==${MCP_PROXY_VERSION}" \
 && ln -s /opt/beads-mcp/bin/beads-mcp /opt/mcp-proxy/bin/mcp-proxy /usr/local/bin/ \
 && groupadd --gid 1000 bd \
 && useradd --uid 1000 --gid 1000 --create-home --shell /bin/sh bd
COPY --from=bd /tmp/bd/bd /usr/local/bin/bd
USER 1000:1000
WORKDIR /home/bd
EXPOSE 8080
LABEL org.opencontainers.image.source="https://github.com/yvigara/homelab"
