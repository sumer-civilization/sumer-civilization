#!/usr/bin/env bash
# Runs the headless test suite. Usage: tools/test.sh [name-filter]
#   tools/test.sh             -> every tests/test_*.gd
#   tools/test.sh hydrology   -> only test files whose name contains "hydrology"
# Fails on test failures and on any GDScript runtime/parse error printed during the run
# (a script error aborts a test method silently, so the output is scanned for them).
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/godot_env.sh"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
"$GODOT_BIN" --headless --path "$PROJECT_DIR" --script res://tests/run_tests.gd -- "$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if grep -qE "SCRIPT ERROR|Parse Error|Failed to load script" "$log"; then
	echo "FAILED: script errors were reported during the run." >&2
	status=1
fi
exit "$status"
