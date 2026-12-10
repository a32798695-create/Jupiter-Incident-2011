"""Music generators: a tiny synth + drum toolkit and the six compositions.

Loops are rendered on a circular timeline (every event and every reverb tail that
spills past the loop end wraps to the start), so the loop point is mathematically
seamless; master dynamics are processed on [x, x, x] and the middle copy is kept.
"""
from __future__ import annotations

import numpy as np

from bank import sound
from dsp import (SR, ns, taxis, curve, sine, saw, square, tri, supersaw, fm, white, pink, brown, lp, hp, bp, peak,
	shelf, reson, tv_filter, env_adsr, env_perc, fade, sat, limiter, compress, delay_fx, make_ir, convolve,
	convolve_circular, kick, metal_hit, formant_voice, place, pan, widen, stereoize, mono, loop_crossfade, db,
	integrated_lufs, chorus)

NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6, "G": 7, "G#": 8,
	"Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def m2f(m: float) -> float:
	return 440.0 * 2.0 ** ((m - 69) / 12.0)


def n2m(name: str) -> int:
	p = name[:-1]
	o = int(name[-1])
	return (o + 1) * 12 + NOTE[p]


def hz(name: str) -> float:
	return m2f(n2m(name))


def chord_hz(names: list[str]) -> list[float]:
	return [hz(x) for x in names]


# ============================================================================
#  Mixer
# ============================================================================
class Mix:
	def __init__(self, dur: float, loop: bool = False):
		self.n = ns(dur)
		self.loop = loop
		self.buses: dict[str, np.ndarray] = {}

	def bus(self, name: str) -> np.ndarray:
		if name not in self.buses:
			self.buses[name] = np.zeros((2, self.n))
		return self.buses[name]

	def add(self, bus: str, sig: np.ndarray, at: float, gain: float = 1.0, p: float = 0.0) -> None:
		if sig.ndim == 1:
			sig = pan(sig, p)
		elif p != 0.0:
			sig = sig * np.array([[min(1.0, 1.0 - p)], [min(1.0, 1.0 + p)]])
		place(self.bus(bus), sig, at, gain, wrap=self.loop)

	def render(self, sends: dict, target_lufs: float = -16.0, comp: tuple = (-14.0, 2.0, 15.0, 200.0),
			duck: dict | None = None) -> np.ndarray:
		"""sends: bus -> (ir, wet). duck: bus -> (trigger_bus, depth) sidechain-style pumping."""
		out = np.zeros((2, self.n))
		for name, x in self.buses.items():
			y = x
			if duck and name in duck:
				trig_name, depth = duck[name]
				if trig_name in self.buses:
					t = mono(self.buses[trig_name])
					env = np.abs(t)
					env = lp(np.concatenate([env, env]) if self.loop else env, 12.0, 1)
					env = env[self.n:] if self.loop else env
					env = env / (np.max(env) + 1e-9)
					y = y * (1.0 - depth * np.clip(env * 1.6, 0, 1))[None, :]
			if name in sends:
				irn, wet = sends[name]
				if self.loop:
					y = convolve_circular(y, irn, wet=wet, dry=1.0)
				else:
					y = convolve(y, irn, wet=wet, dry=1.0, tail=False)
			out += y
		if self.loop:
			big = np.concatenate([out, out, out], axis=1)
			big = compress(big, *comp)
			out = big[:, self.n:2 * self.n]
		else:
			out = compress(out, *comp)
		out = shelf(out, 80, 1.0, False)
		g = db(target_lufs - integrated_lufs(out))
		out = out * g
		if self.loop:
			big = np.concatenate([out, out, out], axis=1)
			out = limiter(big, -1.5, 4.0, 120.0)[:, self.n:2 * self.n]
		else:
			out = limiter(out, -1.5, 4.0, 120.0)
		return out


def loop_delay(x: np.ndarray, n: int, time_s: float, feedback: float, mix: float, lp_fc: float, loop: bool) -> np.ndarray:
	"""Ping-pong delay on a bus; in loop mode the echo tail wraps around to the start."""
	tail = 6.0 if loop else 0.0
	y = delay_fx(mono(x), time_s, feedback, mix, lp_fc, True, tail)
	out = y[:, :n].copy()
	if loop:
		rest = y[:, n:]
		pos = 0
		while pos < rest.shape[1]:
			take = min(n, rest.shape[1] - pos)
			out[:, :take] += rest[:, pos:pos + take]
			pos += take
	# keep the original stereo image of the dry part
	if x.ndim == 2:
		out += x - np.vstack([mono(x), mono(x)])
	return out


_IR: dict[str, np.ndarray] = {}


def mir(name: str) -> np.ndarray:
	if name not in _IR:
		r = np.random.default_rng(7000 + sum(map(ord, name)))
		if name == "hall":
			_IR[name] = make_ir(5.0, 3.8, r, predelay=0.03, lp_start=7500, lp_end=1500, early=18, early_span=0.09)
		elif name == "plate":
			_IR[name] = make_ir(2.6, 1.9, r, predelay=0.012, lp_start=10000, lp_end=3500, early=12, early_span=0.03)
		elif name == "room":
			_IR[name] = make_ir(1.2, 0.8, r, predelay=0.008, lp_start=8000, lp_end=2500, early=10, early_span=0.03)
		elif name == "space":
			_IR[name] = make_ir(8.0, 6.5, r, predelay=0.05, lp_start=6000, lp_end=900, early=8, early_span=0.15)
	return _IR[name]


