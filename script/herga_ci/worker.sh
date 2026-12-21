#!/usr/bin/env bash
# Executed only by run.sh in a newly isolated network namespace.
set -Eeuo pipefail
umask 077
W=$1; MODE=$2; PG_BIN=$3; RUBY_BIN=$4
APP="$W/isolated_app"
cd "$APP"
[[ "$MODE" == test || "$MODE" == system-test ]]
if [[ -n "$HERGA_CI_BUNDLE_PATH" ]]; then export BUNDLE_PATH="$HERGA_CI_BUNDLE_PATH"; fi
# Use accepted WP1C-compatible paths and database names in a new private cluster.
cp "$APP/script/herga_ci/socket_runtime_guard.rb" "$W/socket_runtime_guard.rb"
"$RUBY_BIN" -I "$W" -rsocket_runtime_guard -e 'Wp1cSocketRuntimeGuard.verify!'
"$RUBY_BIN" -S bundle check
PGROOT=$(mktemp -d /tmp/herga-wp1c.XXXXXXXX)
PGPORT=55432
export WP1C_PORT="$PGPORT" WP1C_WORKSPACE="$W" WP1C_SOCKET="$PGROOT/socket"
STARTED=false
cleanup() {
  rc=$?; trap - EXIT; set +e
  if [[ "$STARTED" == true ]]; then
    "$PG_BIN/pg_ctl" -D "$PGROOT/data" -m fast -w stop || rc=1
  fi
  if [[ "$PGROOT" == /tmp/herga-wp1c.* && ! -L "$PGROOT" ]] && ! "$PG_BIN/pg_ctl" -D "$PGROOT/data" status >/dev/null 2>&1; then
    rm -rf -- "$PGROOT" || rc=1
    touch "$W/cluster_stopped"
  else rc=1; fi
  exit "$rc"
}
trap cleanup EXIT
mkdir -m 700 "$WP1C_SOCKET"
"$PG_BIN/initdb" -D "$PGROOT/data" --username=herga_wp1c_bootstrap --auth=trust --encoding=UTF8 --locale=C >/dev/null
cat >> "$PGROOT/data/postgresql.conf" <<PG_PRIVATE
listen_addresses = ''
port = $PGPORT
unix_socket_directories = '$WP1C_SOCKET'
unix_socket_permissions = 0700
PG_PRIVATE
cat > "$PGROOT/data/pg_hba.conf" <<'PG_HBA'
local all all trust
host all all 0.0.0.0/0 reject
host all all ::/0 reject
PG_HBA
STARTED=true
"$PG_BIN/pg_ctl" -D "$PGROOT/data" -l "$W/private_postgresql_server.log" -w start
[[ -S "$WP1C_SOCKET/.s.PGSQL.$PGPORT" ]]
psql() { "$PG_BIN/psql" -X -v ON_ERROR_STOP=1 -h "$WP1C_SOCKET" -p "$PGPORT" -U herga_wp1c_bootstrap "$@"; }
identity=$(psql -At -d postgres -c "SELECT current_user || '|' || current_setting('data_directory') || '|' || current_setting('unix_socket_directories') || '|' || current_setting('port') || '|' || (inet_server_addr() IS NULL AND inet_server_port() IS NULL AND current_setting('listen_addresses')='')::text")
[[ "$identity" == "herga_wp1c_bootstrap|$PGROOT/data|$WP1C_SOCKET|$PGPORT|true" ]]
psql -d postgres <<'SQL_CREATE'
CREATE ROLE herga_portal_test_owner LOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE herga_portal_test_runner LOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT pg_read_all_settings TO herga_portal_test_owner, herga_portal_test_runner;
CREATE DATABASE herga_portal_isolated_test OWNER herga_portal_test_owner;
CREATE DATABASE herga_portal_isolated_queue_test OWNER herga_portal_test_owner;
REVOKE ALL ON DATABASE herga_portal_isolated_test FROM PUBLIC;
REVOKE ALL ON DATABASE herga_portal_isolated_queue_test FROM PUBLIC;
GRANT CONNECT ON DATABASE herga_portal_isolated_test TO herga_portal_test_runner;
GRANT CONNECT ON DATABASE herga_portal_isolated_queue_test TO herga_portal_test_runner;
SQL_CREATE
psql -At -d postgres -c "SELECT json_object_agg(datname,oid::text) FROM pg_database WHERE datname IN ('herga_portal_isolated_test','herga_portal_isolated_queue_test')" > "$W/private_database_oids.json"
python3 "$APP/script/herga_ci/create_test_harness.py" "$W" "$APP"
"$RUBY_BIN" -S bundle exec "$RUBY_BIN" "$APP/script/herga_ci/prepare_schema.rb"
for db in herga_portal_isolated_test herga_portal_isolated_queue_test; do
  psql -d "$db" <<'SQL_GRANTS'
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO herga_portal_test_runner;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO herga_portal_test_runner;
GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA public TO herga_portal_test_runner;
REVOKE INSERT, UPDATE, DELETE ON TABLE schema_migrations, ar_internal_metadata FROM herga_portal_test_runner;
SQL_GRANTS
done
# Configuration and actual session/role/schema authority checks must pass before tests.
"$RUBY_BIN" -S bundle exec "$RUBY_BIN" bin/rails runner -e test '
  require Rails.root.join("config/herga_test_database_guard").to_s
  require Rails.root.join("config/herga_test_schema_freshness").to_s
  expected = Rails.root.join("config/herga_test_database_guard.rb").realpath.to_s
  %i[verify! verify_connections! verify_connection! verify_configurations!].each do |method|
    actual = HergaTestDatabaseGuard.method(method).source_location.first
    abort "Unexpected guard method override: #{method}" unless File.realpath(actual)==expected
  end
  HergaTestDatabaseGuard.verify!
  HergaTestDatabaseGuard.verify_connections!
  HergaTestSchemaFreshness.verify!
  Rails.application.eager_load!
  css=ActionController::Base.helpers.stylesheet_link_tag("application")
  abort "Missing compiled CSS" unless css.include?(".css") && css.include?("stylesheet")
