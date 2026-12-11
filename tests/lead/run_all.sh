#!/usr/bin/env bash
# Runs every headless test suite of the project and prints a summary.
# Usage (from the project root): bash tests/lead/run_all.sh
# Needs Godot 4.7 as `godot` on PATH (override with GODOT=/path/to/godot).
set -u
G="${GODOT:-godot}"
LOG_DIR="${LOG_DIR:-$(mktemp -d)}"
pass=0
fail=0
failed=()

# Lines that are noise in a headless sandbox, not test failures.
NOISE="alsa|audio driver|pulseaudio|ERR_CANT_OPEN|leaked at exit|resources still in use at exit|at: (cleanup|clear)"

run() {
	local name=$1
	shift
	local log="$LOG_DIR/$(echo "$name" | tr ' /' '__').log"
	timeout 1200 "$@" >"$log" 2>&1
	local code=$?
	local errs
	errs=$(grep -E "SCRIPT ERROR|Parse Error|^ERROR:" "$log" | grep -vE "$NOISE" | head -3)
	if [ $code -eq 0 ] && [ -z "$errs" ]; then
		pass=$((pass + 1))
		echo "PASS  $name"
	else
		fail=$((fail + 1))
		failed+=("$name")
		echo "FAIL  $name (exit $code, log: $log)"
		[ -n "$errs" ] && echo "$errs" | sed 's/^/      /'
	fi
}

echo "== import"
run "import" "$G" --headless --path . --import

echo "== interior (ship, props, VFX)"
run "ship smoke" "$G" --headless --path . res://tests/interior/ship_smoke_test.tscn
run "food reach" "$G" --headless --path . res://tests/interior/food_reach_test.tscn
run "vfx" "$G" --headless --path . res://tests/interior/vfx_test.tscn

echo "== AI, cutscenes, audio"
run "ai suite" bash tests/ai/run_all.sh

echo "== UI"
for t in hud_test screens_test nav_guide_test overlay_test; do
	run "ui $t" "$G" --headless --path . "res://tests/ui/$t.tscn" -- --touch --no-save-settings
done

echo "== gameplay"
run "phase smoke" bash tests/gameplay/run_phase_smoke.sh 900
run "flow autotest" "$G" --headless --path . --fixed-fps 60 res://tests/gameplay/flow_autotest.tscn

echo "== whole game"
run "menu flow" "$G" --headless --path . res://tests/ai/menu_flow_test.tscn
run "menu flow (skip)" "$G" --headless --path . res://tests/ai/menu_flow_test.tscn -- --skip
run "all scenes" "$G" --headless --path . --script res://tests/lead/smoke_scenes.gd -- --frames=60

echo "SUMMARY: $pass passed, $fail failed (logs: $LOG_DIR)"
if [ $fail -gt 0 ]; then
	printf '  failed: %s\n' "${failed[@]}"
	exit 1
fi
