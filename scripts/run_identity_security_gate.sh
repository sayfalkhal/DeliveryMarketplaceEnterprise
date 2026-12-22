#!/usr/bin/env bash

set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd -- "$script_dir/.." && pwd -P)"
api_dir="$repo_root/services/api"
client_dir="$repo_root/apps/client"
api_test="test/integration/identity_security/identity_security_flow_test.dart"
flutter_test="test/identity_security_integration_runner_test.dart"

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

run_in_dir() {
  local directory="$1"
  shift
  (
    cd -- "$directory"
    "$@"
  )
}

for variable in PGHOST PGDATABASE PGUSER PGPASSWORD; do
  if [[ -z "${!variable:-}" ]]; then
    fail "missing synthetic PostgreSQL setting: $variable"
    exit 2
  fi
done

if [[ -z "${PGPORT:-}" ]]; then
  export PGPORT=5432
fi

case "${PGSSLMODE:-}" in
  disable|require)
    ;;
  *)
    fail 'PGSSLMODE must be set to disable or require for the isolated test service.'
    exit 2
    ;;
esac

if [[ ! -f "$api_dir/$api_test" ]]; then
  fail "missing W1 API integration test: services/api/$api_test"
  exit 2
fi

if [[ ! -f "$client_dir/$flutter_test" ]]; then
  fail "missing W2 Flutter integration runner: apps/client/$flutter_test"
  exit 2
fi

run_stage 'Verify secret scanner source-reference and rejection cases' \
  bash "$repo_root/scripts/check_public_secrets.sh" --self-test

run_stage 'Scan public files for secrets' \
  bash "$repo_root/scripts/check_public_secrets.sh"

run_stage 'Resolve Dart API dependencies' \
  run_in_dir "$api_dir" dart pub get --enforce-lockfile

run_stage 'Analyze Dart API sources and tests' \
  run_in_dir "$api_dir" dart analyze

run_stage 'Run real API and PostgreSQL identity/security flow' \
  run_in_dir "$api_dir" dart test --concurrency=1 "$api_test" --reporter expanded

run_stage 'Resolve Flutter client dependencies' \
  run_in_dir "$client_dir" flutter pub get --enforce-lockfile

run_stage 'Analyze Flutter client sources and tests' \
  run_in_dir "$client_dir" flutter analyze --no-fatal-infos

run_stage 'Run Flutter identity/security integration flow' \
  run_in_dir "$client_dir" flutter test --concurrency=1 "$flutter_test" \
    --reporter expanded \
    --dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false
