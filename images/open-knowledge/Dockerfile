# OpenKnowledge image for kubernetes/apps/ai/open-knowledge.
#
# inkeep publishes no image, so this installs their npm package on node:alpine
# with git, and serves the volume as one local brain behind serve.mjs, which
# makes the loopback-only server reachable. Published to ghcr.io/yvigara/open-knowledge by
# .github/workflows/open-knowledge-image.yaml, tagged with OK_VERSION.
FROM node:26-alpine

RUN apk add --no-cache \
  ca-certificates \
  git=~2.56

# renovate: datasource=npm depName=@inkeep/openknowledge
ARG OK_VERSION=1.3.5

RUN npm install -g \
  "@inkeep/openknowledge@${OK_VERSION}" \
  @slidev/cli@53.0 \
  @slidev/theme-default@0.25

ENV OK_VERSION=${OK_VERSION}

# OK_EXTERNAL_URL is left to the operator; without it the server refuses to boot.
ENV PORT=8080
ENV OK_HOME=/opt/data

WORKDIR ${OK_HOME}
EXPOSE 8080

COPY serve.mjs /usr/local/lib/openknowledge/serve.mjs
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD [ ]
