#!/bin/sh
# Runs in the `setup` init container before the gateway starts:
#
# 1. The image's config migration. Its own boot hook runs it through
#    `s6-setuidgid hermes`, which fails as non-root. Skipped on the first
#    start, when no config exists yet.
# 2. Creates the named profiles in HERMES_PROFILES that don't exist yet, then
#    points the default profile and those at LiteLLM. Providers and MCP servers
#    have to live in each profile, not in the managed overlay. They are set on
#    every start (Git wins); the model only while the profile doesn't use
#    LiteLLM yet, so a model picked in the dashboard survives restarts.
# 3. Named profiles never read credentials from the pod's environment, so they
#    get the key from the mounted Secret through a secrets.command.
# 4. Signal for HERMES_SIGNAL_PROFILE: the daemon's URL and the numbers from
#    the hermes-signal Secret go into that profile's .env, never the pod's
#    environment, where the default profile would pick them up too.
# 5. A profile's files from the hermes-profiles ConfigMap, mounted at
#    /profiles (Git wins over edits in the dashboard or by the agent):
#    - <profile>.SOUL.md becomes its SOUL.md;
#    - <profile>.skill.<name>.md becomes skills/homelab/<name>/SKILL.md, locked
#      against the agent's own edits (curator lock); a skill in that category
#      that isn't in Git is removed;
#    - <profile>.cron.yaml creates or updates its cron jobs by name
#      (cron-sync.py); a job removed from the file stays until removed by hand.
#      Its scheduled runs lose the toolsets in CRON_DISABLED_TOOLSETS: code
#      and scripts need an approval nobody gives in a cron run, and the rest
#      only add tool definitions to every run's prompt.
#    When the persona or a skill changed, its continuing sessions rebuild
#    their system prompt on their next turn.
#
# ${LITELLM_API_KEY} and $(cat ...) are written into the profiles literally,
# for Hermes to expand; Flux doesn't substitute this file.
set -eu
CRON_DISABLED_TOOLSETS="browser code_execution computer_use delegation image_gen tts vision"
# Space-separated, set in the HelmRelease; empty means the default profile only
: "${HERMES_PROFILES:=}"
# IANA zone name, set in the HelmRelease
: "${TIMEZONE:?}"
# Signal (step 4): the owning profile from the HelmRelease, the rest from the
# optional hermes-signal Secret
: "${HERMES_SIGNAL_PROFILE:=}" "${SIGNAL_ACCOUNT:=}" "${SIGNAL_ALLOWED_USERS:=}" "${SIGNAL_HOME_CHANNEL:=}"

if [ -f /opt/data/config.yaml ]; then
  /opt/hermes/.venv/bin/python /opt/hermes/scripts/docker_config_migrate.py
fi

for profile in $HERMES_PROFILES; do
  if [ ! -d "/opt/data/profiles/$profile" ]; then
    hermes profile create "$profile" --no-alias >/dev/null 2>&1 || {
      echo "failed to create profile $profile"
      exit 1
    }
    echo "created profile $profile"
  fi
done

# hermes [-p <profile>] config set <key> <value>
set_key() {
  if [ "$profile" = default ]; then
    hermes config set "$1" "$2" >/dev/null 2>&1 || {
      echo "$profile: failed to set $1"
      exit 1
    }
  else
    hermes -p "$profile" config set "$1" "$2" >/dev/null 2>&1 || {
      echo "$profile: failed to set $1"
      exit 1
    }
  fi
  echo "$profile: set $1"
}

get_key() {
  if [ "$profile" = default ]; then
    hermes config get "$1" 2>/dev/null | tail -n 1
  else
    hermes -p "$profile" config get "$1" 2>/dev/null | tail -n 1
  fi
}

