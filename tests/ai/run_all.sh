#!/usr/bin/env bash
# Runs every headless test of the AI/Cutscenes/Audio domain and prints a summary.
# Usage: tests/ai/run_all.sh   (from the project root)
set -u
G="godot --headless --path ."
pass=0; fail=0
run() {
	local name=$1; shift
	local out
	out=$(timeout 600 "$@" 2>&1)
	local code=$?
	local errs
	errs=$(echo "$out" | grep -E "SCRIPT ERROR|Parse Error|^ERROR:" | grep -vE "main_menu.tscn|triangulation failed" | head -3)
	# (triangulation: known UI-domain warning in ui_progress_bar_fx.gd shimmer, reported)
	if [ $code -eq 0 ] && [ -z "$errs" ]; then
		pass=$((pass+1)); echo "PASS  $name"
	else
		fail=$((fail+1)); echo "FAIL  $name (exit $code)"; echo "$out" | grep -E "FAIL|ERROR" | head -8
	fi
}
run "audio manager"        $G res://tests/ai/audio_manager_test.tscn
run "key arena"            $G --fixed-fps 60 res://tests/ai/key_arena_test.tscn
run "wave timeline"        $G --fixed-fps 60 res://tests/ai/wave_timeline_test.tscn
run "wave fallback ring"   $G --fixed-fps 60 res://tests/ai/wave_timeline_test.tscn -- --no-anchors
run "arrival overlay"      $G --fixed-fps 30 res://tests/ai/overlay_test.tscn
run "finale natural"       $G --fixed-fps 30 res://tests/ai/finale_test.tscn
run "finale skip"          $G --fixed-fps 30 res://tests/ai/finale_test.tscn -- --skip
run "launch (headless)"    $G --fixed-fps 30 --quit-after 660 res://scenes/cutscenes/cutscene_launch.tscn
run "audio QA"             python3 tools/audio/audio_qa.py
run "menu->launch->game->arrival->finale->menu"  $G res://tests/ai/menu_flow_test.tscn
run "same flow, Skip pressed"                    $G res://tests/ai/menu_flow_test.tscn -- --skip
echo "SUMMARY: $pass passed, $fail failed"
[ $fail -eq 0 ]