'
# Explicit population; do not invoke db:test:prepare against restricted roles.
if [[ "$MODE" == test ]]; then
  mapfile -d '' -t files < <(find test -type f -name '*_test.rb' ! -path 'test/system/*' -print0 | LC_ALL=C sort -z)
  [[ ${#files[@]} -ge 95 ]] || { echo 'BLOCKING: incomplete non-system test population'; exit 1; }
else
  [[ -d test/system ]] || { echo 'BLOCKING: no committed system test directory'; exit 1; }
  mapfile -d '' -t files < <(find test/system -type f -name '*_test.rb' -print0 | LC_ALL=C sort -z)
  [[ ${#files[@]} -gt 0 ]] || { echo 'BLOCKING: no committed system tests; review coverage'; exit 1; }
fi
if [[ "$MODE" == system-test ]]; then
  "$RUBY_BIN" -S bundle exec "$RUBY_BIN" "$APP/script/herga_ci/chrome_session_isolation.rb" verify | tee "$W/chrome_session_isolation.log"
  "$RUBY_BIN" -S bundle exec "$RUBY_BIN" -r "$APP/script/herga_ci/chrome_session_reset.rb" bin/rails test "${files[@]}" 2>&1 | tee "$W/ci_test.log"
else
  "$RUBY_BIN" -S bundle exec "$RUBY_BIN" bin/rails test "${files[@]}" 2>&1 | tee "$W/ci_test.log"
fi
python3 - "$W/ci_test.log" <<'PY'
import sys,re,pathlib
s=pathlib.Path(sys.argv[1]).read_text(errors='replace')
m=re.findall(r'(\d+) runs, (\d+) assertions, (\d+) failures, (\d+) errors, (\d+) skips',s)
assert m, 'No complete test summary'
r,a,f,e,k=map(int,m[-1]);assert r>0 and a>0 and f==e==k==0, 'Nonzero failures, errors, skips or empty test population'
PY
