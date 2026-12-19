#!/usr/bin/env bash

set -Eeuo pipefail

if [[ "$#" -ne 0 ]]; then
  printf 'Usage: scripts/validate_config.sh (configuration is read from the environment)\n' >&2
  exit 2
fi

errors=0

report_error() {
  printf 'Configuration error: %s\n' "$1" >&2
  errors=$((errors + 1))
}

app_env="${APP_ENV-}"
if [[ -z "$app_env" ]]; then
  report_error 'APP_ENV is required.'
elif [[ "$app_env" != 'dev' && "$app_env" != 'test' && "$app_env" != 'prod' ]]; then
  report_error 'APP_ENV must be dev, test, or prod.'
fi

api_base_url="${API_BASE_URL-}"
if [[ -z "$api_base_url" ]]; then
  report_error 'API_BASE_URL is required.'
else
  url_pattern='^https?://([[:alnum:]][[:alnum:].-]*)(:([0-9]{1,5}))?([/?#][^[:space:]]*)?$'
  if [[ ! "$api_base_url" =~ $url_pattern ]]; then
    report_error 'API_BASE_URL must be a public HTTP or HTTPS URL without credentials.'
  else
    url_host="${BASH_REMATCH[1]}"
    url_port="${BASH_REMATCH[3]-}"
    if [[ "$url_host" == *'..'* || "$url_host" == *'.-'* || "$url_host" == *'-.'* || "$url_host" == .* || "$url_host" == *. || "$url_host" == -* || "$url_host" == *- ]]; then
      report_error 'API_BASE_URL must include a valid public host.'
    fi
    if [[ -n "$url_port" ]]; then
      normalized_url_port="$url_port"
      while [[ "${#normalized_url_port}" -gt 1 && "${normalized_url_port:0:1}" == '0' ]]; do
        normalized_url_port="${normalized_url_port:1}"
      done
      if [[ "${#normalized_url_port}" -gt 5 ]] || (( 10#$normalized_url_port < 1 || 10#$normalized_url_port > 65535 )); then
        report_error 'API_BASE_URL port must be between 1 and 65535.'
      fi
    fi
  fi
fi

api_port="${API_PORT-}"
if [[ -z "$api_port" ]]; then
  report_error 'API_PORT is required.'
elif [[ ! "$api_port" =~ ^[0-9]+$ ]]; then
  report_error 'API_PORT must be an integer from 1 to 65535.'
else
  normalized_api_port="$api_port"
  while [[ "${#normalized_api_port}" -gt 1 && "${normalized_api_port:0:1}" == '0' ]]; do
    normalized_api_port="${normalized_api_port:1}"
  done
  if [[ "${#normalized_api_port}" -gt 5 ]] || (( 10#$normalized_api_port < 1 || 10#$normalized_api_port > 65535 )); then
    report_error 'API_PORT must be an integer from 1 to 65535.'
  fi
fi

if [[ "$errors" -gt 0 ]]; then
  exit 1
fi

printf 'Configuration is valid.\n'
