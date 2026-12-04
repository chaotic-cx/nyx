#!/usr/bin/env bash
set -euo pipefail

# Replace temporary paths (when using $NYX_TEMP)
TMPDIR="${NYX_TEMP:-${TMPDIR:-/tmp}}"
NIX_BUILD_TOP="${NYX_TEMP:-${NIX_BUILD_TOP:-${TMPDIR}}}"
TMP="${NYX_TEMP:-${TMP:-${TMPDIR}}}"
TEMP="${NYX_TEMP:-${TEMP:-${TMPDIR}}}"
TEMPDIR="${NYX_TEMP:-${TEMPDIR:-${TMPDIR}}}"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

# Options
NYX_ENV=('NIXPKGS_ALLOW_BROKEN=1')
NYX_FLAGS=('--accept-flake-config' '--no-link')
NYX_WD="${NYX_WD:-$(mktemp -d)}"
NYX_HOME="${NYX_HOME:-$HOME/.nyx}"
NYX_CACHE_URL=${NYX_CACHE_URL:-https://nyx-cache.chaotic.cx}
NYX_PREFIX="${NYX_TARGET}."
NYX_PHASES="${NYX_PHASES:-default-phases}"
export NIKS3_SERVER_URL="${NIKS3_SERVER_URL:-https://nyx-niks3.chaotic.cx}"
export NIKS3_AUTH_TOKEN_FILE=${NIKS3_AUTH_TOKEN_FILE:-$XDG_CONFIG_HOME/niks3/auth-token}

# Colors
R='\033[0;31m'
G='\033[0;32m'
Y='\033[1;33m'
C='\033[1;36m'
W='\033[0m'

# Echo helpers
function echo_warning() {
  echo -ne "${Y}WARNING:${W} "
  echo "$@"
}

function echo_error() {
  echo -ne "${R}ERROR:${W} " 1>&2
  echo "$@" 1>&2
}

# That's how we start
function prepare() {
  # A place for persistent advetures
  [ ! -e "$NYX_HOME" ] && mkdir -p "$NYX_HOME"

  # Create empty logs and artifacts
  [ ! -e "$NYX_WD" ] && mkdir -p "$NYX_WD"
  cd "$NYX_WD"
  touch push.txt errors.txt success.txt failures.txt cached.txt upstream.txt eval-failures.txt
  echo "{" >new-failures.nix

  # Warn if we don't have cache push
  if [ ! -s "$NIKS3_AUTH_TOKEN_FILE" ]; then
    echo_warning "No key for cache push in \"$NIKS3_AUTH_TOKEN_FILE\" -- building anyway."
  fi

  # Download current list of cached packages
  if [ ! -e prev-cache.txt ]; then
    if [ -f prev-cache.json ]; then
      echo "Re-using cached contents"
      jq -r '.[]' prev-cache.json >prev-cache.txt
    elif [ -s "$NIKS3_AUTH_TOKEN_FILE" ]; then
      echo "Downloading current list of cached contents"
      niks3 pins list | awk 'NR > 1 {print $1" "$2}' | sort -u >prev-cache.txt
    else
      echo "Starting without cached contents"
      touch prev-cache.txt
    fi
  fi

  # Creates list of what to build when only building what changed
  if [ -n "${NYX_CHANGED_ONLY:-}" ]; then
    _DIFF=$(cd "$NYX_SOURCE" &&
      sed -Ei'' "s|compare-to\.url = \"[^\"]*\";|compare-to.url = \"$NYX_CHANGED_ONLY\";|" './maintenance/flake.nix' &&
      nix build ./maintenance#legacyPackages."${NYX_TARGET}".chaotic-nyx.compared \
        "${NYX_FLAGS[@]}" --print-out-paths ||
      exit 13)

    ln -s "$_DIFF" filter.txt
  fi
}

# Check if $1 is known as cached
function known-cached() {
  (grep "$1" "${NYX_HOME}/cached.txt" || grep "$1" "${NYX_WD}/prev-cache.txt") >/dev/null 2>/dev/null
}

# Check if $1 is in the cache
function cached() {
  (curl -s -o /dev/null -w "%{http_code}" -I "$1/$2.narinfo" | grep -qv '^404$') 2>/dev/null
}

# Helper to zip-merge _ALL_OUT_KEYS and _ALL_OUT_PATHS
function zip_path() {
  for ((i = 0; i < ${#_ALL_OUT_KEYS[*]}; ++i)); do
    echo "${NYX_PREFIX:-}${_ALL_OUT_KEYS[$i]}" "${_ALL_OUT_PATHS[$i]}"
  done
}

# Per-derivation build function
function build() {
  _FULL_TARGETS=("${_ALL_OUT_KEYS[@]/#/$NYX_SOURCE\#unrestrictedPackages.${NYX_TARGET}.}")

  # If NYX_CHANGED_ONLY is set, only build changed derivations
  if [ -f filter.txt ] && ! grep -Pq "^$_WHAT\$" filter.txt; then
    return 0
  fi

  # Announce
  echo -n "* $_WHAT..."

  # If previosuly cached
  if [ -z "${NYX_REBUILD_ALL:-}" ] && known-cached "$_MAIN_OUT_PATH"; then
    echo "$_WHAT" >>cached.txt
    echo -e "${Y} CACHED${W}"
    zip_path >>full-pin.txt
    return 0

  # If found in our's cache
  elif [ -z "${NYX_REBUILD_ALL:-}" ] && cached "${NYX_CACHE_URL}" "$_MAIN_OUT_HASH"; then
    echo "$_WHAT" >>cached.txt
    echo "$_MAIN_OUT_PATH" >>"${NYX_HOME}/cached.txt"
    echo -e "${Y} CACHED${W}"
    zip_path >>full-pin.txt
    return 0

  # If found in Nixpkgs's cache
  elif cached 'https://cache.nixos.org' "$_MAIN_OUT_HASH"; then
    echo "$_WHAT" >>upstream.txt
    echo "$_MAIN_OUT_PATH" >>"${NYX_HOME}/cached.txt"
    echo -e "${Y} CACHED-UPSTREAM${W}"
    return 0

  # If gently-aborting all builds
  elif [ -e "$NYX_WD/abort" ]; then
    echo -e "${R} GENTLY ABORTED${W}"
    return 1

  # No remaining exceptions let's build
  else
    # Notifies (inline) the user about building process while also keeping the GitHub Action alive
    (while true; do echo -ne "${C} BUILDING${W}\n* $_WHAT..." && sleep 120; done) &
    _KEEPALIVE=$!

    echo '---' >>errors.txt
    echo "env ${NYX_ENV[*]} nix build --json ${NYX_FLAGS[*]} ${_FULL_TARGETS[*]}" >>errors.txt
    # Builds all the outputs, redirect the build logs to "error.txt", redirect the built outputs to "push.txt" (to later push)
    if
      (
        env "${NYX_ENV[@]}" nix build --json "${NYX_FLAGS[@]}" "${_FULL_TARGETS[@]}" |
          jq -r '.[].outputs[]'
      ) 2>>errors.txt >>push.txt

    # If the build succeeds
    then
      # Adds to success list
      echo "$_WHAT" >>success.txt

      # Stops the "BUILDING" message
      kill $_KEEPALIVE

      # Notify (inline) success
      echo -e "${G} OK${W}"

      # Add thes "key.$out $outPath" to "to-pin.txt" (to later pin)
      _TO_PIN=$(zip_path)
      echo "$_TO_PIN" | tee -a to-pin.txt >>full-pin.txt

      # If NYX_PUSH_ALL, push it here and now
      if [ "${NYX_PUSH_ALL:-}" = "1" ] && [ -s "$NIKS3_AUTH_TOKEN_FILE" ]; then
        sleep 1
        niks3 push "${_ALL_OUT_PATHS[@]}"
        printf '%s\n' "${_ALL_OUT_PATHS[@]}" >>"${NYX_HOME}/cached.txt"
      fi

      # Ends it, successfully, here
      return 0

    # If the build fails
    else
      # Stops the "BUILDING" message
      kill $_KEEPALIVE

      # Notify (inline) failures
      echo -e "${R} ERR${W}"

      # Ends it, with failure, here
      return 1
    fi
  fi
}

# Registers that a new package failed
function failure() {
  # Duplicated package
  if [ -n "$_PREV" ]; then
    return 0
  fi

  # Add it to failures list
  echo "$_WHAT" >>failures.txt

  # Add it to the know-failures list (to skip it in later builds)
  if [ -z "$_KNOWN_ISSUE" ]; then
    echo "  \"$_WHAT\" = \"$_MAIN_OUT_PATH\";" >>new-failures.nix
  else
    echo "  \"$_WHAT\" = \"$_KNOWN_ISSUE\";" >>new-failures.nix
  fi
}

# Run when building finishes, before deploying
function finish() {
  # Write EOF of the artifacts
  echo "}" >>new-failures.nix
}

# When you need to exit on failures
function no-fail() {
  if [ ! "$(cat failures.txt | wc -l)" -eq 0 ]; then
    if [ "${NYX_PUSH_ALL:-}" = "1" ]; then
      echo_warning "Errors found -- ignoring (push-all)."
    else
      echo_error "Errors found -- exiting early."
      exit 13
    fi
  fi

  return 0
}

function pin_stdin() {
  # shellcheck disable=SC2016
  xargs -rn 2 bash -c 'niks3 pins create "$1" "$2" || echo "Failed to pin $1"' _
}

function feed_pins() {
  [ -z "${WORKER_URL:-}" ] && return 0

  set +euo pipefail

  niks3 pins list | awk 'NR > 1 && $2 ~ /^\/nix\/store\// {
    printf "{\"attr\": \"%s\", \"storePath\": \"%s\"}\n", $1, $2
  }' | jq -s '.' | curl -X POST "${WORKER_URL}/pins" \
    -H "Authorization: Bearer ${WORKER_AUTH_SECRET:-}" \
    -H "Content-Type: application/json" \
    --fail --silent --show-error -d @-

  return 0
}

# Push logic
function deploy() {
  if [ ! -s "$NIKS3_AUTH_TOKEN_FILE" ]; then
    # Pull requests from forks never receive repository secrets, so there is
    # nothing to push; the build itself was already done.
    if [ "${GITHUB_EVENT_NAME:-}" = 'pull_request' ]; then
      echo_warning "No key for cache push -- skipping deploy on pull request."
      return 0
    fi
    echo_error "No key for cache push -- failing to deploy."
    exit 23
  elif [ -s push.txt ]; then
    # Let nix digest store paths first
    sleep 10

    # Push all new deriations with compression
    cat push.txt | xargs niks3 push

    # Locally tag everything as cached
    cat push.txt >>"${NYX_HOME}/cached.txt"
  else
    echo_warning "Nothing to push."
  fi

  # Pin packages
  if [ "${NYX_PIN:-}" = 'new' ] && [ -s to-pin.txt ]; then
    cat to-pin.txt | pin_stdin
    feed_pins
  elif [ "${NYX_PIN:-}" = 'full' ] && [ -s full-pin.txt ]; then
    cat full-pin.txt | pin_stdin
    feed_pins
  elif [ "${NYX_PIN:-}" = 'missing' ] && [ -s full-pin.txt ] && [ -s prev-cache.txt ]; then
    comm -13 prev-cache.txt <(sort -u full-pin.txt) | pin_stdin
    feed_pins
  elif [ -n "${NYX_PIN:-}" ] && [ "$NYX_PIN" != 'none' ]; then
    echo_warning "Expected to pin, but some necessary file was missing or empty"
  fi
}

function build-jobs() {
  # PLACEHOLDER
  return 0
}

# Phases system
function default-phases() {
  prepare "$@"
  build-jobs "$@"
  finish "$@"
  no-fail "$@"
  deploy "$@"
}

function run-phases() {
  for phase in $NYX_PHASES; do
    $phase "$@"
  done
}
