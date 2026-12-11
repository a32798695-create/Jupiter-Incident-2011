#!/usr/bin/env python3
"""Audio QA: decodes every registered file and checks duration, sample peak, loudness and
loop seams; optionally renders a spectrogram contact sheet.

Usage (from the project root):
	python3 tools/audio/audio_qa.py [--json OUT.json] [--sheet OUT.png ids...]
Exit code 1 when a hard check fails (missing file, peak > -1 dBFS, broken loop seam).
"""
from __future__ import annotations

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402

import bank  # noqa: E402
import dsp  # noqa: E402
import sfx  # noqa: E402,F401
import voices  # noqa: E402,F401
import music  # noqa: E402,F401


def seam_metrics(x: np.ndarray) -> tuple[float, float]:
	"""Returns (jump_ratio, level_ratio) at the loop point (wrap end -> start).
	jump_ratio: |x[0]-x[-1]| relative to the 99.9th percentile sample-to-sample step (< ~1.5 = no click).
	level_ratio: 10 ms RMS-envelope step across the seam relative to the 99th percentile of envelope
	steps elsewhere in the file (< ~1.5 = the seam is no more abrupt than the content itself)."""
	from scipy.ndimage import uniform_filter1d
	m = x.mean(axis=0)
	d = np.abs(np.diff(m))
	ref = np.percentile(d, 99.9) + 1e-9
	jump = abs(m[0] - m[-1]) / ref
	w = dsp.ns(0.01)
	env = 20 * np.log10(np.sqrt(np.maximum(uniform_filter1d(m ** 2, w, mode="wrap"), 0.0)) + 1e-6)
	frames = env[::w]
	steps = np.abs(np.diff(np.concatenate([frames, frames[:1]])))
	seam = steps[-1]
	return float(jump), float(seam / (np.percentile(steps[:-1], 99) + 1e-6))


def main() -> int:
	ap = argparse.ArgumentParser()
	ap.add_argument("--json", default="")
	ap.add_argument("--sheet", default="")
	ap.add_argument("ids", nargs="*")
	a = ap.parse_args()
	rows = []
	fails = 0
	total = 0
	for sid in sorted(bank.REG):
		e = bank.REG[sid]
		for res in bank.files_for(sid):
			path = os.path.join(ROOT, res[len("res://"):])
			if not os.path.exists(path):
				print(f"MISSING {res}")
				fails += 1
				continue
			total += os.path.getsize(path)
			x = dsp.read_audio(path)
			dur = x.shape[1] / dsp.SR
			pk = dsp.peak_db(x)
			lufs = dsp.integrated_lufs(x if x.shape[0] == 2 else x[0])
			mom = dsp.max_momentary(x if x.shape[0] == 2 else x[0])
			row = {"id": sid, "file": res, "dur": round(dur, 3), "ch": int(x.shape[0]), "peak_db": round(pk, 2),
				"lufs": round(lufs, 1), "max_momentary": round(mom, 1), "loop": e["loop"]}
			flag = ""
			if pk > -1.0 and not e["file"]:
				flag += " PEAK>-1dBFS"
				fails += 1
			if e["loop"]:
				jr, ls = seam_metrics(x)
				row["seam_jump"] = round(jr, 2)
				row["seam_level_db"] = round(ls, 2)
				if jr > 3.0:
					flag += " SEAM-CLICK"
					fails += 1
				elif ls > 2.0:
					flag += " (note: abrupt onset at loop start - check it is musical)"
			row["flag"] = flag.strip()
			rows.append(row)
			seam = f" seam jump {row['seam_jump']:.2f} env {row['seam_level_db']:.2f}" if e["loop"] else ""
			print(f"{res[len('res://assets/audio/'):]:34s} {dur:6.2f}s ch{x.shape[0]} peak {pk:6.2f} LUFS {lufs:6.1f} "
				f"mom {mom:6.1f}{seam} {flag}")
	print(f"TOTAL {len(rows)} files, {total / 1e6:.2f} MB, {fails} failures")
	if a.json:
		with open(a.json, "w") as f:
			json.dump(rows, f, indent=1)
	if a.sheet:
		render_sheet(a.sheet, a.ids or ["key_voice", "blaster_fire", "siren", "hull_breach", "music_combat", "vo_intruders"])
	return 1 if fails else 0


def render_sheet(out: str, ids: list[str]) -> None:
	from PIL import Image, ImageDraw
	from scipy import signal
	tiles = []
	for sid in ids:
		res = bank.files_for(sid)[0]
		x = dsp.read_audio(os.path.join(ROOT, res[len("res://"):])).mean(axis=0)
		x = x[: dsp.ns(12.0)]
		f, t, S = signal.spectrogram(x, dsp.SR, nperseg=1024, noverlap=768)
		S = 10 * np.log10(S + 1e-12)
		S = np.clip((S - (S.max() - 80)) / 80, 0, 1)
		img = (np.flipud(S[: 372]) * 255).astype(np.uint8)  # up to ~16 kHz
		im = Image.fromarray(img).resize((400, 150))
		im = im.convert("RGB")
		ImageDraw.Draw(im).text((4, 2), f"{sid} ({len(x) / dsp.SR:.1f}s)", fill=(255, 255, 0))
		tiles.append(im)
	cols = 2
	rows = (len(tiles) + cols - 1) // cols
	sheet = Image.new("RGB", (400 * cols, 150 * rows))
	for i, im in enumerate(tiles):
		sheet.paste(im, ((i % cols) * 400, (i // cols) * 150))
	sheet.save(out)


if __name__ == "__main__":
	sys.exit(main())
