#!/usr/bin/env bash

set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd -- "$script_dir/.." && pwd -P)"
compose_template="$repo_root/infra/foundation-smoke/compose.yaml"
compose_work_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/dme-foundation-smoke.XXXXXX")"
compose_file="$compose_work_dir/compose.yaml"
compose_project="delivery-t050-foundation-smoke-${BASHPID}"

choose_free_port() {
  python3 -c 'import socket; sock=socket.socket(); sock.bind(("127.0.0.1", 0)); print(sock.getsockname()[1]); sock.close()'
}

PGPORT="${FOUNDATION_PGPORT:-$(choose_free_port)}"
REDIS_PORT="${FOUNDATION_REDIS_PORT:-$(choose_free_port)}"
S3_PORT="${FOUNDATION_S3_PORT:-$(choose_free_port)}"
if [[ ! "$PGPORT" =~ ^[0-9]+$ || ! "$REDIS_PORT" =~ ^[0-9]+$ || ! "$S3_PORT" =~ ^[0-9]+$ ]]; then
  echo 'Foundation service ports must be numeric.' >&2
  exit 2
fi
sed \
  -e "s/127.0.0.1:25432:5432/127.0.0.1:${PGPORT}:5432/" \
  -e "s/127.0.0.1:26379:6379/127.0.0.1:${REDIS_PORT}:6379/" \
  -e "s/127.0.0.1:29090:9090/127.0.0.1:${S3_PORT}:9090/" \
  "$compose_template" >"$compose_file"

export PGHOST=127.0.0.1
export PGPORT
export PGDATABASE=delivery_t020_test
export PGUSER=delivery_t020_test
export PGPASSWORD=placeholder-t020-db-password
export PGSSLMODE=disable

export REDIS_HOST=127.0.0.1
export REDIS_PORT

export S3_ENDPOINT="http://127.0.0.1:$S3_PORT"
export S3_ACCESS_KEY_ID=placeholder-t020-access-key
export S3_SECRET_ACCESS_KEY=placeholder-t020-secret-key
export S3_BUCKET=delivery-t020-test
export S3_REGION=us-east-1
export S3_USE_PATH_STYLE=true
export STORE_MEDIA_MAX_BYTES=5242880
export STORE_MEDIA_ALLOWED_MIME_TYPES=image/jpeg,image/png,image/webp
export PRODUCT_MEDIA_MAX_INPUT_BYTES=5242880
export PRODUCT_MEDIA_ALLOWED_MIME_TYPES=image/jpeg,image/png,image/webp
export PRODUCT_MEDIA_MAX_DIMENSION=1600
export PRODUCT_MEDIA_JPEG_QUALITY=82
export PRODUCT_MEDIA_WEBP_QUALITY=82
export PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL=6
export NO_PROXY=localhost,127.0.0.1
export T050_COMPOSE_FILE="$compose_file"
export T050_COMPOSE_PROJECT="$compose_project"
export T050_API_PORT="${T050_API_PORT:-$(choose_free_port)}"

printf 'Foundation isolated project: %s\n' "$compose_project"
printf 'Foundation host ports: PostgreSQL=%s Redis=%s S3Mock=%s API=%s\n' \
  "$PGPORT" "$REDIS_PORT" "$S3_PORT" "$T050_API_PORT"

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

  printf '==> Cleanup test services\n'
  if docker compose -p "$compose_project" -f "$compose_file" down \
    --volumes --remove-orphans; then
    printf 'PASS: Cleanup test services\n'
  else
    printf 'FAIL: Cleanup test services\n' >&2
    if [[ "$status" -eq 0 ]]; then
      status=1
    fi
  fi

  rm -rf -- "$compose_work_dir"

  exit "$status"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

run_stage 'Start isolated PostgreSQL, Redis, and S3Mock services' \
  docker compose -p "$compose_project" -f "$compose_file" up --detach --wait

run_stage 'Confirm all service readiness states' \
  docker compose -p "$compose_project" -f "$compose_file" ps

run_stage 'Flutter integration smoke test' \
  bash -c 'cd -- "$1" && flutter pub get --enforce-lockfile && flutter test test/foundation_smoke_runner_test.dart --reporter expanded --dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false' \
  _ "$repo_root/apps/client"

run_stage 'Customer catalog Flutter integration test' \
  bash -c 'cd -- "$1" && flutter test test/customer_catalog_integration_runner_test.dart --reporter expanded --dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false' \
  _ "$repo_root/apps/client"

run_stage 'Dart API analysis' \
  bash -c 'cd -- "$1" && dart pub get --enforce-lockfile && dart analyze' \
  _ "$repo_root/services/api"

run_stage 'Dart API integration smoke test' \
  bash -c 'cd -- "$1" && dart test test/integration/foundation_smoke_test.dart --reporter expanded' \
  _ "$repo_root/services/api"

run_stage 'Product catalog PostgreSQL and HTTP integration test' \
  bash -c 'cd -- "$1" && dart test test/catalog/ --reporter expanded' \
  _ "$repo_root/services/api"

run_stage 'Customer catalog PostgreSQL and HTTP integration test' \
  bash -c 'cd -- "$1" && dart test test/integration/catalog/catalog_read_flow_test.dart --reporter expanded' \
  _ "$repo_root/services/api"

run_stage 'Store media S3 upload and authorization integration test' \
  bash -c 'cd -- "$1" && dart test test/media/store_media_http_test.dart --reporter expanded' \
  _ "$repo_root/services/api"

run_stage 'T050 real API and Flutter pricing/promotions integration gate' \
  bash "$repo_root/scripts/run_pricing_admin_integration_gate.sh"

run_stage 'T060 real API and Flutter customer journey integration gate' \
  env T060_COMPOSE_FILE="$compose_file" T060_COMPOSE_PROJECT="$compose_project" \
  bash "$repo_root/scripts/run_customer_journey_integration_gate.sh"
