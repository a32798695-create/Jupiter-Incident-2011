#!/usr/bin/env bash
# Headless smoke runs of res://scenes/game/game.tscn at every start phase.
# Usage (from the project root): bash tests/gameplay/run_phase_smoke.sh [frames]
# Prints one line per phase and exits non-zero if any run logged an error.
set -u
FRAMES="${1:-900}"
FAIL=0
for PHASE in cruise orbit blackout invasion; do
	OUT="$(timeout 300 godot --headless --path . --quit-after "$FRAMES" res://scenes/game/game.tscn -- --start-phase="$PHASE" --skip-cutscenes 2>&1)"
	ERRS="$(printf '%s\n' "$OUT" | grep -E "SCRIPT ERROR|^ERROR|Parse Error" | grep -viE "alsa|audio driver|pulseaudio" || true)"
	if [ -n "$ERRS" ]; then
		echo "FAIL  start-phase=$PHASE"
		printf '%s\n' "$OUT" | grep -E "SCRIPT ERROR|^ERROR|Parse Error" -A4 | head -40
		FAIL=1
	else
		echo "PASS  start-phase=$PHASE ($FRAMES frames, no errors)"
	fi
done
exit $FAIL
