#!/usr/bin/env bash

set -Eeuo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd -- "$script_dir/.." && pwd -P)"
script_path="$repo_root/scripts/ci_checks.sh"

required_files=(
  ".gitignore"
  "README.md"
  "AGENTS.md"
  "PROJECT_CHARTER.md"
  "PROJECT_REQUIREMENTS.md"
  "MASTER_PLAN.md"
  "TASK_BACKLOG.md"
  "docs/requirements/TRACEABILITY.md"
  "scripts/ci_checks.sh"
)

required_directories=(
  "docs/requirements"
  "scripts"
)

ignored_paths=(
  ".env"
  ".env.local"
  ".env.production"
  "build/ci-output"
  "apps/client/build/ci-output"
  "services/api/build/ci-output"
  "apps/client/.dart_tool/package_config.json"
  "services/api/.dart_tool/package_config.json"
  "shared/ci-fixture"
)

self_test_tmpdir=""

fail() {
  printf 'FAIL: %s\n' "$1" >&2
}

cleanup_self_test() {
  if [[ -n "$self_test_tmpdir" && -d "$self_test_tmpdir" ]]; then
    rm -rf -- "$self_test_tmpdir"
  fi
}

trap cleanup_self_test EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

check_required_layout() {
  local root="$1"
  local relative_path
  local failed=0

  for relative_path in "${required_files[@]}"; do
    if [[ ! -f "$root/$relative_path" ]]; then
      printf 'Missing required file: %s\n' "$relative_path" >&2
      failed=1
    fi
  done

  for relative_path in "${required_directories[@]}"; do
    if [[ ! -d "$root/$relative_path" ]]; then
      printf 'Missing required directory: %s\n' "$relative_path" >&2
      failed=1
    fi
  done

  return "$failed"
}

check_ignore_rules() {
  local relative_path
  local failed=0

  if ! git -C "$repo_root" rev-parse --show-toplevel >/dev/null 2>&1; then
    fail "repository checks must run inside a Git checkout"
    return 1
  fi

  for relative_path in "${ignored_paths[@]}"; do
    if ! git -C "$repo_root" check-ignore --quiet -- "$relative_path"; then
      printf 'Path is not protected by .gitignore: %s\n' "$relative_path" >&2
      failed=1
    fi
  done

  return "$failed"
}

run_repository_checks() {
  local failed=0

  if ! bash -n "$script_path"; then
    fail "scripts/ci_checks.sh has a shell syntax error"
    failed=1
  else
    printf 'PASS: shell syntax\n'
  fi

  if check_required_layout "$repo_root"; then
    printf 'PASS: required repository layout\n'
  else
    failed=1
  fi

  if check_ignore_rules; then
    printf 'PASS: .gitignore protects local secrets and generated paths\n'
  else
    failed=1
  fi

  return "$failed"
}

run_negative_fixture_test() {
  local relative_path
  local parent_dir
  local error_log
  local expected_missing="TASK_BACKLOG.md"

  self_test_tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/deliverymarketplace-ci-checks.XXXXXX")" || {
    fail "could not create temporary self-test fixture"
    return 1
  }

  mkdir -p -- "$self_test_tmpdir/docs/requirements" "$self_test_tmpdir/scripts"

  for relative_path in "${required_files[@]}"; do
    [[ "$relative_path" == "$expected_missing" ]] && continue
    parent_dir="$(dirname -- "$relative_path")"
    mkdir -p -- "$self_test_tmpdir/$parent_dir"
    : > "$self_test_tmpdir/$relative_path"
  done

  error_log="$self_test_tmpdir/check.stderr"
  if check_required_layout "$self_test_tmpdir" 2>"$error_log"; then
    fail "negative fixture was incorrectly accepted"
    return 1
  fi

  if ! grep -Fqx "Missing required file: $expected_missing" "$error_log"; then
    fail "negative fixture failed for an unexpected reason"
    cat "$error_log" >&2
    return 1
  fi

  printf 'PASS: invalid temporary fixture was rejected\n'
}

usage() {
  printf 'Usage: bash scripts/ci_checks.sh [--self-test]\n' >&2
}

case "${1:-}" in
  "")
    if [[ "$#" -ne 0 ]]; then
      usage
      exit 2
    fi
    if ! run_repository_checks; then
      exit 1
    fi
    ;;
  --self-test)
    if [[ "$#" -ne 1 ]]; then
      usage
      exit 2
    fi
    run_negative_fixture_test
    ;;
  *)
    usage
    exit 2
    ;;
esac
