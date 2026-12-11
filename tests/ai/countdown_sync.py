#!/usr/bin/env python3
"""Verifies the launch countdown sync from a movie-maker render of
tests/ai/countdown_sync_test.tscn (only the Voice bus audible).
Audio: onsets of the user's countdown in f.wav. Video: first frame where the big
white digit appears (white pixel count jump in the centre crop of f*.png).
Pass: every digit appears within one frame of its audio onset, and the audio
onsets match the expected 0.08/0.94/1.78/2.76 s spacing."""
import glob, sys
import numpy as np
from scipy.io import wavfile
from PIL import Image

d = sys.argv[1]
fps = float(sys.argv[2]) if len(sys.argv) > 2 else 24.0
EXP = [0.08, 0.94, 1.78, 2.76]

sr, x = wavfile.read(f"{d}/f.wav")
x = x.astype(np.float64)
if x.ndim > 1:
    x = x.mean(axis=1)
x /= max(1.0, np.abs(x).max())
hop = int(sr * 0.005)
env = np.array([np.sqrt(np.mean(x[i:i + hop] ** 2)) for i in range(0, len(x) - hop, hop)])
thr = max(env.max() * 0.08, 1e-4)
onsets = []
quiet = 0
for i, e in enumerate(env):
    if e < thr * 0.5:
        quiet += 1
    elif e >= thr and quiet >= 16:  # >= 80 ms of quiet before a word
        # refine: walk back to where the envelope first rose above 25 % of thr
        j = i
        while j > 0 and env[j - 1] > thr * 0.25:
            j -= 1
        onsets.append(j * hop / sr)
        quiet = 0
    if e >= thr:
        quiet = 0
onsets = onsets[:4]

frames = sorted(glob.glob(f"{d}/f*.png"))
counts = []
for f in frames:
    im = np.asarray(Image.open(f).convert("RGB")).astype(np.int32)
    h, w, _ = im.shape
    c = im[int(h * 0.3):int(h * 0.72), int(w * 0.38):int(w * 0.62)]
    counts.append(int(((c[..., 0] > 225) & (c[..., 1] > 200) & (c[..., 2] > 150)).sum()))
counts = np.array(counts)
# For each audio onset, the digit is the largest jump of white pixels within
# +-4 frames of it (digits pop in at full opacity on their trigger frame).
appear = []
for o in onsets:
    c = int(round(o * fps))
    lo, hi = max(1, c - 4), min(len(counts) - 1, c + 4)
    jumps = [(counts[k] - counts[k - 1], k) for k in range(lo, hi + 1)]
    best = max(jumps)
    appear.append(best[1] if best[0] > 0 else -1)

print("audio onsets (s):", ["%.3f" % o for o in onsets])
if onsets:
    print("relative to first:", ["%.3f" % (o - onsets[0] + EXP[0]) for o in onsets])
print("digit frames:", appear, "->", ["%.3f s" % (a / fps) for a in appear])
ok = len(onsets) == 4 and len(appear) == 4 and min(appear) >= 0
if ok:
    for i in range(4):
        diff = appear[i] / fps - onsets[i]
        rel = onsets[i] - onsets[0] - (EXP[i] - EXP[0])
        print("  %s: onset %.3f s, digit %.3f s, diff %+.3f s (%+.2f frames), spacing err %+.3f s"
              % (["3", "2", "1", "GO"][i], onsets[i], appear[i] / fps, diff, diff * fps, rel))
        if abs(diff) > 1.0 / fps + 0.002 or abs(rel) > 0.03:
            ok = False
print("COUNTDOWN SYNC:", "PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