# ============================================================================
#  Instruments (return mono or stereo arrays incl. release tails)
# ============================================================================
def pad(freqs, dur, r, cutoff=1600.0, attack=2.0, release=3.0, detune=0.14, voices=5, lfo=0.09, q=0.8, gain=0.25):
	n = ns(dur + release)
	ch = []
	t = taxis(n)
	for c in range(2):
		x = np.zeros(n)
		for f in freqs:
			x += supersaw(f, n, r, voices, detune)
		fc = cutoff * (1.0 + 0.3 * np.sin(2 * np.pi * lfo * t + r.random() * 6.28))
		x = tv_filter(x, fc, "lp", q, block=256)
		ch.append(x)
	env = env_adsr(n, attack, 1.5, 0.85, release)
	return np.vstack(ch) * env[None, :] * gain / np.sqrt(len(freqs))


def warm_pad(freqs, dur, r, cutoff=900.0, attack=2.5, release=3.5, gain=0.3):
	"""Softer pad: triangle + detuned saws, darker."""
	n = ns(dur + release)
	ch = []
	t = taxis(n)
	for c in range(2):
		x = np.zeros(n)
		for f in freqs:
			x += tri(f * (1 + 0.0015 * (c - 0.5)), n, r.random()) * 0.6
			x += saw(f * (1.0 + 0.003 * (c * 2 - 1)), n, r.random()) * 0.25
		x = tv_filter(x, cutoff * (1 + 0.2 * np.sin(2 * np.pi * 0.07 * t + c)), "lp", 0.7, block=256)
		ch.append(x)
	env = env_adsr(n, attack, 1.0, 0.9, release)
	return np.vstack(ch) * env[None, :] * gain / np.sqrt(len(freqs))


def choir(freqs, dur, r, vowel="a", attack=1.4, release=2.5, gain=0.35):
	n = ns(dur + release)
	t = taxis(n)
	ch = []
	for c in range(2):
		x = np.zeros(n)
		for f in freqs:
			for d in (-0.004, 0.0035):
				vib = 1.0 + 0.0045 * np.sin(2 * np.pi * (5.0 + r.random()) * t + r.random() * 6.28)
				x += formant_voice(f * (1 + d) * vib, n, vowel, r, breath=0.03)
		ch.append(x)
	env = env_adsr(n, attack, 1.0, 0.9, release)
	y = np.vstack(ch) * env[None, :]
	return y * gain / (np.max(np.abs(y)) + 1e-9)


def bell(f, dur, r, ratio=3.5, idx=2.2, gain=0.3):
	n = ns(dur)
	y = fm(f, ratio, curve([(0, idx), (dur * 0.5, 0.25)], n), n) * env_perc(n, 0.002, dur)
	y += sine(f * 2.0, n) * env_perc(n, 0.002, dur * 0.35) * 0.18
	y += sine(f * 0.5, n) * env_perc(n, 0.01, dur * 0.8) * 0.12
	return y * gain


