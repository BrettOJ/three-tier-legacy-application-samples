#!/usr/bin/env bash
# Local Linux demo. Run as an ordinary account with PostgreSQL server tools installed.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
stack=${1:-}
case "$stack" in
  dotnet) n=1 ;;
  java) n=2 ;;
  python) n=3 ;;
  *) echo "Usage: $0 dotnet|java|python [--test]" >&2; exit 2 ;;
esac
mode=${2:-demo}
[[ $mode == demo || $mode == --test ]] || exit 2
if (( EUID == 0 )); then echo 'Run as a non-root user. initdb refuses root.' >&2; exit 1; fi
export PATH="$(pg_config --bindir):$PATH"
for tool in initdb pg_ctl psql python3 curl; do command -v "$tool" >/dev/null || { echo "Install $tool" >&2; exit 1; }; done

web_port=$((8100 + n))
app_port=$((8200 + n))
db_port=$((55430 + n))
export BIND_HOST=127.0.0.1
web_url="http://127.0.0.1:$web_port"
api_url="http://127.0.0.1:$app_port"
# Refuse to connect tests to any pre-existing service.
python3 - "$web_port" "$app_port" "$db_port" <<'PY'
import socket, sys
for port in sys.argv[1:]:
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", int(port)))
PY

# Keep developer credentials out of the demo services and their build contexts.
unset DB_HOST DB_PORT DB_USER DB_NAME DB_PASSWORD APP_URL PGPASSWORD PGSERVICE PGOPTIONS
bash scripts/build.sh "$stack"
run=$(mktemp -d /tmp/relay.XXXXXXXX)
data="$PWD/.lab/$stack"
if [[ $mode == --test ]]; then data="$run/data"; fi
mkdir -p "$data"
pg="$data/postgres"
web_pid='' app_pid='' started=0

stop_services() {
  for pid in "$web_pid" "$app_pid"; do
    if [[ -n $pid ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  done
  web_pid='' app_pid=''
}
cleanup() {
  result=$?
  set +e
  stop_services
  if (( started )); then pg_ctl -D "$pg" -m fast -w stop; fi
  if (( result != 0 )); then
    for file in "$run/web.log" "$run/app.log" "$run/postgres.log"; do
      if [[ -f $file ]]; then tail -n 35 "$file"; fi
    done
  fi
  # Only the private directory created by mktemp above is disposable.
  if (( ! started )) || [[ ! -f "$pg/postmaster.pid" ]]; then rm -rf -- "$run"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ ! -f $pg/PG_VERSION ]]; then
  initdb -D "$pg" -U relay_admin --encoding=UTF8 --locale=C --auth-local=trust --auth-host=scram-sha-256
fi
# The trusted Unix socket lives inside the mode-0700 run directory.
pg_ctl -D "$pg" -l "$run/postgres.log" -o "-p $db_port -h 127.0.0.1 -k $run" -w start
started=1
admin=(psql -X -v ON_ERROR_STOP=1 -U relay_admin -h "$run" -p "$db_port" -d postgres)
db_secret=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
"${admin[@]}" -f "$stack/database/init.sql"
RELAY_PW="$db_secret" "${admin[@]}" <<'SQL'
\getenv pw RELAY_PW
SELECT 'CREATE ROLE relay_user LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'relay_user') \gexec
ALTER ROLE relay_user PASSWORD :'pw';
GRANT USAGE ON SCHEMA public TO relay_user;
GRANT SELECT, INSERT, UPDATE ON work_orders TO relay_user;
GRANT USAGE ON SEQUENCE work_orders_id_seq TO relay_user;
SQL

wait_ready() {
  local url=$1 pid=$2
  for _ in {1..120}; do
    kill -0 "$pid" 2>/dev/null || break
    if curl -fs --max-time 3 "$url/ready" >/dev/null; then return; fi
    sleep 0.5
  done
  echo "Readiness failed at $url" >&2
  return 1
}
start_services() {
  DB_PASSWORD="$db_secret" DB_NAME=postgres DB_HOST=127.0.0.1 DB_PORT="$db_port" DB_USER=relay_user \
    PORT="$app_port" bash scripts/serve.sh "$stack" app >"$run/app.log" 2>&1 &
  app_pid=$!
  wait_ready "$api_url" "$app_pid"
  APP_URL="$api_url" PORT="$web_port" bash scripts/serve.sh "$stack" web >"$run/web.log" 2>&1 &
  web_pid=$!
  wait_ready "$web_url" "$web_pid"
}
start_services
echo "Relay ($stack) is ready at $web_url"
echo "Application URL $api_url · logs in $run"
if [[ $mode == --test ]]; then
  python3 tests/smoke.py "$web_url" "$api_url" initial
  if [[ ${RELAY_BROWSER:-0} == 1 ]]; then python3 tests/browser.py "$web_url"; fi
  stop_services
  "${admin[@]}" -f "$stack/database/init.sql"
  start_services
  python3 tests/smoke.py "$web_url" "$api_url" restarted
  pg_ctl -D "$pg" -m fast -w stop
  started=0
  python3 tests/smoke.py "$web_url" "$api_url" offline
else
  echo 'Press Ctrl+C to stop. Orders are retained under .lab/.'
  wait -n "$app_pid" "$web_pid"
fi
