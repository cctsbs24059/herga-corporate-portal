#!/usr/bin/env bash
# This entry point is FOR FUTURE AUTHORISED GITHUB-HOSTED CI ONLY.
# It must never be executed on the live HERGA workstation.
set -Eeuo pipefail
umask 077
MODE=${1:-}
[[ "$MODE" == test || "$MODE" == system-test ]]
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${RUNNER_OS:-}" == Linux && "${CI:-}" == true ]]
[[ "$(id -u)" != 0 && -n "${GITHUB_WORKSPACE:-}" && -n "${RUNNER_TEMP:-}" ]]
ROOT=$(git rev-parse --show-toplevel)
[[ "$(realpath "$ROOT")" == "$(realpath "$GITHUB_WORKSPACE")" ]]
# Ignore all inherited DB/auth configuration. Never load local dotenv files.
for key in DATABASE_URL PRIMARY_DATABASE_URL QUEUE_DATABASE_URL HERGA_DB_HOST HERGA_DB_PASSWORD PGHOST PGPASSWORD PGPORT; do
  [[ -z "${!key+x}" ]] || { echo "BLOCKING: unexpected externally supplied database configuration: $key"; exit 1; }
done
W=$(mktemp -d "${RUNNER_TEMP%/}/herga-ci.XXXXXXXX")
APP="$W/isolated_app"
mkdir -m 700 "$APP" "$W/home" "$W/bundle-config"
cleanup() {
  rc=$?; trap - EXIT; set +e
  if [[ "$MODE" == system-test && -d "$APP/tmp/screenshots" ]]; then
    mkdir -p "$ROOT/tmp/screenshots"; cp -a "$APP/tmp/screenshots/." "$ROOT/tmp/screenshots/" || rc=1
  fi
  # Worker stops its own cluster and writes a cleanup receipt. Retain the
  # isolated temporary directory on failure for runner-local diagnostics.
  if [[ "$rc" == 0 && -f "$W/cluster_stopped" && "$W" == "${RUNNER_TEMP%/}"/herga-ci.* && ! -L "$W" ]]; then rm -rf -- "$W"; fi
  exit "$rc"
}
trap cleanup EXIT
# Archive only the exact committed checkout, never local ignored files or .git.
git archive --format=tar HEAD | tar -xf - -C "$APP"
[[ ! -e "$APP/.git" ]]; cd "$APP"
python3 "$APP/script/herga_ci/verify_source.py" "$APP" "$W"
RUBY_BIN=$(ruby -rrbconfig -e 'print RbConfig.ruby')
GEM_HOME_LOCAL=$("$RUBY_BIN" -e 'print Gem.dir')
GEM_PATH_LOCAL=$("$RUBY_BIN" -e 'print Gem.path.join(":")')
# ruby/setup-ruby's bundler cache is in the hosted checkout. Use it read-only;
# if not present, installed gems on GEM_PATH may satisfy bundle check.
BUNDLE_PATH_LOCAL=""
if [[ -d "$ROOT/vendor/bundle" ]]; then BUNDLE_PATH_LOCAL="$ROOT/vendor/bundle"; fi
PG_BIN=$(pg_config --bindir 2>/dev/null || true)
if [[ ! -x "$PG_BIN/initdb" || ! -x "$PG_BIN/pg_ctl" ]]; then
  PG_BIN=""
  while IFS= read -r b; do
    if [[ -x "$b/initdb" && -x "$b/pg_ctl" && -x "$b/psql" ]]; then PG_BIN="$b"; break; fi
  done < <(find /usr/lib/postgresql -mindepth 2 -maxdepth 2 -type d -name bin 2>/dev/null | sort -Vr)
fi
[[ -n "$PG_BIN" && -x "$PG_BIN/initdb" && -x "$PG_BIN/pg_ctl" && -x "$PG_BIN/psql" ]]
# Build actual committed CSS from lockfile before network isolation. This is
# package/build work only; no Rails boot, DB or operational credentials.
if [[ ! -s app/assets/builds/application.css ]]; then
  [[ -f package.json && -f yarn.lock ]] || { echo 'BLOCKING: no compiled CSS and no committed Yarn lock'; exit 1; }
  command -v yarn >/dev/null
  version=$(yarn --version)
  if [[ "$version" == 1.* ]]; then
    env -i HOME="$W/home" PATH="$PATH" LANG=C.UTF-8 CI=true yarn install --frozen-lockfile
  else
    env -i HOME="$W/home" PATH="$PATH" LANG=C.UTF-8 CI=true yarn install --immutable
  fi
  env -i HOME="$W/home" PATH="$PATH" LANG=C.UTF-8 CI=true yarn build:css
fi
[[ -s app/assets/builds/application.css ]]
# NEW private network namespace, loopback only. No corporate network or
# external service is reachable. TCP loopback is needed for system/browser
# tests; PostgreSQL itself has ONLY a private Unix listener.
PARENT_NS=$(readlink /proc/self/ns/net)
USER_NAME=$(id -un)
RUN_PATH="$(dirname "$RUBY_BIN"):$GEM_HOME_LOCAL/bin:$PG_BIN:$PATH"
export -n GITHUB_TOKEN GH_TOKEN 2>/dev/null || true
sudo -n unshare --net --fork -- /bin/bash -c '
  set -euo pipefail
  user=$1; shift
  /usr/sbin/ip link set lo up
  exec /usr/sbin/runuser -u "$user" -- /usr/bin/env -i "$@"
' bash "$USER_NAME" \
  HOME="$W/home" XDG_CONFIG_HOME="$W/home/.config" PATH="$RUN_PATH" LANG=C.UTF-8 \
  GEM_HOME="$GEM_HOME_LOCAL" GEM_PATH="$GEM_PATH_LOCAL" BUNDLE_APP_CONFIG="$W/bundle-config" \
  BUNDLE_GEMFILE="$APP/Gemfile" BUNDLE_FROZEN=true HERGA_CI_BUNDLE_PATH="$BUNDLE_PATH_LOCAL" \
  RAILS_ENV=test RACK_ENV=test CI=true GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=github-hosted \
  SECRET_KEY_BASE_DUMMY=1 PARALLEL_WORKERS=1 HERGA_CI_PARENT_NS="$PARENT_NS" \
  /bin/bash "$APP/script/herga_ci/worker.sh" "$W" "$MODE" "$PG_BIN" "$RUBY_BIN"
