#!/usr/bin/env bash
# Runs the headless rule tests. Usage: tools/test/run.sh [path to godot]
set -uo pipefail
cd "$(dirname "$0")/../.."
GODOT="${1:-${GODOT:-godot}}"
"$GODOT" --headless --path . --script tools/test/run_tests.gd 2>&1 \
	| grep -v "^$\|Leaked\|leaked\|ObjectDB\|^ *at: \|resources still\|PagedAllocator"
exit "${PIPESTATUS[0]}"
