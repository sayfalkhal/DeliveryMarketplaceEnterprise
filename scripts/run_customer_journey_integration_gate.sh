#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd -- "$script_dir/.." && pwd -P)"
api_dir="$repo_root/services/api"
client_dir="$repo_root/apps/client"
compose_file="${T060_COMPOSE_FILE:-$repo_root/infra/foundation-smoke/compose.yaml}"
compose_project="${T060_COMPOSE_PROJECT:-delivery-t020-foundation-smoke}"
api_test="test/integration/t060_multi_store_cart_http_db_test.dart"
seed_test="test/integration/t060_seed.dart"
flutter_runner="test/customer_journey_integration_runner_test.dart"
runtime_image="delivery-marketplace-api:t060-${BASHPID}"
runtime_container="delivery-marketplace-api-t060-${BASHPID}"
api_port="${T060_API_PORT:-28443}"
work_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/dme-t060.XXXXXX")"
tls_dir="$work_dir/tls"
mkdir -m 0755 -- "$tls_dir"
proxy_ca_bundle="$work_dir/proxy-ca-bundle.pem"
session_dockerfile="$api_dir/Dockerfile"
proxy_ca_secret_args=()
fixture_file="$work_dir/fixture.json"
ca_file="$tls_dir/ca.pem"
server_key="$tls_dir/server.key"
server_csr="$tls_dir/server.csr"
server_cert="$tls_dir/server.pem"
cert_extensions="$tls_dir/server.ext"
api_url="https://127.0.0.1:$api_port"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
}

run_stage() {
  local label="$1"
  shift

  printf '==> %s\n' "$label"
  if "$@"; then
    printf 'PASS: %s\n' "$label"
  else
    local status=$?
    printf 'FAIL: %s (exit %s)\n' "$label" "$status" >&2
    return "$status"
  fi
}

