#!/usr/bin/env bash
# Lead capture helper: renders a scene with Movie Maker mode (deterministic)
# and keeps every Nth frame for review.
# Usage: tests/lead/capture.sh <scene.tscn> <out_dir> <seconds> [fps] [res WxH] [extra user args...]
set -euo pipefail
SCENE="$1"; OUT="$2"; SECS="$3"; FPS="${4:-10}"; RES="${5:-1280x720}"; shift $(( $# < 5 ? $# : 5 ))
mkdir -p "$OUT"
rm -f "$OUT"/f*.png "$OUT"/f.wav
FRAMES=$(python3 -c "print(int(float('$SECS')*int('$FPS')))")
cd "$(dirname "$0")/../.."
xvfb-run -a -s "-screen 0 2560x1440x24" godot --path . --rendering-method mobile \
  --resolution "$RES" --write-movie "$OUT/f.png" --fixed-fps "$FPS" --quit-after "$FRAMES" \
  "$SCENE" -- "$@" 2>&1 | grep -vE "ALSA|audio_driver|dummy driver|init_output_device|^\s+at: |^\s*$" | tail -40
ls "$OUT" | wc -l
