#!/usr/bin/env bash
# Prepares the data volume before the agent starts. Authoritative on every pod
# start: what is in git wins over what is on the volume.
set -euo pipefail

readonly CONFIG_DIR=/run/config
readonly SECRET_DIR=/run/secrets/hermes-profiles
readonly DATA_DIR=/opt/data
# Where the pre-overwrite copies go. On the persistent volume, so a snapshot survives
# the restart that produced it and the previous state stays recoverable afterwards.
readonly BACKUP_DIR="${DATA_DIR}/backups/config"

# The image builds its `hermes` account with UID/GID 10000; the app container
# remaps it to HERMES_UID/HERMES_GID at boot (docker/stage2-hook.sh) because the
# volume is mounted by a runtime user that must be able to write it. This init
# container runs the same image but bypasses /init (its command is this script),
# so that remap never happens here: `hermes` still resolves to the build UID.
# Every `chown hermes`, `install -o hermes` and `su - hermes` below would then
# hand the volume to an account the runtime is not — and, worse, re-own on each
# boot the paths the app had already healed, while the app's `.hermes-uid-remap`
# marker still claims the walk is done. Reproduce the remap first so both
# containers agree on who owns $DATA_DIR.
readonly RUN_UID="${HERMES_UID:-1000}"
readonly RUN_GID="${HERMES_GID:-1000}"

reconcile_runtime_identity() {
  local original_home staging
  if [[ "$(/usr/bin/id -u hermes)" != "$RUN_UID" ]]; then
    # usermod would otherwise treat $DATA_DIR as the home to touch; point it at
    # private scratch for the change and put it back, as stage2-hook.sh does.
    original_home=$(getent passwd hermes | cut -d: -f6)
    [[ -n ${original_home} ]] || original_home=${DATA_DIR}
    staging=$(mktemp -d /tmp/hermes-uid-remap.XXXXXX)
    chmod 700 "${staging}"
    usermod -d "${staging}" hermes
    usermod -u "$RUN_UID" hermes
    usermod -d "${original_home}" hermes
    rm -rf "${staging}"
  fi
  if [[ "$(getent group hermes | cut -d: -f3)" != "$RUN_GID" ]]; then
    if getent group hermes >/dev/null; then
      groupmod -g "$RUN_GID" hermes
    else
      groupadd -g "$RUN_GID" hermes
    fi
    usermod -g "$RUN_GID" hermes
  fi
}

# Plugins installed into every Hermes home. Value is "owner/repo" or
# "owner/repo@<40-char commit sha>". An unpinned entry is installed once and then
# moved by the gateway's auto-update (plugins.auto_apply in config.yaml); a pinned
# entry stays at that commit until the pin here is bumped. Enabling is config.yaml's
# job (plugins.enabled), so installs never touch the config.
declare -rA PLUGINS=(
  # Claude Pro/Max subscription through the claude CLI (mise.toml).
  [claude-subscription-directsdk-experimental]="NousResearch/hermes-plugin-claude-subscription-directsdk"
  # memory.provider: memini.
  [memini]="eleboucher/memini-hermes"
  # The `camofox` toolset (browser_navigate/snapshot/click/... against the
  # camofox-browser REST server). Camofox left core in v1.0.x: without this
  # plugin, `camofox` in platform_toolsets is an unknown toolset and the agent
  # has no browser at all, because core's `browser` (browser_exec) is disabled
  # in config.yaml. A catalog name rather than owner/repo: the image's
  # plugin-catalog pins the SHA, and the monorepo path is resolved for you.
  [camofox]="camofox"
  # Hermes Mobile: push notifications and paired-device tools (Calendar,
  # Reminders, Health, Contacts, location, alarms) for the Hermes mobile app.
  # Installed by its catalog name for the same reason as camofox (the image's
  # plugin-catalog pins the SHA and resolves the monorepo subdirectory). It
  # loads quietly until a phone pairs; pairing comes from the app via
  # POST /api/plugins/hermes-mobile-app-connector/pair, so no relay URL or
  # install key is configured here.
  [hermes-mobile-app-connector]="hermes-mobile-app-connector"
  [web-defuddle]="web-defuddle"
)
# The init container does not get the app container's PATH.
readonly HERMES_PATH=/opt/hermes/bin:/opt/hermes/.venv/bin:/usr/local/bin:/usr/bin:/bin

