#!/usr/bin/env bash
# The steps of the Maple Harness action (action.yml beside it): install, connect, review. Each takes its values from
# environment variables the action sets from its inputs, checks them before using them, and never evaluates them: a
# value is only ever a quoted argument or a line of a file. Nothing here reads the comment that started the job:
# `maple-harness pr run` reads it from the event file.
#
#   maple-action.sh install   the release's installer, into the job's temporary folder
#   maple-action.sh connect   proxy connect (proxy-url), or a proxy started in the job (base-url and model, or config)
#   maple-action.sh review    maple-harness pr run on the pull request, its summary into the job's summary
set -euo pipefail

die() {
  echo "::error title=Maple Harness::$*" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '## Maple Harness\n\n- Could not run: %s\n' "$*" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 1
}

: "${RUNNER_TEMP:?the action runs in a GitHub Actions job (RUNNER_TEMP is not set)}"
ROOT="$RUNNER_TEMP/maple-harness"
# Maple's settings, data and caches live in the job's temporary folder, never in the runner's home: a self-hosted
# runner's own Maple settings stay untouched.
export XDG_CONFIG_HOME="$ROOT/config" XDG_DATA_HOME="$ROOT/data" XDG_STATE_HOME="$ROOT/state" XDG_CACHE_HOME="$ROOT/cache"
# And its temporary copies (the review's tree, the pull request's worktree): the job's own, not a /tmp other jobs on a
# self-hosted runner share.
export TMPDIR="$ROOT/tmp"
export PATH="$ROOT/bin:$PATH"
CFG="$XDG_CONFIG_HOME/maple-harness/config.yaml"

# env_out NAME VALUE: for the job's later steps.
env_out() { printf '%s=%s\n' "$1" "$2" >> "${GITHUB_ENV:-/dev/null}"; }

check_command() {
  case "${INPUT_COMMAND:-review}" in
    review | setup) ;;
    *) die "command must be review or setup, not '${INPUT_COMMAND}'" ;;
  esac
}

install() {
  check_command
  local version="${INPUT_VERSION:-}"
  if [ -z "$version" ] && [ -f "$GITHUB_ACTION_PATH/VERSION" ]; then
    # The release this copy of the action came with (written there by the release), whatever ref or commit it is
    # used at.
    version=$(head -c 64 "$GITHUB_ACTION_PATH/VERSION" | tr -d '[:space:]')
  fi
  if [ -z "$version" ]; then
    # Between releases (@main): the tag it is used at, else the latest.
    if [[ "${ACTION_REF:-}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then version="$ACTION_REF"; else version=latest; fi
  fi
  [[ "$version" =~ ^(latest|v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?)$ ]] || die "version must be vX.Y.Z or latest, not '$version'"
  local require=0
  case "${INPUT_REQUIRE_SIGNATURE:-false}" in
    true) require=1 ;;
    false) ;;
    *) die "require-signature must be true or false" ;;
  esac
  local installer="$GITHUB_ACTION_PATH/../install.sh"
  [ -f "$installer" ] || die "the installer is not beside the action ($installer)"
  mkdir -p "$ROOT/bin" "$XDG_CONFIG_HOME/maple-harness" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$TMPDIR"
  chmod 700 "$ROOT" "$XDG_CONFIG_HOME" "$TMPDIR"
  local log="$ROOT/install.log" rc=0
  MAPLEHARNESS_VERSION="$version" MAPLEHARNESS_BIN_DIR="$ROOT/bin" MAPLEHARNESS_REQUIRE_SIGNATURE="$require" \
    bash "$installer" --install-location "$ROOT/bin" --no-herdr --quiet > "$log" 2>&1 || rc=$?
  cat "$log"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      printf '## Maple Harness: installed %s\n\n' "$version"
      # What the installer said about the signature and the checksums, as it said it.
      grep -i -E 'signature|checksum|attestation|verified' "$log" | sed 's/^/- /' | head -n 12 || true
      printf '\n'
    } >> "$GITHUB_STEP_SUMMARY"
  fi
  [ "$rc" -eq 0 ] || die "the installer failed (exit status $rc): its lines are in this step's log"
  [ -x "$ROOT/bin/maple-harness" ] || die "the installer put no maple-harness in $ROOT/bin"
  echo "$ROOT/bin" >> "${GITHUB_PATH:-/dev/null}"
  "$ROOT/bin/maple-harness" version
}

# yaml_quote VALUE: a YAML single-quoted scalar.
yaml_quote() { printf "'%s'" "${1//\'/\'\'}"; }

