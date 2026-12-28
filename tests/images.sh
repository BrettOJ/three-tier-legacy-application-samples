#!/usr/bin/env bash
# Smoke-test the actual assessment output without publishing images or requiring registry credentials.
set -euo pipefail
stack=${1:-}
case "$stack" in dotnet|java|python) ;; *) echo "Usage: $0 dotnet|java|python <artifact-directory>" >&2; exit 2 ;; esac
output=$(realpath "${2:?Pass a directory containing the two extracted service artifacts}")
cd "$(dirname "$0")/.."
prefix="relay-$stack-$(python3 -c 'import secrets; print(secrets.token_hex(6))')"
network=$(docker network create "$prefix")
containers=()
images=()
cleanup() {
  result=$?
  set +e
  for id in "${containers[@]}"; do
    if (( result != 0 )); then docker logs --tail 25 "$id"; fi
    docker rm -fv "$id" >/dev/null
  done
  docker network rm "$network" >/dev/null
  for tag in "${images[@]}"; do docker image rm "$tag" >/dev/null; done
}
trap cleanup EXIT

for tier in app web; do
  dir="$output/relay-$stack-$tier"
  test -s "$dir/Dockerfile"
  test -s "$dir/Dockerfile.dockerignore"
  tag="$prefix-$tier"
  docker build -f "$dir/Dockerfile" -t "$tag" "$stack/$tier"
  images+=("$tag")
  test "$(docker image inspect -f '{{.Config.User}}' "$tag")" = '10001:10001'
done

# A disposable database with no published port. Only the app receives the restricted login.
DB_PASSWORD=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
POSTGRES_PASSWORD=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
export DB_PASSWORD POSTGRES_PASSWORD
db=$(docker run -d --network "$network" --network-alias db -e POSTGRES_PASSWORD \
  --tmpfs /var/lib/postgresql/data:rw postgres:16-bookworm)
containers+=("$db")
unset POSTGRES_PASSWORD
for _ in {1..60}; do
  if docker exec "$db" pg_isready -q -h 127.0.0.1 -U postgres; then break; fi
  sleep 1
done
docker exec -i "$db" psql -X -U postgres -v ON_ERROR_STOP=1 < "$stack/database/init.sql"
docker exec -i -e DB_PASSWORD "$db" psql -X -U postgres -v ON_ERROR_STOP=1 <<'SQL'
\getenv pw DB_PASSWORD
CREATE ROLE relay_user LOGIN PASSWORD :'pw';
GRANT USAGE ON SCHEMA public TO relay_user;
GRANT SELECT, INSERT, UPDATE ON work_orders TO relay_user;
GRANT USAGE ON SEQUENCE work_orders_id_seq TO relay_user;
SQL
app=$(docker run -d --network "$network" --network-alias app -p 127.0.0.1::8081 \
  -e DB_HOST=db -e DB_USER=relay_user -e DB_NAME=postgres -e DB_PASSWORD "$prefix-app")
containers+=("$app")
unset DB_PASSWORD
web=$(docker run -d --network "$network" -p 127.0.0.1::8080 -e APP_URL=http://app:8081 "$prefix-web")
containers+=("$web")

api_url="http://$(docker port "$app" 8081/tcp)"
web_url="http://$(docker port "$web" 8080/tcp)"
for url in "$api_url" "$web_url"; do
  for _ in {1..90}; do
    if curl -fs --max-time 4 "$url/ready" >/dev/null; then break; fi
    sleep 1
  done
  curl -fsS --max-time 5 "$url/ready" >/dev/null
done
python3 tests/smoke.py "$web_url" "$api_url" initial
echo "Generated image checks passed for $stack on $(uname -m)"