# Snapshot whatever is currently on the volume before this boot overwrites it.
# Rationale: install_config/profiles-init.sh are whole-file installs, so any key an
# agent added by hand (or any hand-edit at all) is destroyed with no record. Keeping
# the pre-boot copy is what makes "this reverted, here is what it was" answerable.
backup_config() {
  local src=$1 label=$2
  [[ -f ${src} ]] || return 0
  install -d -m 0750 -o hermes -g hermes "${BACKUP_DIR}"
  local stamp
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  install -m 0640 -o hermes -g hermes "${src}" "${BACKUP_DIR}/${label}.pre-init.${stamp}"
}

# Prune so an unbounded number of restarts cannot fill the volume.
# Keeps the newest N pre-init snapshots per label, newest first.
prune_config_backups() {
  local keep=${1:-20} label=$2
  local -a snaps
  mapfile -t snaps < <(ls -1t "${BACKUP_DIR}/${label}.pre-init."* 2>/dev/null || true)
  local i
  for ((i = keep; i < ${#snaps[@]}; i++)); do
    rm -f -- "${snaps[i]}"
  done
}

install_config() {
  backup_config "${DATA_DIR}/config.yaml" default
  install -m 0644 -o hermes -g hermes "${CONFIG_DIR}/config.yaml" "${DATA_DIR}/config.yaml"
  prune_config_backups 20 default
}

install_mise() {
  mkdir -p "${DATA_DIR}"/.config/mise "${DATA_DIR}"/.local/{bin,share/mise,state/mise} \
    "${DATA_DIR}"/.cache/mise "${DATA_DIR}"/backups/config
  cp "${CONFIG_DIR}/mise.toml" "${DATA_DIR}/.config/mise/config.toml"
  if [[ -f ${CONFIG_DIR}/mise.lock ]]; then
    install -m 0644 "${CONFIG_DIR}/mise.lock" "${DATA_DIR}/.config/mise/mise.lock"
  fi
  if [[ -d ${CONFIG_DIR}/mise-locks ]]; then
    install -d -m 0755 \
      "${DATA_DIR}/.config/mise/locks/npm-defuddle/0.19.13" \
      "${DATA_DIR}/.config/mise/locks/npm-firecrawl-anydoc/0.2.5" \
      "${DATA_DIR}/.config/mise/locks/npm-zvec-zvec-grep/0.3.1~f3b64e90"
    install -m 0644 "${CONFIG_DIR}/mise-locks/defuddle-aube-lock.yaml" \
      "${DATA_DIR}/.config/mise/locks/npm-defuddle/0.19.13/aube-lock.yaml"
    install -m 0644 "${CONFIG_DIR}/mise-locks/defuddle-package.json" \
      "${DATA_DIR}/.config/mise/locks/npm-defuddle/0.19.13/package.json"
    install -m 0644 "${CONFIG_DIR}/mise-locks/anydoc-aube-lock.yaml" \
      "${DATA_DIR}/.config/mise/locks/npm-firecrawl-anydoc/0.2.5/aube-lock.yaml"
    install -m 0644 "${CONFIG_DIR}/mise-locks/anydoc-package.json" \
      "${DATA_DIR}/.config/mise/locks/npm-firecrawl-anydoc/0.2.5/package.json"
    install -m 0644 "${CONFIG_DIR}/mise-locks/zvec-aube-lock.yaml" \
      "${DATA_DIR}/.config/mise/locks/npm-zvec-zvec-grep/0.3.1~f3b64e90/aube-lock.yaml"
    install -m 0644 "${CONFIG_DIR}/mise-locks/zvec-package.json" \
      "${DATA_DIR}/.config/mise/locks/npm-zvec-zvec-grep/0.3.1~f3b64e90/package.json"
  fi

  # no-ops when $MISE_INSTALL_PATH is already at $MISE_VERSION
  curl -fsSL https://mise.run | sh

  printf 'export PATH="%s/.local/bin:$PATH"\n' \
    "${DATA_DIR}" "${DATA_DIR}" >"${DATA_DIR}/.profile"

  # real activation for interactive `kubectl exec` shells
  touch "${DATA_DIR}/.bashrc"
  grep -qF "${DATA_DIR}/.local/bin/mise activate bash" "${DATA_DIR}/.bashrc" ||
    echo "eval \"\$(${DATA_DIR}/.local/bin/mise activate bash)\"" >>"${DATA_DIR}/.bashrc"

  chown -R hermes:hermes "${DATA_DIR}"/.bashrc "${DATA_DIR}"/.config \
    "${DATA_DIR}"/.local/bin/mise "${DATA_DIR}"/.local/share/mise \
    "${DATA_DIR}"/.local/state/mise "${DATA_DIR}"/.cache "${DATA_DIR}"/.profile \
    "${DATA_DIR}"/backups
  su - hermes -c "$MISE_INSTALL_PATH install"
}

install_default_env() {
  local src="${SECRET_DIR}/default.env"
  [[ -f ${src} ]] || return 0
  install -m 0600 -o hermes -g hermes "${src}" "${DATA_DIR}/.env"
}

# A directory only counts as an installed plugin once its manifest is there, so a
# half-finished or hand-copied directory is reinstalled instead of silently skipped.
plugin_present() {
  local home=$1 name=$2
  [[ -f ${home}/plugins/${name}/plugin.yaml || -f ${home}/plugins/${name}/plugin.json ]]
}

# Tracked means Hermes recorded where the code came from, which is what
# `hermes plugins update` and the auto-update check key off. A hand-cloned plugin
# has no such record and would never update, so it gets adopted below.
plugin_tracked() {
  local home=$1 name=$2 metadata="${home}/plugins/.install-metadata.json"
  [[ -f ${metadata} ]] || return 1
  grep -qF "\"${name}\":" "${metadata}"
}

# Plugins are discovered per $HERMES_HOME and each profile is its own home, so
# every plugin goes into the default home and each profile. Skipped when already
# installed; a failed install warns rather than blocking boot.
install_plugins() {
  local home profile_arg name spec source ref_args adopt_out
  for home in "${DATA_DIR}" "${DATA_DIR}"/profiles/*/; do
    home=${home%/}
    profile_arg=""
    [[ ${home} == "${DATA_DIR}" ]] || profile_arg="-p $(basename "${home}")"
    for name in "${!PLUGINS[@]}"; do
      spec=${PLUGINS[${name}]}
      source=${spec%@*}
      ref_args=""
      if [[ ${spec} == *@* ]]; then
        ref_args="--ref ${spec##*@}"
      fi
      if plugin_present "${home}" "${name}"; then
        plugin_tracked "${home}" "${name}" && continue
        # Keep the output: a failure here leaves the plugin invisible to the
        # update path forever, and discarding stderr made that silent.
        if ! adopt_out=$(su - hermes -c "HOME=${DATA_DIR} HERMES_HOME=${DATA_DIR} PATH=${HERMES_PATH} \
          hermes ${profile_arg} plugins adopt ${name}" 2>&1); then
          echo "warning: plugin ${name} in ${home} is untracked and could not be adopted: ${adopt_out}" >&2
        fi
        continue
      fi
      su - hermes -c "HOME=${DATA_DIR} HERMES_HOME=${DATA_DIR} PATH=${HERMES_PATH} \
        hermes ${profile_arg} plugins install ${source} --no-enable ${ref_args}" ||
        echo "warning: plugin ${name} not installed in ${home}" >&2
    done
  done
}

main() {
  reconcile_runtime_identity
  install_config
  install_mise
  bash "${CONFIG_DIR}/git-init.sh"
  install_default_env
  # Cron scripts: <HERMES_HOME>/scripts/ IS the hermes-scripts checkout, so this
  # only fast-forwards it. Never fatal — a boot that cannot reach GitHub must
  # still boot (see t_0b6e5e7a).
  bash "${CONFIG_DIR}/sync-cron-scripts.sh" ||
    echo "[init] WARNING: sync-cron-scripts.sh failed — using the checkout as-is" >&2
  bash "${CONFIG_DIR}/profiles-init.sh"
  install_plugins
}

main "$@"
