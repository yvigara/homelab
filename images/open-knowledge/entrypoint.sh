#!/bin/sh
# shellcheck shell=sh
# Makes OK_HOME a brain, then starts the server behind serve.mjs.
set -eu

OK_HOME="${OK_HOME:-/opt/data}"

if ! cd "${OK_HOME}" 2>/dev/null; then
  echo "[entrypoint] OK_HOME=${OK_HOME} does not exist. Mount a volume there, or unset OK_HOME to use the image default." >&2
  exit 1
fi

# A v0 project is copied aside once, before v1 first opens it.
backup="${HOME}/openknowledge-v0-backup.tar.gz"
if [ -d "${OK_HOME}/.ok" ] && [ ! -f "${backup}" ]; then
  echo "[entrypoint] Backing up the v0 project to ${backup}"
  tar -czf "${backup}.tmp" -C "${OK_HOME}" .
  mv "${backup}.tmp" "${backup}"
fi

# v1 cannot open an empty folder.
[ -n "$(ls -A)" ] || printf '# Knowledge base\n' > README.md

# Answers `already-a-brain` on every boot after the first.
created="$(openknowledge brains create_local --op.source existing --op.folder "${OK_HOME}")"
echo "${created}"
# That can leave a background server holding the brain, which `openknowledge
# start` would defer to and exit. `stop` takes the alias, and fails when nothing
# is running.
alias="$(printf '%s\n' "${created}" | sed -n 's/^  alias: //p')"
openknowledge stop "${alias}" || true

exec node /usr/local/lib/openknowledge/serve.mjs
