#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
stack=${1:-}
tier=${2:-}
case "$stack" in dotnet|java|python) ;; *) echo "Usage: $0 dotnet|java|python web|app" >&2; exit 2 ;; esac
case "$tier" in
  web) : "${APP_URL:?Set APP_URL}"; export PORT=${PORT:-8080} ;;
  app) : "${DB_HOST:?}" "${DB_NAME:?}" "${DB_USER:?}" "${DB_PASSWORD:?}"; export PORT=${PORT:-8081} ;;
  *) echo 'Choose web or app' >&2; exit 2 ;;
esac
export BIND_HOST=${BIND_HOST:-127.0.0.1}

cd "$stack/$tier"
case "$stack" in
  dotnet) cd bin/published; exec dotnet "Relay${tier^}.dll" ;;
  java) exec java -jar "target/relay-$tier.jar" ;;
  python) exec .venv/bin/gunicorn --config gunicorn.conf.py app:app ;;
esac
