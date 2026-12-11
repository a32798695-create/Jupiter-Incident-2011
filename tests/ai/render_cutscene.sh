#!/usr/bin/env bash
# Renders a cutscene with Godot's movie maker (fixed fps, PNG frames + WAV)
# and builds a downscaled contact sheet for review.
# Usage: tests/ai/render_cutscene.sh <res-relative scene> <seconds> <out_dir> [fps=24] [WxH=640x360] [every=12]
# Example: tests/ai/render_cutscene.sh scenes/cutscenes/cutscene_launch.tscn 21.6 /tmp/launch
set -euo pipefail
SCENE=$1; SECS=$2; OUT=$3; FPS=${4:-24}; RES=${5:-640x360}; EVERY=${6:-12}
mkdir -p "$OUT"
rm -f "$OUT"/f*.png "$OUT"/f.wav
FRAMES=$(python3 -c "print(int(round($SECS*$FPS)))")
xvfb-run -a -s "-screen 0 ${RES}x24" godot --path . --rendering-method mobile --resolution "$RES" \
	--write-movie "$OUT/f.png" --fixed-fps "$FPS" --quit-after "$FRAMES" "res://$SCENE" -- --cutscene-log \
	> "$OUT/log.txt" 2>&1 || true
N=$(ls "$OUT"/f*.png 2>/dev/null | wc -l)
COLS=7
ROWS=$(( (N / EVERY + COLS) / COLS ))
ffmpeg -loglevel error -y -framerate "$FPS" -i "$OUT/f%08d.png" \
	-vf "select='not(mod(n\,$EVERY))',scale=224:-1,drawtext=text='%{n}':x=4:y=4:fontsize=12:fontcolor=yellow,tile=${COLS}x${ROWS}" \
	-frames:v 1 "$OUT/sheet.png" 2>/dev/null || \
ffmpeg -loglevel error -y -framerate "$FPS" -i "$OUT/f%08d.png" \
	-vf "select='not(mod(n\,$EVERY))',scale=224:-1,tile=${COLS}x${ROWS}" -frames:v 1 "$OUT/sheet.png"
echo "frames=$N sheet=$OUT/sheet.png wav=$OUT/f.wav"