cleanup() {
  local status=$?
  trap - EXIT INT TERM
  docker rm --force "$runtime_container" >/dev/null 2>&1 || true
  docker image rm --force "$runtime_image" >/dev/null 2>&1 || true
  rm -rf -- "$work_dir"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

for file in "$api_dir/$api_test" "$api_dir/$seed_test" "$client_dir/$flutter_runner"; do
  if [[ ! -f "$file" ]]; then
    fail "required T060 integration file is missing: ${file#"$repo_root/"}"
    exit 2
  fi
done

for variable in PGHOST PGPORT PGUSER PGPASSWORD PGSSLMODE S3_ENDPOINT S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY S3_BUCKET S3_REGION; do
  if [[ -z "${!variable:-}" ]]; then
    fail "missing synthetic integration setting: $variable"
    exit 2
  fi
done
if [[ "$PGSSLMODE" != disable ]]; then
  fail 'T060 local PostgreSQL fixture requires the explicitly isolated PGSSLMODE=disable service.'
  exit 2
fi
if [[ "$PGHOST" != 127.0.0.1 || "$S3_BUCKET" != delivery-t020-test ]]; then
  fail 'T060 requires loopback PostgreSQL and the dedicated delivery-t020-test S3Mock bucket.'
  exit 2
fi
if [[ "$S3_ENDPOINT" != http://127.0.0.1:* && "$S3_ENDPOINT" != http://localhost:* ]]; then
  fail 'T060 requires a loopback S3Mock endpoint.'
  exit 2
fi
if [[ ! "$api_port" =~ ^[0-9]+$ ]] || ((api_port < 1 || api_port > 65535)); then
  fail 'T060_API_PORT must be an integer from 1 to 65535.'
  exit 2
fi

recreate_t060_database() {
  docker compose -p "$compose_project" -f "$compose_file" exec -T postgres \
    psql -U "$PGUSER" -d postgres -v ON_ERROR_STOP=1 \
      -c 'DROP DATABASE IF EXISTS delivery_t060_test WITH (FORCE)' >/dev/null
  docker compose -p "$compose_project" -f "$compose_file" exec -T postgres \
    psql -U "$PGUSER" -d postgres -v ON_ERROR_STOP=1 \
      -c "CREATE DATABASE delivery_t060_test OWNER \"$PGUSER\""
}

run_stage 'Recreate disposable T060 PostgreSQL database' recreate_t060_database

export PGDATABASE=delivery_t060_test

run_stage 'Resolve API dependencies with the checked-in lockfile' \
  bash -c 'cd -- "$1" && dart pub get --enforce-lockfile' _ "$api_dir"

run_stage 'Run T060 real API/PostgreSQL integration flow' \
  bash -c 'cd -- "$1" && dart test --concurrency=1 "$2" --reporter expanded' \
  _ "$api_dir" "$api_test"

run_stage 'Run exact T058 checkout atomicity and T059 history/reorder regression tests' \
  bash -c 'cd -- "$1" && dart test --concurrency=1 test/checkout/customer_checkout_http_db_test.dart --reporter expanded' \
  _ "$api_dir"

run_stage 'Seed isolated synthetic customer, catalog, offer, and checkout fixture' \
  env T060_FIXTURE_OUTPUT="$fixture_file" \
    bash -c 'cd -- "$1" && dart run "$2"' _ "$api_dir" "$seed_test"
if [[ ! -s "$fixture_file" ]]; then
  fail 'T060 seed helper did not create its private fixture file.'
  exit 1
fi
chmod 0600 "$fixture_file"

run_stage 'Run actual S3 custom-cart image authorization regression' \
  bash -c 'cd -- "$1" && dart test --concurrency=1 test/cart/customer_custom_cart_http_db_test.dart --reporter expanded' \
  _ "$api_dir"

run_stage 'Generate short-lived test CA and localhost API certificate' bash -c '
  set -Eeuo pipefail
  tls_dir="$1"
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 \
    -subj "/CN=DeliveryMarketplace T060 test CA" \
    -keyout "$tls_dir/ca.key" -out "$tls_dir/ca.pem" >/dev/null 2>&1
  openssl req -newkey rsa:2048 -nodes \
    -subj "/CN=localhost" \
    -keyout "$tls_dir/server.key" -out "$tls_dir/server.csr" >/dev/null 2>&1
  cat >"$tls_dir/server.ext" <<"EOF"
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:localhost,IP:127.0.0.1
EOF
  openssl x509 -req -in "$tls_dir/server.csr" \
    -CA "$tls_dir/ca.pem" -CAkey "$tls_dir/ca.key" -CAcreateserial \
    -out "$tls_dir/server.pem" -days 1 -sha256 \
    -extfile "$tls_dir/server.ext" >/dev/null 2>&1
  chmod 0444 "$tls_dir/ca.pem" "$tls_dir/server.pem" "$tls_dir/server.key"
' _ "$tls_dir"

prepare_session_dockerfile() {
  if [[ -z "${CODEX_PROXY_CERT:-}" ]]; then
    printf 'No session proxy CA supplied; using the checked-in API Dockerfile.\n'
    return 0
  fi
  if [[ ! -r "$CODEX_PROXY_CERT" ]]; then
    fail 'CODEX_PROXY_CERT is set but unreadable; refusing to build with an incomplete HTTPS trust configuration.'
    return 2
  fi
  if [[ ! -r /etc/ssl/certs/ca-certificates.crt ]]; then
    fail 'The host system CA bundle is unavailable for the temporary Docker build.'
    return 2
  fi
  cat /etc/ssl/certs/ca-certificates.crt "$CODEX_PROXY_CERT" >"$proxy_ca_bundle"
  chmod 0600 "$proxy_ca_bundle"
  session_dockerfile="$work_dir/Dockerfile"
  {
    printf '# syntax=docker/dockerfile:1\n'
    sed \
      's|^RUN dart pub get$|RUN --mount=type=secret,id=proxy_ca,required=true dart --root-certs-file=/run/secrets/proxy_ca.pem pub get|' \
      "$api_dir/Dockerfile"
  } >"$session_dockerfile"
  if ! rg -q '^RUN --mount=type=secret,id=proxy_ca,required=true dart --root-certs-file=/run/secrets/proxy_ca\.pem pub get$' "$session_dockerfile"; then
    fail 'The API Dockerfile dependency step changed; refusing an unverified session build adaptation.'
    return 2
  fi
  proxy_ca_secret_args=(--secret "id=proxy_ca,src=$proxy_ca_bundle")
}

run_stage 'Prepare temporary Dockerfile and combined HTTPS CA bundle' prepare_session_dockerfile

run_stage 'Build compiled API runtime image' \
  docker build \
    "${proxy_ca_secret_args[@]}" \
    --build-arg HTTPS_PROXY \
    --build-arg HTTP_PROXY \
    --build-arg NO_PROXY \
    --build-arg https_proxy \
    --build-arg http_proxy \
    --build-arg no_proxy \
    --file "$session_dockerfile" \
    --tag "$runtime_image" \
    "$api_dir"

run_stage 'Start T060 API runtime over trusted TLS and isolated PostgreSQL' \
  docker run --detach --rm \
    --name "$runtime_container" \
    --network host \
    --volume "$tls_dir:/t060-tls:ro" \
    --env APP_ENV=test \
    --env "API_PORT=$api_port" \
    --env API_TLS_CERTIFICATE_CHAIN_FILE=/t060-tls/server.pem \
    --env API_TLS_PRIVATE_KEY_FILE=/t060-tls/server.key \
    --env API_ACCOUNT_RESOURCE_KEY=admin.accounts \
    --env API_ROLE_RESOURCE_KEY=admin.roles \
    --env API_AUDIT_EVENT_RESOURCE_KEY=admin.audit.events \
    --env OTP_DELIVERY_MODE=disabled \
    --env OTP_VALIDITY_SECONDS=300 \
    --env OTP_MAX_ATTEMPTS=5 \
    --env OTP_CODE_LENGTH=6 \
    --env OTP_RESEND_WINDOW_SECONDS=300 \
    --env OTP_RESEND_MAX_REQUESTS=3 \
    --env OTP_HMAC_KEY=test-only-t060-otp-hmac-key-not-for-production-0001 \
    --env CUSTOMER_ELIGIBLE_STATUS_KEYS=t060-fixture-customer-active \
    --env EMPLOYEE_ELIGIBLE_STATUS_KEYS=t060-fixture-staff-active \
    --env STAFF_LOGIN_MAX_ATTEMPTS=10 \
    --env STAFF_LOGIN_WINDOW_SECONDS=300 \
    --env STAFF_LOGIN_RATE_LIMIT_KEY=test-only-t060-staff-rate-limit-key-0001 \
    --env SESSION_TTL_SECONDS=3600 \
    --env SUSPICIOUS_AUDIT_OPERATION_KEYS=admin.account.credentials.set,admin.loyalty.program.enable \
    --env PGHOST --env PGPORT --env PGDATABASE --env PGUSER --env PGPASSWORD --env PGSSLMODE \
    --env S3_ENDPOINT --env S3_ACCESS_KEY_ID --env S3_SECRET_ACCESS_KEY --env S3_BUCKET --env S3_REGION --env S3_USE_PATH_STYLE \
    --env STORE_MEDIA_MAX_BYTES --env STORE_MEDIA_ALLOWED_MIME_TYPES \
    --env PRODUCT_MEDIA_MAX_INPUT_BYTES --env PRODUCT_MEDIA_ALLOWED_MIME_TYPES \
    --env PRODUCT_MEDIA_MAX_DIMENSION --env PRODUCT_MEDIA_JPEG_QUALITY \
    --env PRODUCT_MEDIA_WEBP_QUALITY --env PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL \
    "$runtime_image"

export T060_API_BASE_URL="$api_url"
export T060_TLS_CA="$ca_file"
export T060_FIXTURE_FILE="$fixture_file"

run_stage 'Wait for the TLS API to become ready' bash -c '
  set -Eeuo pipefail
  url="$1"
  ca="$2"
  for attempt in $(seq 1 60); do
    if curl --fail --silent --show-error --cacert "$ca" --max-time 2 "$url/health" >/dev/null; then
      exit 0
    fi
    sleep 1
  done
  echo "T060 API did not become ready over trusted TLS." >&2
  exit 1
' _ "$T060_API_BASE_URL" "$T060_TLS_CA"

run_stage 'Run W2 Flutter integration against the live API over TLS' \
  bash -c 'cd -- "$1" && flutter pub get --enforce-lockfile && flutter test --concurrency=1 "$2" --reporter expanded --dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false' \
  _ "$client_dir" "$flutter_runner"