def pluck(f, dur, r, bright=0.35, gain=0.3):
	n = ns(dur)
	t = taxis(n)
	y = np.zeros(n)
	kmax = int(min(28, (SR * 0.45) // f))
	for k in range(1, kmax + 1):
		tau = dur * 0.45 / (1.0 + k * bright)
		y += (1.0 / k) * np.exp(-t / tau) * np.sin(2 * np.pi * k * f * t + r.random() * 0.4)
	a = min(n, ns(0.003))
	y[:a] *= np.linspace(0, 1, a)
	return y * gain


def bass(f, dur, r, cut_hi=1600.0, cut_lo=220.0, decay=0.12, sub=0.6, drive=1.6, gain=0.4, release=0.03):
	n = ns(dur + release)
	t = taxis(n)
	x = saw(f, n) * 0.7 + square(f * 0.5, n, 0.5) * 0.25
	fc = cut_lo + (cut_hi - cut_lo) * np.exp(-t / decay)
	x = tv_filter(x, fc, "lp", 1.2, block=32)
	x += sine(f * 0.5 if f > 70 else f, n) * sub
	x = sat(x * drive, drive)
	env = env_adsr(n, 0.003, 0.05, 0.85, release)
	return x * env * gain


def brass(freqs, dur, r, attack=0.09, release=0.35, cut=2600.0, gain=0.3, vib=True):
	n = ns(dur + release)
	t = taxis(n)
	ch = []
	for c in range(2):
		x = np.zeros(n)
		for f in freqs:
			v = 1.0 + (0.004 * np.sin(2 * np.pi * 5.3 * t) * np.clip((t - 0.35) / 0.5, 0, 1) if vib else 0.0)
			x += saw(f * v * (1 + 0.0025 * (c * 2 - 1)), n, r.random()) + saw(f * v * (1 - 0.003), n, r.random()) * 0.6
		fc = 350 + (cut - 350) * np.clip(t / (attack * 3), 0, 1) ** 0.7 * (0.85 + 0.15 * np.exp(-t / 0.4))
		x = tv_filter(x, fc, "lp", 0.9, block=64)
		ch.append(x)
	env = env_adsr(n, attack, 0.3, 0.8, release)
	y = np.vstack(ch) * env[None, :]
	return sat(y * 0.5, 1.3) * gain / np.sqrt(len(freqs))


def lead(f, dur, r, cut=3200.0, gain=0.22, pw=0.35):
	n = ns(dur + 0.08)
	t = taxis(n)
	vib = 1.0 + 0.005 * np.sin(2 * np.pi * 5.5 * t) * np.clip((t - 0.2) / 0.3, 0, 1)
	x = square(f * vib, n, pw) * 0.6 + saw(f * vib * 1.004, n) * 0.5
	fc = 600 + cut * np.exp(-t / 0.18) + 900
	x = tv_filter(x, fc, "lp", 1.4, block=32)
	return x * env_adsr(n, 0.004, 0.1, 0.7, 0.08) * gain


def strings_ost(f, dur, r, gain=0.22):
	"""Short bowed ostinato note."""
	n = ns(dur + 0.12)
	x = saw(f, n, r.random()) + saw(f * 1.004, n, r.random()) * 0.8 + saw(f * 0.998, n, r.random()) * 0.7
	t = taxis(n)
	x = tv_filter(x, 900 + 2600 * np.exp(-t / 0.08), "lp", 0.8, block=32)
	return x * env_adsr(n, 0.008, 0.06, 0.6, 0.1) * gain


# ---------------------------------------------------------------- drums / fx
def dr_kick(r, gain=1.0, punch=1.0):
	n = ns(0.5)
	k = kick(n, 160 * punch, 46, 0.035, 0.38, 0.45, r)
	return sat(k * 1.5, 1.5) * gain


def dr_snare(r, gain=1.0):
	n = ns(0.4)
	t = taxis(n)
	tone = sine(curve([(0, 240), (0.05, 180)], n), n) * env_perc(n, 0.001, 0.12) * 0.7
	nz = bp(white(n, r), 1500, 8000) * env_perc(n, 0.001, 0.2) * 0.9
	body = lp(white(n, r), 3000) * env_perc(n, 0.0005, 0.05) * 0.5
	return sat((tone + nz + body) * 1.2, 1.4) * gain


def dr_hat(r, open_=False, gain=1.0):
	n = ns(0.35 if open_ else 0.06)
	metal = np.zeros(n)
	for f in (205.3, 304.4, 369.6, 522.7, 540.0, 800.0):
		metal += square(f * 1.05, n, 0.5)
	x = hp(metal * 0.3 + white(n, r), 7000)
	return x * env_perc(n, 0.0005, 0.3 if open_ else 0.045) * 0.5 * gain


def dr_clap(r, gain=1.0):
	n = ns(0.35)
	x = np.zeros(n)
	for i, dt in enumerate((0.0, 0.011, 0.022)):
		m = ns(0.02)
		place(x, bp(white(m, r), 900, 5000) * env_perc(m, 0.0005, 0.012), dt)
	x += bp(white(n, r), 900, 4000) * env_perc(n, 0.02, 0.2) * 0.5
	return x * gain


def dr_tom(r, f=110.0, gain=1.0):
	n = ns(0.6)
	x = sine(curve([(0, f * 1.7), (0.08, f)], n, "exp"), n) * env_perc(n, 0.001, 0.45)
	x += lp(white(n, r), 2000) * env_perc(n, 0.0005, 0.04) * 0.4
	return sat(x * 1.3, 1.3) * gain


def dr_taiko(r, gain=1.0):
	n = ns(1.2)
	x = sine(curve([(0, 105), (0.12, 58)], n, "exp"), n) * env_perc(n, 0.001, 0.9)
	x += sine(curve([(0, 180), (0.1, 120)], n, "exp"), n) * env_perc(n, 0.001, 0.25) * 0.4
	x += lp(white(n, r), 1500) * env_perc(n, 0.0005, 0.06) * 0.6
	return sat(x * 1.5, 1.4) * gain


def dr_timpani(r, f=73.4, gain=1.0, dur=2.5):
	n = ns(dur)
	x = np.zeros(n)
	for ratio, a, d in ((1.0, 1.0, dur), (1.5, 0.45, dur * 0.6), (1.99, 0.3, dur * 0.45), (2.44, 0.18, dur * 0.3)):
		x += sine(curve([(0, f * ratio * 1.02), (0.15, f * ratio)], n), n) * env_perc(n, 0.002, d) * a
	x += lp(white(n, r), 1200) * env_perc(n, 0.0005, 0.05) * 0.5
	return x * gain * 0.6


def dr_crash(r, dur=3.0, gain=1.0):
	n = ns(dur)
	metal = np.zeros(n)
	for f in (311.0, 433.0, 587.0, 749.0, 1013.0, 1291.0):
		metal += square(f * (1 + 0.01 * r.random()), n, 0.5)
	x = hp(white(n, r) * 0.8 + metal * 0.15, 3500)
	x = tv_filter(x, curve([(0, 16000), (dur, 5000)], n, "exp"), "lp", 0.7, block=256)
	return x * env_perc(n, 0.001, dur) * 0.6 * gain


def fx_riser(dur, r, gain=1.0, f0=300.0, f1=6000.0):
	n = ns(dur)
	x = tv_filter(white(n, r), curve([(0, f0), (dur, f1)], n, "exp"), "bp", 2.0) * curve([(0, 0.0), (dur, 1.0)], n) ** 2
	tone = saw(curve([(0, 110), (dur, 440)], n, "exp"), n) * curve([(0, 0.0), (dur, 0.25)], n) ** 2
	return (x + lp(tone, 3000)) * gain


def fx_impact(r, gain=1.0):
	n = ns(3.0)
	sub = sat(sine(curve([(0, 90), (0.9, 32)], n, "exp"), n) * env_perc(n, 0.002, 2.2) * 1.5, 1.4)
	nz = lp(white(n, r), 2500) * env_perc(n, 0.001, 0.5)
	return (sub + nz * 0.6) * gain


def fx_rev_cymbal(dur, r, gain=1.0):
	return dr_crash(r, dur, gain)[::-1].copy()


def heart(r, gain=1.0):
	n = ns(0.6)
	out = np.zeros(n)
	for t0, f, g in ((0.0, 62.0, 1.0), (0.29, 74.0, 0.62)):
		m = ns(0.3)
		b = sine(curve([(0, f), (0.06, f * 0.68)], m), m) * env_perc(m, 0.004, 0.16)
		b += lp(white(m, r), 180) * env_perc(m, 0.002, 0.05) * 0.8
		place(out, lp(sat(b * 2.2, 2.0), 900) * g, t0)
	return out * gain


# ============================================================================
#  Compositions
# ============================================================================
@sound("music_menu", folder="music", bus="Music", kind="music", loop=True, mode="lufs", target=-16, stereo=True,
	bitrate=112, pitch_var=0.0, prio=10, poly=1)
def music_menu(r, v):
	L = 96.0
	mx = Mix(L, loop=True)
	prog = [
		["A2", "E3", "B3", "C4", "G4"], ["F2", "C3", "E3", "A3", "G4"], ["C3", "G3", "B3", "E4", "D5"],
		["E2", "B2", "G3", "D4", "F#4"], ["A2", "E3", "B3", "C4", "E4"], ["F2", "C3", "A3", "E4", "G4"],
		["D2", "A2", "F3", "C4", "E4"], ["E2", "B2", "E3", "G#3", "B3"],
	]
	seg = L / len(prog)  # 12 s per chord
	for i, ch in enumerate(prog):
		fr = chord_hz(ch)
		mx.add("pad", pad(fr[1:], seg + 1.5, r, cutoff=1300, attack=3.5, release=4.5, detune=0.12, voices=5, gain=0.22), i * seg)
		mx.add("pad", warm_pad(fr[:3], seg + 1.0, r, cutoff=700, attack=3.0, release=4.0, gain=0.3), i * seg)
		mx.add("sub", sine(fr[0] * 0.5, ns(seg + 3)) * env_adsr(ns(seg + 3), 2.5, 1.0, 0.9, 3.0) * 0.35, i * seg)
		# sparse bells from the chord (octave 5-6)
		t = i * seg + r.uniform(0.5, 2.0)
		while t < (i + 1) * seg - 0.5:
			note = fr[r.integers(1, len(fr))] * (2.0 if r.random() < 0.6 else 4.0)
			while note > 1800:
				note *= 0.5
			mx.add("bells", bell(note, 3.5, r, ratio=3.5, idx=1.6, gain=0.18), t, p=r.uniform(-0.7, 0.7))
			t += r.choice([1.5, 2.25, 3.0, 3.75])
	# space wind
	n = mx.n
	xf = ns(4.0)
	wind = []
	for c in range(2):
		w = tv_filter(pink(n + xf, r), 500 + 350 * np.sin(2 * np.pi * (1 / 24.0) * taxis(n + xf) + c * 1.7), "bp", 1.1, block=256)
		wind.append(w)
	mx.add("wind", loop_crossfade(np.vstack(wind), n, xf) * 0.09, 0.0)
	# shimmer: very quiet high sine clusters with slow tremolo
	tt = taxis(n)
	sh = np.zeros(n)
	for k, f in enumerate((1318.5, 1975.5, 2637.0)):
		sh += np.sin(2 * np.pi * f * tt) * (0.5 + 0.5 * np.sin(2 * np.pi * (k + 1) / L * tt + k)) ** 4 * 0.012
	mx.add("bells", stereoize(sh, r, 0.5), 0.0)
	mx.buses["bells"] = loop_delay(mx.bus("bells"), mx.n, 0.75, 0.42, 0.35, 3500, True)
	return mx.render({"pad": (mir("hall"), 0.35), "bells": (mir("space"), 0.55), "wind": (mir("hall"), 0.2)}, -16.0)


@sound("music_cruise", folder="music", bus="Music", kind="music", loop=True, mode="lufs", target=-16, stereo=True,
	bitrate=112, pitch_var=0.0, prio=10, poly=1)
def music_cruise(r, v):
	bpm = 80.0
	beat = 60.0 / bpm
	bar = beat * 4
	bars = 32
	L = bar * bars
	mx = Mix(L, loop=True)
	cyc = [
		(["D2", "A2", "E3", "F#3", "C#4"], ["D4", "F#4", "A4", "C#5", "E5", "A4", "F#4", "E4"]),
		(["D2", "B2", "E3", "G#3", "B3"], ["E4", "G#4", "B4", "D5", "E5", "B4", "G#4", "D4"]),
		(["B1", "F#2", "D3", "A3", "C#4"], ["B3", "D4", "F#4", "A4", "C#5", "A4", "F#4", "D4"]),
		(["G1", "D2", "F#3", "B3", "C#4"], ["G4", "B4", "C#5", "D5", "F#5", "D5", "C#5", "B4"]),
	]
	melody = [("A5", 0, 2), ("F#5", 2, 1), ("E5", 3, 1), ("C#5", 4, 3), ("E5", 8, 2), ("G#5", 10, 2), ("F#5", 12, 4),
		("D5", 16, 2), ("C#5", 18, 1), ("A4", 19, 1), ("F#5", 20, 4), ("E5", 24, 3), ("C#5", 27, 1), ("D5", 28, 4)]
	for b2 in range(bars // 2):
		ch, arp = cyc[b2 % 4]
		t0 = b2 * 2 * bar
		fr = chord_hz(ch)
		mx.add("pad", warm_pad(fr[1:], 2 * bar + 0.5, r, cutoff=1000, attack=1.5, release=2.5, gain=0.3), t0)
		mx.add("pad", pad(fr[2:], 2 * bar, r, cutoff=1500, attack=2.0, release=2.5, detune=0.1, voices=3, gain=0.1), t0)
		mx.add("bass", sine(fr[0], ns(2 * bar)) * env_adsr(ns(2 * bar), 0.3, 0.5, 0.8, 1.0) * 0.32, t0)
		mx.add("bass", sine(fr[0] * 2, ns(2 * bar)) * env_adsr(ns(2 * bar), 0.3, 0.5, 0.8, 1.0) * 0.06, t0)
		section = b2 // 4  # 0..3
		for s in range(16):
			name = arp[s % 8]
			f = hz(name) * (2.0 if (section == 2 and s % 4 == 3) else 1.0)
			vel = 0.75 + 0.25 * (s % 2 == 0) - 0.1 * r.random()
			mx.add("arp", pluck(f, 1.1, r, bright=0.45, gain=0.16 * vel), t0 + s * beat / 2, p=0.35 * np.sin(s * 0.9))
		if section >= 1:
			for s in range(32):
				g = (0.5 if s % 4 == 0 else 0.25 if s % 2 == 0 else 0.15) * (1.0 if section >= 2 else 0.6)
				mx.add("perc", dr_hat(r, False, 0.35 * g), t0 + s * beat / 4, p=0.25)
		if section >= 2:
			for bb in range(2):
				mx.add("perc", lp(dr_kick(r, 0.45, 0.8), 900), t0 + bb * bar)
				mx.add("perc", lp(dr_kick(r, 0.3, 0.8), 900), t0 + bb * bar + 2.5 * beat)
				mx.add("perc", hp(dr_clap(r, 0.12), 700), t0 + bb * bar + 3 * beat)
	for rep in (1, 3):
		base_bar = rep * 8
		for name, st, dur in melody:
			mx.add("bells", bell(hz(name), 2.6, r, ratio=2.0, idx=1.2, gain=0.16), base_bar * bar + st * beat, p=-0.2)
	mx.buses["arp"] = loop_delay(mx.bus("arp"), mx.n, beat * 0.75, 0.38, 0.3, 3000, True) * 0.9
	return mx.render({"pad": (mir("hall"), 0.3), "arp": (mir("plate"), 0.25), "bells": (mir("hall"), 0.45), "perc": (mir("room"), 0.12)}, -16.0)


@sound("music_tension", folder="music", bus="Music", kind="music", loop=True, mode="lufs", target=-16, stereo=True,
	bitrate=112, pitch_var=0.0, prio=10, poly=1)
def music_tension(r, v):
	bpm = 84.0
	beat = 60.0 / bpm
	bar = beat * 4
	bars = 16
	L = bar * bars
	mx = Mix(L, loop=True)
	clusters = [["C2", "C3", "Db3", "G3"], ["Ab1", "Ab2", "A2", "Eb3"], ["F1", "F2", "Gb2", "C3"], ["G1", "G2", "Ab2", "D3"]]
	for i in range(bars // 4):
		t0 = i * 4 * bar
		fr = chord_hz(clusters[i % 4])
		mx.add("pad", pad(fr[1:], 4 * bar + 0.5, r, cutoff=700, attack=2.5, release=3.0, detune=0.25, voices=5, lfo=0.15, q=1.6, gain=0.28), t0)
		mx.add("sub", sine(fr[0], ns(4 * bar + 1)) * env_adsr(ns(4 * bar + 1), 1.0, 1.0, 0.9, 1.5) * 0.4, t0)
		# high tremolo strings (sul ponticello)
		n = ns(4 * bar + 1)
		tt = taxis(n)
		hi = sum(saw(f * 8, n, r.random()) for f in fr[2:]) * (0.5 + 0.5 * np.sin(2 * np.pi * 13 * tt)) ** 2
		hi = bp(hi, 2000, 6000) * env_adsr(n, 2.0, 1.0, 0.8, 1.5) * 0.04
		mx.add("pad", stereoize(hi, r, 0.6), t0)
	# pulsing low synth (8ths) + heartbeat (every beat)
	for b in range(bars):
		root = chord_hz(clusters[(b // 4) % 4])[1]
		for s in range(8):
			g = 1.0 if s % 2 == 0 else 0.6
			mx.add("pulse", bass(root, beat / 2 * 0.8, r, cut_hi=900, cut_lo=160, decay=0.08, sub=0.4, drive=1.4, gain=0.22 * g), b * bar + s * beat / 2)
		for k in range(4):
			mx.add("heart", heart(r, 0.85 if k % 2 == 0 else 0.7), b * bar + k * beat)
	# metallic scrapes and stingers
	for i in range(bars // 4):
		t0 = i * 4 * bar + 2 * bar + r.uniform(0, bar)
		m = ns(2.5)
		sc = metal_hit(m, r, base=r.uniform(90, 160), n_modes=10, decay=2.0, brightness=0.5, inharm=1.3)
		sc = sc * (0.6 + 0.4 * np.abs(lp(r.standard_normal(m), 6) * 10))
		mx.add("fx", stereoize(sc * 0.12, r, 0.5), t0)
	for i in (0, 8):
		mx.add("fx", fx_impact(r, 0.35), i * bar)
		mx.add("fx", fx_riser(2 * bar, r, 0.1, 200, 3000), (i + 6) * bar)
	return mx.render({"pad": (mir("hall"), 0.4), "fx": (mir("hall"), 0.45), "pulse": (mir("room"), 0.12), "heart": (mir("room"), 0.1)},
		-16.0, duck={"pad": ("heart", 0.25)})


@sound("music_combat", folder="music", bus="Music", kind="music", loop=True, mode="lufs", target=-16, stereo=True,
	bitrate=112, pitch_var=0.0, prio=10, poly=1)
def music_combat(r, v):
	bpm = 140.0
	beat = 60.0 / bpm
	st16 = beat / 4
	bar = beat * 4
	bars = 32
	L = bar * bars
	mx = Mix(L, loop=True)
	prog_a = [["E2", "B2", "E3", "G3", "B3"], ["C2", "G2", "C3", "E3", "G3"], ["D2", "A2", "D3", "F#3", "A3"], ["B1", "F#2", "B2", "D#3", "F#3"]]
	prog_c = [["E2", "B2", "E3", "G3", "B3"], ["C2", "G2", "C3", "E3", "G3"], ["A1", "E2", "A2", "C3", "E3"], ["B1", "F#2", "B2", "D#3", "F#3"]]
	bass_pat = [0, 0, 12, 0, 0, 12, 0, 7, 0, 0, 12, 0, 0, 12, 7, 10]
	kick_steps = (0, 3, 8, 10)
	for b in range(bars):
		t0 = b * bar
		sec = b // 8  # 0 A, 1 B, 2 C, 3 D
		prog = prog_c if sec == 2 else prog_a
		ch = prog[(b // 2) % 4]
		fr = chord_hz(ch)
		root_m = n2m(ch[0])
		breakdown = sec == 3 and (b % 8) < 4
		if b % 2 == 0:
			mx.add("pad", pad(fr[2:], 2 * bar, r, cutoff=2200 if sec != 3 else 1400, attack=0.3, release=0.8, detune=0.16, voices=5, gain=0.16), t0)
		# drums
		for s in range(16):
			ts = t0 + s * st16
			if s in kick_steps and not (breakdown and s not in (0, 8)):
				mx.add("drums", dr_kick(r, 0.95), ts)
			if s in (4, 12) and not breakdown:
				mx.add("drums", dr_snare(r, 0.75), ts, p=0.05)
				mx.add("drums", dr_clap(r, 0.25), ts, p=-0.1)
			acc = 0.55 if s % 4 == 2 else 0.32 if s % 2 == 0 else 0.2
			if not (breakdown and s % 2 == 1):
				mx.add("hats", dr_hat(r, s == 14 and b % 2 == 1, acc), ts, p=0.3)
		if b % 8 == 0:
			mx.add("drums", dr_crash(r, 2.5, 0.55), t0, p=-0.3)
		if b % 8 == 7 and sec != 3:
			for k, f in enumerate((196.0, 147.0, 110.0, 82.0)):
				mx.add("drums", dr_tom(r, f, 0.7), t0 + (12 + k) * st16, p=0.4 - 0.25 * k)
		# bass 16ths
		if not (breakdown and b % 8 < 2):
			for s in range(16):
				m = root_m + bass_pat[s]
				mx.add("bass", bass(m2f(m), st16 * 0.85, r, cut_hi=2400 if s % 4 == 0 else 1500, cut_lo=200, decay=0.06, sub=0.5, drive=2.0, gain=0.3), t0 + s * st16)
		# arp lead (B and D sections)
		if sec in (1, 3):
			tones = [n2m(x) + 24 for x in ch[2:]]
			order = [0, 1, 2, 1, 0, 2, 1, 2]
			for s in range(16):
				m = tones[order[s % 8] % len(tones)] + (12 if s % 8 == 7 else 0)
				mx.add("lead", lead(m2f(m), st16 * 0.9, r, cut=2600, gain=0.12), t0 + s * st16, p=0.3 * np.sin(s))
		# stabs (C section): offbeat brass stabs
		if sec == 2:
			for s in (2, 6, 10, 14):
				if (s + b) % 3 != 0:
					mx.add("stab", brass(chord_hz(ch[2:]), st16 * 1.5, r, attack=0.01, release=0.12, cut=3500, gain=0.22, vib=False), t0 + s * st16)
	# build: riser + snare roll into the loop start (bars 29-32)
	mx.add("fx", fx_riser(4 * bar, r, 0.35, 250, 7000), 28 * bar)
	for k in range(32):
		g = 0.15 + 0.6 * (k / 32) ** 2
		mx.add("drums", dr_snare(r, g), 30 * bar + k * (2 * bar / 32), p=0.0)
	mx.buses["lead"] = loop_delay(mx.bus("lead"), mx.n, st16 * 3, 0.3, 0.28, 4000, True)
	return mx.render({"pad": (mir("plate"), 0.25), "lead": (mir("plate"), 0.2), "stab": (mir("plate"), 0.25),
		"drums": (mir("room"), 0.1), "fx": (mir("hall"), 0.3)}, -16.0, comp=(-16.0, 2.5, 8.0, 120.0),
		duck={"pad": ("drums", 0.35), "bass": ("drums", 0.15)})


# ---------------------------------------------------------------- launch (timed)
LAUNCH_T0 = 3.0          # countdown voice starts (cutscene timeline)
LAUNCH_GO = 5.76         # "GO!" = 3.0 + 2.76
LAUNCH_SPACE = 15.76     # cut to space
LAUNCH_END = 22.0


@sound("music_launch", folder="music", bus="Music", kind="music", loop=False, mode="lufs", target=-16, stereo=True,
	bitrate=112, pitch_var=0.0, prio=10, poly=1)
def music_launch(r, v):
	mx = Mix(LAUNCH_END + 1.0, loop=False)
	# --- 0 .. GO: tension (drone + clock pulse + timpani on 3 / 2 / 1)
	mx.add("pad", pad(chord_hz(["D3", "A3", "D4"]), LAUNCH_GO, r, cutoff=900, attack=2.0, release=0.6, detune=0.12, voices=5, gain=0.3), 0.0)
	mx.add("sub", sine(hz("D1"), ns(LAUNCH_GO + 0.3)) * env_adsr(ns(LAUNCH_GO + 0.3), 1.5, 0.5, 0.9, 0.3) * 0.4, 0.0)
	t = 0.25
	while t < LAUNCH_GO - 0.1:
		u = t / LAUNCH_GO
		mx.add("perc", hp(metal_hit(ns(0.1), r, base=1800, n_modes=5, decay=0.05), 1500) * (0.12 + 0.2 * u), t, p=0.2)
		mx.add("perc", lp(dr_kick(r, 0.25 + 0.3 * u, 0.7), 400), t)
		t += 0.5
	for k, onset in enumerate((0.08, 0.94, 1.78)):
		mx.add("perc", dr_timpani(r, hz("D2") * (1.0, 1.0, 1.122)[k], 0.7 + 0.15 * k, 1.6), LAUNCH_T0 + onset)
	mx.add("fx", fx_riser(1.2, r, 0.35, 300, 8000), LAUNCH_GO - 1.2)
	mx.add("fx", fx_rev_cymbal(1.4, r, 0.5), LAUNCH_GO - 1.4)
	# --- GO: impact + heroic section (bars of 2 s at 120 BPM)
	mx.add("fx", fx_impact(r, 0.9), LAUNCH_GO)
	mx.add("fx", dr_crash(r, 3.5, 0.8), LAUNCH_GO)
	sect = [(["D3", "F#3", "A3", "D4"], "D2"), (["D3", "F#3", "A3", "D4"], "D2"), (["Bb2", "D3", "F3", "Bb3"], "Bb1"),
		(["C3", "E3", "G3", "C4"], "C2"), (["D3", "G3", "A3", "D4"], "D2")]
	for i, (ch, root) in enumerate(sect):
		t0 = LAUNCH_GO + i * 2.0
		dur = 2.0 if i < 4 else LAUNCH_SPACE - t0
		mx.add("brass", brass(chord_hz(ch), dur, r, attack=0.12, release=0.4, cut=2400 + 300 * i, gain=0.34), t0)
		mx.add("brass", brass([hz(root) * 2], dur, r, attack=0.1, release=0.4, cut=1500, gain=0.25), t0)
		mx.add("sub", bass(hz(root), dur, r, cut_hi=500, cut_lo=200, decay=0.5, sub=0.8, drive=1.3, gain=0.3), t0)
		for s in range(int(round(dur / 0.25))):
			f = hz(root) * (4.0 if s % 2 == 0 else 6.0)
			mx.add("str", strings_ost(f, 0.22, r, gain=0.12 + 0.02 * i), t0 + s * 0.25, p=0.3 * (1 if s % 2 else -1))
		for q in range(4 if i < 4 else int(dur / 0.5)):
			mx.add("perc", dr_taiko(r, 0.75 if q % 2 == 0 else 0.5), t0 + q * 0.5)
	for k in range(16):
		mx.add("perc", dr_snare(r, 0.1 + 0.5 * (k / 16) ** 2), LAUNCH_SPACE - 1.0 + k * (1.0 / 16))
	mx.add("fx", fx_riser(2.0, r, 0.4, 400, 9000), LAUNCH_SPACE - 2.0)
	# --- space: wide choir + shimmer
	mx.add("fx", dr_crash(r, 4.0, 0.7), LAUNCH_SPACE)
	mx.add("fx", fx_impact(r, 0.6), LAUNCH_SPACE)
	space_dur = LAUNCH_END - LAUNCH_SPACE - 1.5
	mx.add("choir", choir(chord_hz(["D3", "A3", "E4", "F#4"]), space_dur, r, "a", attack=0.6, release=3.0, gain=0.5), LAUNCH_SPACE)
	mx.add("pad", pad(chord_hz(["D3", "A3", "E4", "F#4", "A4"]), space_dur, r, cutoff=2000, attack=0.8, release=3.0, voices=5, gain=0.22), LAUNCH_SPACE)
	mx.add("sub", sine(hz("D1"), ns(space_dur + 2.5)) * env_adsr(ns(space_dur + 2.5), 0.5, 1.0, 0.8, 2.5) * 0.35, LAUNCH_SPACE)
	for k in range(14):
		f = hz(["D6", "A5", "F#6", "E6", "A6"][k % 5])
		mx.add("bells", bell(f, 2.5, r, gain=0.1), LAUNCH_SPACE + 0.3 + k * 0.32 + r.uniform(0, 0.05), p=r.uniform(-0.8, 0.8))
	out = mx.render({"brass": (mir("hall"), 0.28), "str": (mir("hall"), 0.25), "choir": (mir("space"), 0.5),
		"pad": (mir("hall"), 0.35), "bells": (mir("space"), 0.6), "perc": (mir("hall"), 0.2), "fx": (mir("hall"), 0.3)},
		-16.0, comp=(-15.0, 2.2, 10.0, 180.0))
	n_end = ns(LAUNCH_END)
	out = out[:, :n_end]
	k0 = ns(LAUNCH_END - 2.5)
	out[:, k0:] *= np.linspace(1.0, 0.0, n_end - k0) ** 2
	return out


# ---------------------------------------------------------------- victory
@sound("music_victory", folder="music", bus="Music", kind="music", loop=False, mode="lufs", target=-16, stereo=True,
	bitrate=112, pitch_var=0.0, prio=10, poly=1)
def music_victory(r, v):
	bpm = 108.0
	beat = 60.0 / bpm
	bar = beat * 4
	intro = 3.6
	prog = [("C", ["C3", "E3", "G3", "C4"]), ("G", ["B2", "D3", "G3", "D4"]), ("Am", ["A2", "E3", "A3", "C4"]),
		("F", ["F2", "C3", "F3", "A3"]), ("C", ["C3", "E3", "G3", "C4"]), ("G", ["B2", "D3", "G3", "D4"]),
		("Am", ["A2", "E3", "A3", "C4"]), ("G", ["G2", "D3", "G3", "B3"]), ("F", ["F2", "C3", "F3", "A3"]),
		("G", ["G2", "D3", "G3", "B3"]), ("Em", ["E2", "B2", "E3", "G3"]), ("Am", ["A2", "E3", "A3", "C4"]),
		("F", ["F2", "C3", "F3", "A3"]), ("G", ["G2", "D3", "G3", "B3"]), ("C", ["C3", "E3", "G3", "C4"])]
	roots = {"C": "C2", "G": "G1", "Am": "A1", "F": "F1", "Em": "E2"}
	melody = [
		[("E5", 0, 2), ("G5", 2, 1), ("C6", 3, 1)], [("B5", 0, 2), ("A5", 2, 1), ("G5", 3, 1)],
		[("A5", 0, 1.5), ("G5", 1.5, 0.5), ("E5", 2, 2)], [("F5", 0, 1), ("E5", 1, 1), ("D5", 2, 2)],
		[("E5", 0, 1), ("G5", 1, 1), ("C6", 2, 2)], [("D6", 0, 2), ("B5", 2, 1), ("G5", 3, 1)],
		[("C6", 0, 1.5), ("B5", 1.5, 0.5), ("A5", 2, 2)], [("G5", 0, 3)],
		[("A5", 0, 2), ("C6", 2, 2)], [("B5", 0, 2), ("D6", 2, 2)], [("E6", 0, 2), ("D6", 2, 1), ("B5", 3, 1)],
		[("C6", 0, 4)], [("F5", 0, 1), ("G5", 1, 1), ("A5", 2, 1), ("C6", 3, 1)], [("D6", 0, 2), ("B5", 2, 2)],
		[("C6", 0, 8)],
	]
	total = intro + len(prog) * bar + 7.0
	mx = Mix(total, loop=False)
	# intro shimmer
	for k, nm in enumerate(["C5", "E5", "G5", "B5", "D6", "E6", "G6", "C7"]):
		mx.add("bells", bell(hz(nm), 3.0, r, gain=0.12), 0.2 + k * 0.32, p=np.sin(k) * 0.7)
	mx.add("pad", pad(chord_hz(["C3", "G3", "D4", "E4"]), intro, r, cutoff=1800, attack=1.5, release=1.0, gain=0.22), 0.0)
	mx.add("fx", fx_rev_cymbal(1.8, r, 0.5), intro - 1.8)
	for i, (nm, ch) in enumerate(prog):
		t0 = intro + i * bar
		last = i == len(prog) - 1
		dur = bar if not last else bar * 2
		fr = chord_hz(ch)
		mx.add("pad", pad(fr, dur, r, cutoff=2400, attack=0.3, release=1.2 if not last else 4.0, detune=0.12, voices=5, gain=0.2), t0)
		mx.add("bass", bass(hz(roots[nm]), dur * 0.95, r, cut_hi=900, cut_lo=300, decay=0.3, sub=0.7, drive=1.3, gain=0.3), t0)
		for s in range(8 if not last else 2):
			f = fr[1 + (s % 3)] * 2
			mx.add("str", strings_ost(f, beat * 0.45, r, gain=0.09), t0 + s * beat / 2, p=0.3 * (1 if s % 2 else -1))
		mx.add("perc", dr_timpani(r, hz(roots[nm]) * 2 if hz(roots[nm]) < 70 else hz(roots[nm]), 0.6, 1.8), t0)
		if i >= 8:
			for q in range(4 if not last else 1):
				mx.add("perc", dr_taiko(r, 0.55 if q % 2 == 0 else 0.35), t0 + q * beat)
			mx.add("choir", choir(fr[1:], dur, r, "a", attack=0.4, release=1.0 if not last else 4.0, gain=0.28), t0)
		if i in (0, 8, 14):
			mx.add("fx", dr_crash(r, 3.0, 0.6), t0)
		for nm2, st, du in melody[i]:
			f = hz(nm2)
			mx.add("brass", brass([f], du * beat * 0.95, r, attack=0.06, release=0.3, cut=3200, gain=0.3), t0 + st * beat, p=0.05)
			mx.add("brass", brass([f * 0.5], du * beat * 0.95, r, attack=0.08, release=0.3, cut=1800, gain=0.16), t0 + st * beat, p=-0.1)
	t_last = intro + (len(prog) - 1) * bar
	for k in range(24):
		mx.add("perc", dr_timpani(r, hz("C2") * 2, 0.15 + 0.02 * k, 0.4), t_last - 1.0 + k * (1.0 / 24))
	for k, nm in enumerate(["C6", "G6", "E6", "C7", "G6", "E7"]):
		mx.add("bells", bell(hz(nm), 3.5, r, gain=0.1), t_last + bar + k * 0.4, p=np.sin(k * 2) * 0.7)
	out = mx.render({"pad": (mir("hall"), 0.3), "brass": (mir("hall"), 0.3), "str": (mir("hall"), 0.25),
		"choir": (mir("hall"), 0.45), "bells": (mir("space"), 0.5), "perc": (mir("hall"), 0.22), "fx": (mir("hall"), 0.3)},
		-16.0, comp=(-15.0, 2.2, 10.0, 180.0))
	from dsp import trim_silence
	return fade(trim_silence(out, -60.0, 300.0), 0.005, 2.5)