wait_for_proxy() {
  local addr="$1" i
  for i in $(seq 1 60); do
    if curl -sf -o /dev/null "http://$addr/v1/models"; then return 0; fi
    if ! kill -0 "$(cat "$ROOT/proxy.pid")" 2> /dev/null; then
      tail -n 40 "$ROOT/proxy.log" >&2 || true
      die "the proxy stopped before it answered at $addr: its log is above"
    fi
    sleep 1
  done
  die "the proxy did not answer at $addr within a minute"
}

connect() {
  check_command
  [ -x "$ROOT/bin/maple-harness" ] || die "Maple Harness is not installed: the install step comes first"
  local addr="${INPUT_PROXY_ADDRESS:-127.0.0.1:11535}"
  [[ "$addr" =~ ^(127\.0\.0\.1|localhost|\[::1\]):[0-9]{1,5}$ ]] || die "proxy-address must be a loopback address and port, not '$addr'"
  if [ -n "${INPUT_MODEL:-}" ] && ! [[ "$INPUT_MODEL" =~ ^[A-Za-z0-9._:/@+-]{1,200}$ ]]; then
    die "model must be a model's name (letters, digits and . _ : / @ + -)"
  fi
  if [ -n "${INPUT_PROXY_URL:-}" ]; then
    [ -z "${INPUT_BASE_URL:-}${INPUT_CONFIG:-}" ] || die "proxy-url, or base-url, or config: one of them"
    [ -n "${MAPLE_PROXY_TOKEN:-}" ] || die "proxy-url needs proxy-token (from your secrets)"
    [[ "$INPUT_PROXY_URL" =~ ^https?://[^[:space:]\'\"\\]+$ ]] || die "proxy-url must be an http(s) address"
    {
      echo "version: 1"
      if [ -n "${INPUT_MODEL:-}" ]; then printf 'harness:\n  default_model: %s\n' "$(yaml_quote "$INPUT_MODEL")"; fi
    } > "$CFG"
    chmod 600 "$CFG"
    # The token is read from MAPLE_PROXY_TOKEN by name; it is never written into the file.
    maple-harness proxy connect --config "$CFG" --token-env MAPLE_PROXY_TOKEN "$INPUT_PROXY_URL"
  else
    if [ -n "${INPUT_CONFIG:-}" ]; then
      [ -z "${INPUT_BASE_URL:-}" ] || die "base-url or config: one of them"
      printf '%s\n' "$INPUT_CONFIG" > "$CFG"
    elif [ -n "${INPUT_BASE_URL:-}" ]; then
      [ -n "${INPUT_MODEL:-}" ] || die "base-url needs model"
      [[ "$INPUT_BASE_URL" =~ ^https?://[^[:space:]\'\"\\]+$ ]] || die "base-url must be an http(s) address"
      local host="${addr%:*}" port="${addr##*:}"
      {
        echo "version: 1"
        echo "server:"
        echo "  openai_compat: $host:$port"
        echo "  anthropic_compat: $host:$((port + 2))"
        echo "  webui: $host:$((port + 4))"
        echo "providers:"
        echo "  - id: models"
        echo "    type: openai-compatible"
        echo "    base_url: $(yaml_quote "$INPUT_BASE_URL")"
        # The key stays in the environment of the proxy started below; the file names the variable only.
        if [ -n "${MAPLE_ACTION_API_KEY:-}" ]; then echo "    api_key: \${env:MAPLE_ACTION_API_KEY}"; fi
        echo "    models:"
        echo "      - id: $(yaml_quote "$INPUT_MODEL")"
        echo "model_aliases:"
        echo "  coder-default: $(yaml_quote "$INPUT_MODEL")"
        echo "harness:"
        echo "  default_model: $(yaml_quote "$INPUT_MODEL")"
      } > "$CFG"
    else
      die "say where the models are: proxy-url and proxy-token, or base-url and model (and api-key), or config"
    fi
    chmod 600 "$CFG"
    # The port must be free: something else answering there (another proxy on a self-hosted runner) would be taken for
    # this job's.
    if curl -s -o /dev/null --max-time 2 "http://$addr/"; then
      die "something already answers at $addr: give proxy-address another port (and config, when you give one)"
    fi
    # Started as this user from this settings folder, so the harness can check the proxy is its own.
    maple-proxy serve > "$ROOT/proxy.log" 2>&1 &
    echo $! > "$ROOT/proxy.pid"
    wait_for_proxy "$addr"
    kill -0 "$(cat "$ROOT/proxy.pid")" 2> /dev/null || die "the proxy stopped as it started: its log is $ROOT/proxy.log"
    echo "the proxy answers at $addr"
  fi
  if [ "${INPUT_COMMAND:-review}" = setup ]; then
    # The job's later steps find the same settings, and the same proxy.
    env_out XDG_CONFIG_HOME "$XDG_CONFIG_HOME"
    env_out XDG_DATA_HOME "$XDG_DATA_HOME"
    env_out XDG_STATE_HOME "$XDG_STATE_HOME"
    env_out XDG_CACHE_HOME "$XDG_CACHE_HOME"
  fi
}

review() {
  local args=(pr run --config "$CFG" --phrase "${INPUT_PHRASE:-/maple}")
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then args+=(--summary "$GITHUB_STEP_SUMMARY"); fi
  case "${GITHUB_EVENT_NAME:-}" in
    issue_comment | pull_request_review_comment)
      # A comment's job always goes through the comment's checks (who wrote it, what it asks).
      [ -z "${INPUT_PR:-}" ] || die "pr is for events that name no pull request; a comment's job reads it from the comment"
      ;;
  esac
  if [ -n "${INPUT_PR:-}" ]; then
    [[ "$INPUT_PR" =~ ^[1-9][0-9]{0,9}$ ]] || die "pr must be a pull request's number"
    args+=(--pr "$INPUT_PR")
  else
    [ -n "${GITHUB_EVENT_PATH:-}" ] && [ -n "${GITHUB_EVENT_NAME:-}" ] || die "no event to read the pull request from: give pr"
    args+=(--event "$GITHUB_EVENT_PATH" --event-name "$GITHUB_EVENT_NAME")
  fi
  if [ -n "${INPUT_LENSES:-}" ]; then
    [[ "$INPUT_LENSES" =~ ^[a-z]+(,[a-z]+)*$ ]] || die "lenses must be lens names, comma-separated"
    args+=(--lens "$INPUT_LENSES")
  fi
  if [ -n "${INPUT_SKEPTICS:-}" ]; then
    [[ "$INPUT_SKEPTICS" =~ ^[0-5]$ ]] || die "skeptics must be 0 to 5"
    args+=(--skeptics "$INPUT_SKEPTICS")
  fi
  if [ -n "${INPUT_MAX_AI_UNITS:-}" ]; then
    [[ "$INPUT_MAX_AI_UNITS" =~ ^[0-9]{1,6}(\.[0-9]{1,4})?$ ]] || die "max-ai-units must be a number"
    args+=(--max-ai-units "$INPUT_MAX_AI_UNITS")
  fi
  case "${INPUT_FAIL_ON_FINDINGS:-true}" in true | false) ;; *) die "fail-on-findings must be true or false" ;; esac
  # Every request is tagged with this job, beside what Maple adds (the pull request and the command).
  local tags="ci=github-actions"
  if [[ "${GITHUB_RUN_ID:-}" =~ ^[0-9]{1,20}$ ]]; then tags="$tags,ci-run=$GITHUB_RUN_ID"; fi
  export MAPLE_HARNESS_TAGS="$tags${MAPLE_HARNESS_TAGS:+,$MAPLE_HARNESS_TAGS}"
  local rc=0
  # What the review prints holds a model's words: the runner reads none of it as a workflow command.
  local stop
  stop=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
  echo "::stop-commands::$stop"
  # A commit the checkout lacks is fetched by Maple after its checks, capped; git asks this for the job's token.
  GIT_ASKPASS="$GITHUB_ACTION_PATH/git-askpass.sh" GIT_TERMINAL_PROMPT=0 maple-harness "${args[@]}" || rc=$?
  echo "::$stop::"
  # A proxy this job started stops with the review: no later step of the job can spend its key through it.
  if [ -f "$ROOT/proxy.pid" ]; then kill "$(cat "$ROOT/proxy.pid")" 2> /dev/null || true; fi
  echo "exit-status=$rc" >> "${GITHUB_OUTPUT:-/dev/null}"
  if [ "$rc" -eq 3 ] && [ "${INPUT_FAIL_ON_FINDINGS:-true}" = false ]; then
    echo "findings to fix hold; fail-on-findings is false, so this step passes"
    rc=0
  fi
  exit "$rc"
}

case "${1:-}" in
  install) install ;;
  connect) connect ;;
  review) review ;;
  *) die "maple-action.sh install|connect|review" ;;
esac
