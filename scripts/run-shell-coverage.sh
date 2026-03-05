#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUTPUT_DIR="${1:-${SHELL_COVERAGE_OUTPUT_DIR:-${REPO_ROOT}/coverage/shell}}"
THRESHOLD="${SHELL_COVERAGE_THRESHOLD:-0.55}"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required to validate shell coverage." >&2
  exit 1
fi

declare -a tests=()
while IFS= read -r test_script; do
  tests+=("$test_script")
done < <(find "${SCRIPT_DIR}" -maxdepth 1 -type f -name 'test-*.sh' | sort)

if [ "${#tests[@]}" -eq 0 ]; then
  echo "No shell test scripts found under ${SCRIPT_DIR}" >&2
  exit 1
fi

tmp_dir="$(mktemp -d)"
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

bash_env_file="${tmp_dir}/bash_env.sh"
trace_file="${tmp_dir}/shell-trace.log"
wrapper_bin="${tmp_dir}/bin"
mkdir -p "$wrapper_bin"

cat > "$bash_env_file" <<'EOF_BASH_ENV'
if [ -n "${BASH_COVERAGE_TRACE_FILE:-}" ]; then
  exec 9>>"${BASH_COVERAGE_TRACE_FILE}"
  export BASH_XTRACEFD=9
  export PS4='+${BASH_SOURCE}:${LINENO}: '
  set -x
fi
EOF_BASH_ENV

cat > "${wrapper_bin}/env" <<'EOF_ENV_WRAPPER'
#!/usr/bin/env bash
set -euo pipefail

real_env="${REAL_ENV_BIN:-/usr/bin/env}"
if [ "${1:-}" = "-i" ] && [ -n "${BASH_ENV:-}" ] && [ -n "${BASH_COVERAGE_TRACE_FILE:-}" ]; then
  shift
  exec "$real_env" -i \
    BASH_ENV="${BASH_ENV}" \
    BASH_COVERAGE_TRACE_FILE="${BASH_COVERAGE_TRACE_FILE}" \
    "$@"
fi

exec "$real_env" "$@"
EOF_ENV_WRAPPER
chmod +x "${wrapper_bin}/env"

for test_script in "${tests[@]}"; do
  test_name="$(basename "${test_script%.sh}")"
  echo "Collecting coverage for ${test_name}"
  env \
    PATH="${wrapper_bin}:${PATH}" \
    BASH_ENV="$bash_env_file" \
    BASH_COVERAGE_TRACE_FILE="$trace_file" \
    bash "$test_script"
done

rm -rf "$OUTPUT_DIR"
mkdir -p "$OUTPUT_DIR"

python3 \
  "${SCRIPT_DIR}/check-shell-coverage.py" \
  "$trace_file" \
  "${REPO_ROOT}/scripts" \
  "$OUTPUT_DIR" \
  "$THRESHOLD"
