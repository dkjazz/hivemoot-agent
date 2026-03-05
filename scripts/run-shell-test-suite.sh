#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

declare -a tests=()
while IFS= read -r test_script; do
  tests+=("$test_script")
done < <(find "${SCRIPT_DIR}" -maxdepth 1 -type f -name 'test-*.sh' | sort)

if [ "${#tests[@]}" -eq 0 ]; then
  echo "No shell test scripts found under ${SCRIPT_DIR}" >&2
  exit 1
fi

for test_script in "${tests[@]}"; do
  test_name="$(basename "$test_script")"
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::group::${test_name}"
  fi

  echo "Running ${test_name}"
  bash "$test_script"

  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::endgroup::"
  fi
done

echo "PASS: shell test suite (${#tests[@]} scripts)"
