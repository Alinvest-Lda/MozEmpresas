#!/usr/bin/env bash
# Disposable Supabase stack for the browser tests: PostgreSQL 17, Auth, REST and
# Storage in local containers, holding the schema that production will have after
# scripts/release/manifest.tsv. Never contacts a hosted project.
#   e2e/stack.sh start   rebuild everything and write e2e/.env
#   e2e/stack.sh stop    remove the containers
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
prefix=mozempresas-e2e
names=("$prefix-gateway" "$prefix-storage" "$prefix-rest" "$prefix-auth" "$prefix-db")
docker rm -f "${names[@]}" >/dev/null 2>&1 || true
[[ "${1:-start}" == start ]] || exit 0

export PGHOST=127.0.0.1 PGPORT=55432 PGUSER=postgres PGPASSWORD=e2e PGDATABASE=postgres PGOPTIONS="-c client_min_messages=warning"
api=http://127.0.0.1:55421
jwt_secret=e2e-only-secret-with-at-least-32-characters
token() { node -e '
  const {createHmac}=require("node:crypto"),b=v=>Buffer.from(JSON.stringify(v)).toString("base64url");
  const p=b({alg:"HS256",typ:"JWT"})+"."+b({role:process.argv[1],iss:"e2e",iat:1700000000,exp:4000000000});
  console.log(p+"."+createHmac("sha256",process.argv[2]).update(p).digest("base64url"))' "$1" "$jwt_secret"; }
anon="$(token anon)"; service="$(token service_role)"
run() { docker run -d --network host --name "$@" >/dev/null; }
wait_for() { for _ in $(seq 120); do "${@:2}" >/dev/null 2>&1 && return; sleep 0.5; done; echo "$1 did not start" >&2; docker logs --tail 30 "$prefix-$1" >&2; exit 1; }

# These ports are in the range Linux hands out to outgoing connections, so one of
# them could already be taken when its service starts. Keep the range for the stack.
if [[ "$(uname)" == Linux ]]; then
  reserved="$(cat /proc/sys/net/ipv4/ip_local_reserved_ports)"
  reserve=(sysctl -qw "net.ipv4.ip_local_reserved_ports=${reserved:+$reserved,}55421-55499")
  [[ $EUID == 0 ]] || reserve=(sudo -n "${reserve[@]}")
  "${reserve[@]}" || echo "Could not reserve ports 55421-55499; a start may fail if one is in use." >&2
fi

run "$prefix-db" -e POSTGRES_PASSWORD=e2e --tmpfs /var/lib/postgresql/data postgres:17 -c port=$PGPORT -c listen_addresses=127.0.0.1 -c fsync=off -c wal_level=logical
wait_for db psql -c 'select 1'

# Auth and Storage own their schemas, as in the hosted platform; the rest is a stand-in.
psql -q -v ON_ERROR_STOP=1 -f scripts/release/rehearsal/platform-roles.sql
psql -q -v ON_ERROR_STOP=1 -c "alter role authenticator login password 'e2e' noinherit" -c "grant anon,authenticated,service_role to authenticator" \
  -c "create schema auth" -c "create schema storage" -c "create role supabase_storage_admin login superuser password 'e2e'"
auth_env=(-e GOTRUE_API_HOST=127.0.0.1 -e PORT=55499 -e API_EXTERNAL_URL=$api/auth/v1 -e GOTRUE_DB_DRIVER=postgres
  -e "GOTRUE_DB_DATABASE_URL=postgres://postgres:e2e@127.0.0.1:$PGPORT/postgres?search_path=auth&sslmode=disable"
  -e GOTRUE_SITE_URL=$api -e GOTRUE_JWT_SECRET=$jwt_secret -e GOTRUE_JWT_AUD=authenticated -e GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated
  -e GOTRUE_JWT_ADMIN_ROLES=service_role -e GOTRUE_JWT_EXP=3600 -e GOTRUE_EXTERNAL_EMAIL_ENABLED=true -e GOTRUE_MAILER_AUTOCONFIRM=true -e GOTRUE_LOG_LEVEL=warn)
run "$prefix-auth" "${auth_env[@]}" supabase/gotrue:v2.180.0
run "$prefix-storage" -e SERVER_HOST=127.0.0.1 -e SERVER_PORT=55450 -e SERVER_ADMIN_PORT=55451 -e ANON_KEY="$anon" -e SERVICE_KEY="$service" -e AUTH_JWT_SECRET=$jwt_secret \
  -e DATABASE_URL="postgres://supabase_storage_admin:e2e@127.0.0.1:$PGPORT/postgres" -e DB_INSTALL_ROLES=false -e STORAGE_BACKEND=file -e FILE_STORAGE_BACKEND_PATH=/tmp/storage \
  -e TENANT_ID=e2e -e REGION=local -e GLOBAL_S3_BUCKET=e2e -e FILE_SIZE_LIMIT=52428800 -e ENABLE_IMAGE_TRANSFORMATION=false supabase/storage-api:v1.29.0
wait_for auth curl -fsS http://127.0.0.1:55499/health
wait_for storage curl -fsS http://127.0.0.1:55450/status
# Same access as the hosted platform: row policies decide who reads each file.
psql -q -v ON_ERROR_STOP=1 -c "grant usage on schema storage to anon,authenticated,service_role" -c "grant all on storage.buckets,storage.objects to anon,authenticated,service_role"

PLATFORM_SCHEMAS_READY=1 bash scripts/release/build-production-rehearsal.sh
while IFS=$'\t' read -r file action _; do
  [[ "$action" == APPLY || "$action" == ONCE || "$action" == REPEAT ]] || continue
  psql -q -v ON_ERROR_STOP=1 -f "supabase/migrations/$file" >/dev/null || { echo "Release failed at $file" >&2; exit 1; }
done < scripts/release/manifest.tsv

run "$prefix-rest" -e PGRST_SERVER_HOST=127.0.0.1 -e PGRST_SERVER_PORT=55430 -e PGRST_DB_URI="postgres://authenticator:e2e@127.0.0.1:$PGPORT/postgres" \
  -e PGRST_DB_SCHEMAS=public -e PGRST_DB_EXTRA_SEARCH_PATH=public,extensions -e PGRST_DB_ANON_ROLE=anon -e PGRST_JWT_SECRET=$jwt_secret postgrest/postgrest:${POSTGREST_VERSION:-v12.2.12}
run "$prefix-gateway" -v "$PWD/e2e/Caddyfile:/etc/caddy/Caddyfile:ro" caddy:2-alpine
wait_for rest curl -fsS -H "apikey: $anon" $api/rest/v1/business_categories?limit=1

cat > e2e/.env <<ENV
NEXT_PUBLIC_SUPABASE_URL=$api
NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=$anon
SUPABASE_SERVICE_ROLE_KEY=$service
DATABASE_URL=postgresql://postgres:e2e@127.0.0.1:$PGPORT/postgres
DATABASE_SSL=disable
NEXT_PUBLIC_SITE_URL=$api
ENV
echo "PASS: local stack ready at $api"
