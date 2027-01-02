#!/usr/bin/env bash
# Run every check on a released copy of production and report all the failures.
#   check-released-copy.sh <url of a local database>
# Logs are public: only the message of an error is printed, never its context.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
url="${1:?database url}"
[[ "$url" == *@localhost:* || "$url" == *@127.0.0.1:* ]] || { echo "Refusing to run outside a local database." >&2; exit 1; }
failures=0
check() {
  local name="$1" output; shift
  if output="$("$@" 2>&1)"; then echo "PASS: $name"; return; fi
  failures=$((failures+1)); echo "::error::$name: $(grep -m1 -oE 'ERROR:.*' <<< "$output" | cut -c1-400)"
}
run=(psql "$url" -q -v ON_ERROR_STOP=1)
contract() { python3 scripts/release/app-database-contract.py | "${run[@]}"; }
check "release assertions" "${run[@]}" -f scripts/release/verify-release.sql
check "what the application calls" contract
for script in production-release-rehearsal production-release-functions production-release-partner-cycle renewals-documents-and-second-factor ecosystem-realignment; do
  check "$script" "${run[@]}" -f "scripts/ci/verify-$script.sql"
done
[[ "$failures" == 0 ]]