for profile in default $HERMES_PROFILES; do
  set_key providers.litellm.name LiteLLM
  set_key providers.litellm.api http://litellm.ai.svc.cluster.local:4000/v1
  set_key providers.litellm.key_env LITELLM_API_KEY
  set_key providers.litellm.discover_models true
  # The agent's clock and its cron schedules. Under the multiplexed gateway
  # HERMES_TIMEZONE only reaches the default profile, so every profile gets
  # its own key
  set_key timezone "$TIMEZONE"
  set_key mcp_servers.litellm.url http://litellm.ai.svc.cluster.local:4000/mcp/
  # A cold tool list through LiteLLM can take longer than Hermes' default of
  # 30 s, and the gateway then starts without any MCP tools
  set_key mcp_servers.litellm.connect_timeout 120
  # shellcheck disable=SC2016 # literal on purpose, Hermes expands it
  set_key mcp_servers.litellm.headers '{"x-litellm-api-key": "Bearer ${LITELLM_API_KEY}"}'
  if [ "$profile" != default ]; then
    set_key secrets.command.enabled true
    # shellcheck disable=SC2016 # literal on purpose, the helper runs it
    set_key secrets.command.command 'echo LITELLM_API_KEY=$(cat /mnt/secrets/litellm/api-key)'
  fi
  if [ "$(get_key model.provider)" != "custom:litellm" ]; then
    set_key model.provider custom:litellm
    set_key model.default chatgpt/sol
    set_key model.base_url http://litellm.ai.svc.cluster.local:4000/v1
    # maxInputTokens of the LiteLLM model; Hermes can't read it from LiteLLM
    set_key model.context_length 272000
  fi
done

# Signal, for one profile only: a number belongs to one profile, and that
# profile's cron jobs deliver to its home channel. UPPER_SNAKE keys go to the
# profile's .env. Skipped until hermes-signal holds a number (E.164, +31...)
case "$SIGNAL_ACCOUNT" in
  +*)
    if [ -n "$HERMES_SIGNAL_PROFILE" ]; then
      profile=$HERMES_SIGNAL_PROFILE
      set_key SIGNAL_HTTP_URL http://signal-cli.ai.svc.cluster.local:8080
      set_key SIGNAL_ACCOUNT "$SIGNAL_ACCOUNT"
      set_key SIGNAL_ALLOWED_USERS "$SIGNAL_ALLOWED_USERS"
      set_key SIGNAL_HOME_CHANNEL "$SIGNAL_HOME_CHANNEL"
    fi
    ;;
  *) echo "signal: skipped (no number in hermes-signal)" ;;
esac

for profile in default $HERMES_PROFILES; do
  if [ "$profile" = default ]; then
    dir=/opt/data
    set --
  else
    dir=/opt/data/profiles/$profile
    set -- -p "$profile"
  fi
  changed=

  if [ -f "/profiles/$profile.SOUL.md" ] && ! cmp -s "/profiles/$profile.SOUL.md" "$dir/SOUL.md"; then
    cp "/profiles/$profile.SOUL.md" "$dir/SOUL.md"
    echo "$profile: updated SOUL.md"
    changed=1
  fi

  skills=$dir/skills/homelab
  for skill in "/profiles/$profile.skill."*.md; do
    [ -f "$skill" ] || continue
    name=${skill#/profiles/"$profile".skill.}
    name=${name%.md}
    if ! cmp -s "$skill" "$skills/$name/SKILL.md"; then
      mkdir -p "$skills/$name"
      cp "$skill" "$skills/$name/SKILL.md"
      echo "$profile: updated skill $name"
      changed=1
    fi
    hermes "$@" curator lock "$name" >/dev/null 2>&1 \
      || echo "$profile: failed to lock skill $name"
  done
  for skill in "$skills"/*/; do
    [ -d "$skill" ] || continue
    name=$(basename "$skill")
    [ -f "/profiles/$profile.skill.$name.md" ] && continue
    rm -r "$skill"
    echo "$profile: removed skill $name"
    changed=1
  done

  if [ -f "/profiles/$profile.cron.yaml" ]; then
    /opt/hermes/.venv/bin/python /scripts/cron-sync.py "$profile" "/profiles/$profile.cron.yaml"
    # shellcheck disable=SC2086 # a list of toolset names
    hermes "$@" tools disable --platform cron $CRON_DISABLED_TOOLSETS >/dev/null 2>&1 \
      || echo "$profile: failed to disable toolsets for cron"
  fi

  # A failed refresh only delays the change until the next session
  if [ -n "$changed" ]; then
    hermes "$@" sessions refresh-prompts >/dev/null 2>&1 \
      || echo "$profile: failed to refresh session prompts"
  fi
done
