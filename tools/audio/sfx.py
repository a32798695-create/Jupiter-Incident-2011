"""Sound-effect generators (layered synthesis). Each function returns mono or stereo float audio.

Conventions: fn(r, v) -> np.ndarray where r is a seeded numpy Generator and v the variant index.
Loops must return exactly one seamless loop period.
"""
from __future__ import annotations

import numpy as np

from bank import sound
from dsp import (SR, ns, taxis, curve, sine, saw, square, tri, fm, white, pink, brown, crackle, lp, hp, bp, peak,
	shelf, reson, tv_filter, comb, env_adsr, env_perc, env_exp, fade, sat, softclip, limiter, compress, vibrato,
	frac_delay, delay_fx, make_ir, convolve, convolve_circular, modal, metal_hit, kick, noise_burst, formant_voice,
	place, pan, widen, stereoize, mono, loop_crossfade, db, allpass_chain)


# ============================================================================
#  Shared impulse responses (cached per process)
# ============================================================================
_IRS: dict[str, np.ndarray] = {}


def ir(name: str) -> np.ndarray:
	if name not in _IRS:
		r = np.random.default_rng(1000 + len(name) * 31 + sum(map(ord, name)))
		if name == "metal_room":      # ship interior: short, bright, metallic
			_IRS[name] = make_ir(1.1, 0.75, r, predelay=0.006, lp_start=9000, lp_end=2500, early=14, early_span=0.035,
				metal_modes=((420, 30, 0.12), (1180, 40, 0.08), (2650, 50, 0.05)))
		elif name == "small":
			_IRS[name] = make_ir(0.5, 0.3, r, predelay=0.003, lp_start=8000, lp_end=3000, early=8, early_span=0.02)
		elif name == "hall":           # cinematic hall
			_IRS[name] = make_ir(4.0, 3.2, r, predelay=0.025, lp_start=8000, lp_end=1200, early=16, early_span=0.08)
		elif name == "outdoor":        # open air: long, dark, sparse (launch pad echoes)
			_IRS[name] = make_ir(3.5, 2.6, r, predelay=0.06, lp_start=5000, lp_end=700, early=6, early_span=0.25)
		elif name == "pa":             # public-address speaker room
			_IRS[name] = make_ir(0.9, 0.55, r, predelay=0.01, lp_start=7000, lp_end=2200, early=10, early_span=0.03,
				metal_modes=((760, 25, 0.1), (1900, 30, 0.06)))
		else:
			raise KeyError(name)
	return _IRS[name]


def lf(f, L: int):
	"""Snaps a frequency (scalar or array) so it completes an integer number of cycles in L samples."""
	return np.round(np.asarray(f, dtype=np.float64) * L / SR) * SR / L


def lf_curve(f: np.ndarray) -> np.ndarray:
	"""Scales a frequency curve so its integrated phase over its length is an integer number of cycles."""
	cycles = float(np.sum(f)) / SR
	return f * (round(cycles) / cycles)


def verb_mono(x: np.ndarray, name: str, wet: float, tail: bool = True) -> np.ndarray:
	return mono(convolve(x, ir(name), wet=wet, dry=1.0, tail=tail))


def verb_st(x: np.ndarray, name: str, wet: float, tail: bool = True) -> np.ndarray:
	return convolve(x, ir(name), wet=wet, dry=1.0, tail=tail)


def jangle(n: int, r: np.random.Generator, count: int = 18, span: float = 0.5, lo: float = 2200, hi: float = 6500,
		start: float = 0.0, gain: float = 1.0) -> np.ndarray:
	"""Key-ring jangle: clusters of tiny bright metal clinks."""
	out = np.zeros(n)
	for i in range(count):
		t0 = start + (r.random() ** 1.6) * span
		m = ns(r.uniform(0.05, 0.16))
		hit = metal_hit(m, r, base=r.uniform(lo, hi) / 2.6, n_modes=6, decay=r.uniform(0.04, 0.12), brightness=1.4)
		place(out, hit * r.uniform(0.25, 1.0), t0)
	return out * gain


# ============================================================================
#  UI
# ============================================================================
@sound("ui_click", bus="UI", kind="ui", target=-21, pitch_var=0.03, prio=3, poly=4)
def ui_click(r, v):
	n = ns(0.09)
	tick = hp(white(n, r), 2500) * env_perc(n, 0.0003, 0.012)
	blip = sine(1750, n) * env_perc(n, 0.001, 0.05) + sine(3500, n) * env_perc(n, 0.001, 0.02) * 0.15
	body = sine(curve([(0, 420), (0.03, 260)], n), n) * env_perc(n, 0.001, 0.035) * 0.4
	return fade(tick * 0.5 + blip * 0.8 + body)


@sound("ui_hover", bus="UI", kind="ui", target=-28, pitch_var=0.05, prio=1, poly=2)
def ui_hover(r, v):
	n = ns(0.06)
	b = sine(curve([(0, 2500), (0.04, 2900)], n), n) * env_perc(n, 0.002, 0.03)
	t = hp(white(n, r), 5000) * env_perc(n, 0.0002, 0.006) * 0.3
	return fade(b + t)


@sound("ui_back", bus="UI", kind="ui", target=-22, pitch_var=0.02, prio=3, poly=3)
def ui_back(r, v):
	n = ns(0.2)
	out = np.zeros(n)
	for i, f in enumerate((1100.0, 760.0)):
		m = ns(0.09)
		tone = (sine(f, m) + 0.18 * sine(f * 3, m)) * env_perc(m, 0.002, 0.07)
		place(out, tone, i * 0.075)
	out += hp(white(n, r), 3000) * env_perc(n, 0.0003, 0.008) * 0.3
	return fade(out)


@sound("ui_toggle", bus="UI", kind="ui", target=-22, pitch_var=0.02, prio=3, poly=3)
def ui_toggle(r, v):
	n = ns(0.16)
	click = hp(white(n, r), 1800) * env_perc(n, 0.0003, 0.01)
	clack = bp(white(n, r), 900, 4000) * env_perc(n, 0.0003, 0.015)
	out = click * 0.6
	place(out, clack[: ns(0.05)] * 0.4, 0.028)
	blip = sine(curve([(0, 900), (0.06, 1350)], ns(0.1)), ns(0.1)) * env_perc(ns(0.1), 0.002, 0.08) * 0.7
	place(out, blip, 0.03)
	return fade(out)


@sound("ui_open", bus="UI", kind="ui", target=-21, pitch_var=0.02, prio=3, poly=2, stereo=True)
def ui_open(r, v):
	n = ns(0.55)
	w = tv_filter(white(n, r), curve([(0, 700), (0.22, 4200), (0.4, 2500)], n, "exp"), "bp", 1.4) * curve([(0, 0), (0.12, 1), (0.3, 0)], n, "smooth") * 0.5
	out = w
	for i, f in enumerate((1318.5, 1975.5)):
		m = ns(0.45)
		bell = fm(f, 3.5, curve([(0, 2.0), (0.3, 0.2)], m), m) * env_perc(m, 0.002, 0.4)
		place(out, bell * 0.35, 0.06 + i * 0.07)
	return verb_st(fade(out), "small", 0.25)


def _bell_arp(notes, spacing, decay, r, idx_amt=2.4, ratio=3.5, gain=0.4, dur=1.6):
	n = ns(dur)
	out = np.zeros(n)
	for i, f in enumerate(notes):
		m = ns(min(dur, decay * 1.3))
		bell = fm(f, ratio, curve([(0, idx_amt), (decay * 0.6, 0.3)], m), m) * env_perc(m, 0.002, decay)
		bell += sine(f * 2.0, m) * env_perc(m, 0.002, decay * 0.4) * 0.15
		place(out, bell * gain, i * spacing)
	return out


@sound("mission_new", bus="UI", kind="ui", target=-18, pitch_var=0.0, prio=6, poly=2, stereo=True)
def mission_new(r, v):
	out = _bell_arp([659.3, 880.0, 1108.7], 0.095, 1.0, r, dur=1.6)
	n = len(out)
	pad = (saw(440, n) + saw(441.5, n) + saw(554.4, n)) * 0.05
	pad = lp(pad, 1500) * curve([(0, 0), (0.25, 1), (1.4, 0)], n, "smooth")
	return verb_st(fade(out + pad, 0.002, 0.2), "hall", 0.18)


@sound("mission_complete", bus="UI", kind="ui", target=-17, pitch_var=0.0, prio=7, poly=2, stereo=True)
def mission_complete(r, v):
	out = _bell_arp([523.3, 659.3, 784.0, 1046.5, 1318.5], 0.07, 1.3, r, dur=2.2, gain=0.33)
	n = len(out)
	whomp = sine(curve([(0, 110), (0.25, 65)], n), n) * env_perc(n, 0.004, 0.45) * 0.5
	sh = hp(white(n, r), 6000) * curve([(0, 0), (0.35, 0.12), (1.6, 0)], n, "smooth")
	chord = sum(saw(f, n) for f in (261.6, 329.6, 392.0, 523.3)) * 0.04
	chord = lp(chord, 2200) * curve([(0, 0), (0.3, 1), (2.0, 0)], n, "smooth")
	return verb_st(fade(out + whomp + sh + chord, 0.002, 0.3), "hall", 0.2)


@sound("notify_info", bus="UI", kind="ui", target=-22, pitch_var=0.0, prio=4, poly=2)
def notify_info(r, v):
	return fade(verb_mono(_bell_arp([880.0, 1318.5], 0.12, 0.5, r, idx_amt=1.6, dur=0.8), "small", 0.2), 0.001, 0.1)


@sound("notify_warning", bus="UI", kind="ui", target=-19, pitch_var=0.0, prio=6, poly=2)
def notify_warning(r, v):
	n = ns(0.75)
	out = np.zeros(n)
	for k, (f, t0) in enumerate(((520, 0.0), (390, 0.16), (520, 0.36), (390, 0.52))):
		m = ns(0.14)
		tone = (square(f, m, 0.4) * 0.6 + saw(f * 1.005, m) * 0.3)
		tone = lp(tone, 2600) * env_adsr(m, 0.005, 0.03, 0.8, 0.04)
		place(out, tone * 0.5, t0)
	return fade(verb_mono(out, "small", 0.15), 0.001, 0.05)


# ============================================================================
#  Player
# ============================================================================
@sound("footstep_metal", variants=6, target=-27, pitch_var=0.06, max_dist=18, unit=3, prio=2, poly=4)
def footstep_metal(r, v):
	n = ns(0.34)
	heel = lp(white(n, r), 3500) * env_perc(n, 0.0005, 0.03)
	thud = sine(curve([(0, 115 + 10 * r.random()), (0.04, 62)], n), n) * env_perc(n, 0.001, 0.1)
	ring = metal_hit(n, r, base=r.uniform(260, 420), n_modes=8, decay=r.uniform(0.1, 0.2), brightness=0.8) * 0.3
	rat = bp(white(n, r), 1500, 5500) * np.abs(sine(r.uniform(35, 60), n)) * env_perc(n, 0.002, 0.07) * 0.25
	out = heel * 0.7 + thud * 0.9 + ring + rat
	toe_t = r.uniform(0.035, 0.065)
	m = ns(0.12)
	toe = lp(white(m, r), 2800) * env_perc(m, 0.0005, 0.02) * 0.45 + metal_hit(m, r, base=r.uniform(380, 600), n_modes=6, decay=0.07) * 0.15
	place(out, toe, toe_t)
	out = hp(out, 55)
	return fade(verb_mono(out, "metal_room", 0.06), 0.0005, 0.05)


@sound("jump", target=-24, pitch_var=0.05, max_dist=15, unit=3, prio=3, poly=2)
def jump(r, v):
	n = ns(0.35)
	rustle = bp(white(n, r), 700, 3200) * curve([(0, 0), (0.06, 1), (0.3, 0)], n, "smooth") * 0.5
	scuff = lp(white(n, r), 2500) * env_perc(n, 0.0005, 0.04) * 0.6
	exh = formant_voice(curve([(0, 130), (0.2, 115)], n), n, "a", r, breath=0.9) * curve([(0, 0), (0.05, 0.4), (0.25, 0)], n, "smooth") * 0.08
	clink = metal_hit(n, r, base=520, n_modes=6, decay=0.08) * 0.1
	return fade(rustle + scuff + exh + clink, 0.001, 0.05)


@sound("land", target=-20, pitch_var=0.05, max_dist=20, unit=4, prio=4, poly=2)
def land(r, v):
	n = ns(0.6)
	thud = sine(curve([(0, 95), (0.08, 45)], n), n) * env_perc(n, 0.001, 0.22)
	thud = sat(thud * 1.5, 1.5) * 0.9
	ring = metal_hit(n, r, base=175, n_modes=9, decay=0.38, brightness=0.7) * 0.35
	impact = lp(white(n, r), 3000) * env_perc(n, 0.0005, 0.04) * 0.7
	rat = bp(white(n, r), 1800, 6000) * np.abs(sine(47, n)) * env_perc(n, 0.002, 0.12) * 0.25
	rustle = bp(white(n, r), 800, 3000) * env_perc(n, 0.01, 0.15) * 0.2
	return fade(verb_mono(hp(thud + ring + impact + rat + rustle, 35), "metal_room", 0.08), 0.0005, 0.08)


@sound("hurt", variants=3, target=-17, pitch_var=0.04, max_dist=15, prio=8, poly=2)
def hurt(r, v):
	n = ns(0.55)
	punch = kick(n, 150, 55, 0.03, 0.18, 0.5, r) * 0.9
	smash = lp(white(n, r), 4000) * env_perc(n, 0.0005, 0.06) * 0.5
	clat = metal_hit(n, r, base=r.uniform(600, 900), n_modes=7, decay=0.15) * 0.2
	f0 = curve([(0, 150 + 15 * v), (0.08, 165 + 10 * v), (0.32, 95)], n)
	grunt = formant_voice(f0, n, ("u", "a", "o")[v], r, breath=0.25)
	grunt = sat(grunt * 2.0, 1.8) * curve([(0, 0), (0.03, 1), (0.18, 0.7), (0.34, 0)], n, "smooth") * 0.22
	grunt = lp(grunt, 3500)
	out = punch + smash + clat + np.concatenate([np.zeros(ns(0.02)), grunt])[:n]
	return fade(sat(out, 1.3), 0.0005, 0.08)


@sound("death", target=-15, pitch_var=0.0, prio=10, poly=1, stereo=True)
def death(r, v):
	n = ns(3.2)
	thud = sat(kick(n, 120, 38, 0.05, 0.8, 0.6, r) * 1.6, 1.6)
	crunch = bp(crackle(n, r, curve([(0, 3000), (0.15, 100)], n), 1.0), 800, 6000) * env_perc(n, 0.001, 0.25) * 0.5
	f0 = curve([(0, 120), (0.15, 130), (1.0, 72)], n)
	groan = formant_voice(f0, n, "o", r, breath=0.3) * curve([(0, 0), (0.12, 0.8), (0.6, 0.5), (1.1, 0)], n, "smooth") * 0.25
	groan = lp(sat(groan * 2, 1.5), 2500)
	tin = sine(3850, n) * curve([(0, 0), (0.4, 0.06), (2.4, 0.03), (3.2, 0)], n, "smooth")
	rumble = lp(brown(n, r), 200) * curve([(0, 0.6), (3.0, 0)], n) * 0.6
	beat = np.zeros(n)
	b = kick(ns(0.3), 70, 40, 0.04, 0.2, 0.0, r)
	place(beat, b * 0.7, 1.35)
	place(beat, b * 0.45, 1.65)
	place(beat, b * 0.25, 2.6)
	m = thud + crunch + np.concatenate([np.zeros(ns(0.05)), groan])[:n] + tin + rumble + beat
	st = verb_st(m, "hall", 0.18)
	return fade(st, 0.0005, 0.6)


def _heart_beat(n, r, f_hi=62.0, gain=1.0):
	b = sine(curve([(0, f_hi), (0.06, f_hi * 0.68)], n), n) * env_perc(n, 0.004, 0.16)
	b += lp(white(n, r), 180) * env_perc(n, 0.002, 0.05) * 0.8
	b = sat(b * 2.2, 2.0)  # harmonics so phone speakers reproduce it
	return lp(b, 900) * gain


@sound("heartbeat", loop=True, target=-19, pitch_var=0.0, prio=7, poly=1, kind="sfx")
def heartbeat(r, v):
	bpm = 75.0
	beat = 60.0 / bpm
	L = ns(beat * 4)
	out = np.zeros(L)
	for k in range(4):
		m = ns(0.35)
		place(out, _heart_beat(m, r, 62.0, 1.0), k * beat, wrap=True)
		place(out, _heart_beat(m, r, 74.0, 0.62), k * beat + 0.29, wrap=True)
	return out


@sound("breath_low_oxygen", loop=True, target=-21, pitch_var=0.0, prio=7, poly=1)
def breath_low_oxygen(r, v):
	L = ns(3.4)
	n = L + ns(0.4)
	out = np.zeros(n)
	inh = ns(1.05)
	nz = white(inh, r)
	shape = curve([(0, 0), (0.25, 0.8), (0.85, 1.0), (1.05, 0)], inh, "smooth")
	inhale = (reson(nz, 650, 2.0) * 0.6 + reson(nz, 1250, 3.0) * 0.4 + reson(nz, 2700, 4.0) * 0.25) * shape
	inhale += sine(curve([(0, 1150), (1.0, 1320)], inh), inh) * shape * 0.025 * (0.5 + 0.5 * sine(5.0, inh))  # wheeze
	place(out, inhale * 0.9, 0.05)
	exh = ns(1.35)
	nz2 = white(exh, r)
	shape2 = curve([(0, 0), (0.12, 1.0), (0.6, 0.7), (1.35, 0)], exh, "smooth")
	exhale = (reson(nz2, 520, 2.0) * 0.7 + reson(nz2, 1000, 2.5) * 0.35 + reson(nz2, 2400, 4.0) * 0.15) * shape2
	place(out, exhale * 0.75, 1.3)
	out = comb(out, 0.0029, 0.28, 0.3)  # helmet resonance
	out = hp(out, 150)
	return loop_crossfade(out, L, ns(0.35))


@sound("gasp", target=-18, pitch_var=0.03, prio=8, poly=1)
def gasp(r, v):
	n = ns(0.85)
	nz = white(n, r)
	shape = curve([(0, 0), (0.06, 0.6), (0.3, 1.0), (0.45, 0.2), (0.6, 0)], n, "smooth")
	g = (reson(nz, 900, 2.2) * 0.7 + reson(nz, 1500, 3.0) * 0.4 + reson(nz, 2900, 4) * 0.2) * shape
	voice = formant_voice(curve([(0, 180), (0.4, 230)], n), n, "a", r, breath=0.5) * curve([(0, 0), (0.25, 0.0), (0.33, 0.25), (0.5, 0)], n, "smooth") * 0.12
	out = hp(g + voice, 200)
	ex = ns(0.6)
	rel = (reson(white(ex, r), 600, 2) * curve([(0, 0), (0.1, 0.5), (0.6, 0)], ex, "smooth")) * 0.35
	place(out, rel, 0.55)
	return fade(comb(out, 0.0029, 0.2, 0.3), 0.001, 0.1)


# ============================================================================
#  Food
# ============================================================================
@sound("food_pickup", target=-22, pitch_var=0.05, max_dist=12, unit=3, prio=4, poly=2)
def food_pickup(r, v):
	n = ns(0.35)
	crinkle = bp(crackle(n, r, curve([(0, 2500), (0.12, 1200), (0.3, 100)], n), 0.35), 2000, 9500) * 1.2
	thump = sine(curve([(0, 180), (0.03, 120)], n), n) * env_perc(n, 0.001, 0.05) * 0.4
	tick = hp(white(n, r), 3000) * env_perc(n, 0.0003, 0.01) * 0.3
	return fade(crinkle + thump + tick, 0.001, 0.05)


@sound("eat_bite", variants=4, target=-20, pitch_var=0.06, max_dist=8, unit=2, prio=5, poly=2)
def eat_bite(r, v):
	n = ns(0.34)
	rate_hi = curve([(0, 1800), (0.03, 5200 + 800 * v), (0.09, 2600), (0.22, 250)], n)
	cr = bp(crackle(n, r, rate_hi, 0.5), 1300, 7500) * 1.1
	cr2 = bp(crackle(n, r, curve([(0, 900), (0.05, 1800), (0.2, 100)], n), 1.8), 350, 2200) * 0.8
	jaw = sine(curve([(0, 170), (0.04, 95)], n), n) * env_perc(n, 0.002, 0.08) * 0.5
	wet = lp(white(n, r), 900) * env_perc(n, 0.01, 0.12) * 0.15
	out = (cr + cr2) * env_perc(n, 0.004, 0.26) + jaw + wet
	return fade(sat(out, 1.4), 0.001, 0.05)


@sound("eat_swallow", target=-22, pitch_var=0.05, max_dist=8, unit=2, prio=5, poly=1)
def eat_swallow(r, v):
	n = ns(0.45)
	f = curve([(0, 380), (0.12, 260), (0.3, 140)], n, "exp")
	g = sine(f, n) * (0.6 + 0.4 * sine(18, n)) * curve([(0, 0), (0.03, 1), (0.25, 0.6), (0.4, 0)], n, "smooth")
	w = reson(white(n, r), 300, 4) * curve([(0, 0), (0.05, 1), (0.35, 0)], n, "smooth") * 0.6
	click = hp(white(n, r), 1500) * env_perc(n, 0.0005, 0.01) * 0.15
	return fade(lp(g * 0.6 + w + click, 2500), 0.002, 0.05)


@sound("drink_sip", target=-22, pitch_var=0.05, max_dist=8, unit=2, prio=5, poly=1)
def drink_sip(r, v):
	n = ns(0.8)
	nz = white(n, r)
	f = curve([(0, 900), (0.4, 1500), (0.6, 1200)], n)
	slurp = tv_filter(nz, f, "bp", 5.0)
	am = 0.5 + 0.5 * np.sign(sine(curve([(0, 28), (0.6, 40)], n), n) + lp(r.standard_normal(n), 30) * 8)
	slurp *= (0.5 + 0.5 * am) * curve([(0, 0), (0.08, 1), (0.55, 0.8), (0.65, 0)], n, "smooth")
	m = ns(0.3)
	gulp = sine(curve([(0, 330), (0.15, 160)], m), m) * env_perc(m, 0.005, 0.2) * 0.5
	place(slurp, gulp, 0.6)
	return fade(slurp, 0.002, 0.05)


# ============================================================================
#  Devices
# ============================================================================
@sound("console_beep", target=-22, pitch_var=0.02, max_dist=12, unit=3, prio=3, poly=3)
def console_beep(r, v):
	n = ns(0.14)
	b = (sine(1320, n) + 0.22 * sine(2640, n) + 0.08 * square(1320, n)) * env_adsr(n, 0.003, 0.02, 0.7, 0.05)
	return fade(verb_mono(b, "small", 0.1), 0.001, 0.03)


@sound("console_confirm", target=-20, pitch_var=0.0, max_dist=14, unit=3, prio=5, poly=2)
def console_confirm(r, v):
	n = ns(0.45)
	out = np.zeros(n)
	for i, f in enumerate((1046.5, 1318.5, 1568.0)):
		m = ns(0.12)
		t = (sine(f, m) + 0.2 * sine(2 * f, m)) * env_adsr(m, 0.003, 0.02, 0.6, 0.06)
		place(out, t * 0.6, i * 0.075)
	return fade(verb_mono(out, "small", 0.18), 0.001, 0.08)


@sound("console_progress", loop=True, target=-26, pitch_var=0.0, max_dist=10, unit=3, prio=3, poly=2)
def console_progress(r, v):
	L = ns(2.0)
	out = np.zeros(L)
	scale = [1568.0, 1760.0, 2093.0, 2349.3, 2637.0, 3136.0]
	t = 0.0
	while t < 2.0:
		m = ns(r.uniform(0.015, 0.035))
		f = scale[r.integers(0, len(scale))]
		place(out, sine(f, m) * env_adsr(m, 0.002, 0.005, 0.7, 0.008) * r.uniform(0.25, 0.55), t, wrap=True)
		t += r.uniform(0.045, 0.12)
	for k in range(8):
		m = ns(0.02)
		place(out, hp(white(m, r), 3000) * env_perc(m, 0.0003, 0.01) * 0.25, k * 0.25, wrap=True)
	tt = taxis(L)
	out += (np.sin(2 * np.pi * 120 * tt) * 0.04 + np.sin(2 * np.pi * 240 * tt) * 0.02)
	return out


@sound("scanner_calibrate", loop=True, target=-24, pitch_var=0.0, max_dist=12, unit=3, prio=3, poly=2)
def scanner_calibrate(r, v):
	L = ns(3.0)
	t = taxis(L)
	f = 700 + 700 * (0.5 - 0.5 * np.cos(2 * np.pi * t / 1.5))
	sweep = (sine(f, L) * 0.6 + tri(f * 0.5, L) * 0.2) * 0.35
	sweep = sweep * (0.75 + 0.25 * np.sin(2 * np.pi * 12 * t))
	out = sweep.copy()
	for k in range(2):
		m = ns(0.5)
		ping = sine(2400, m) * env_perc(m, 0.002, 0.45) * 0.35
		ping = mono(convolve(ping, ir("small"), wet=0.4, tail=False))
		place(out, ping, k * 1.5 + 0.75, wrap=True)
	out += np.sin(2 * np.pi * 100 * t) * 0.05 + np.sin(2 * np.pi * 300 * t) * 0.015
	return out


@sound("airlock_hiss", target=-17, pitch_var=0.04, max_dist=30, unit=6, prio=6, poly=2)
def airlock_hiss(r, v):
	n = ns(3.0)
	clunk = metal_hit(n, r, base=140, n_modes=9, decay=0.5, brightness=0.6) * 0.5
	clunk += sat(kick(n, 110, 45, 0.04, 0.3, 0.4, r), 1.4) * 0.7
	nz = white(n, r)
	hiss = tv_filter(hp(nz, 1400), curve([(0, 14000), (1.5, 9000), (2.9, 4500)], n, "exp"), "lp", 0.7)
	hiss *= curve([(0, 0), (0.08, 0), (0.18, 1.0), (1.7, 0.85), (2.95, 0)], n, "smooth")
	hiss *= 1.0 + 0.12 * np.sin(2 * np.pi * 23 * taxis(n)) + 0.08 * lp(r.standard_normal(n), 12) * 6
	whoosh = lp(white(n, r), 350) * curve([(0, 0), (0.15, 0.6), (1.2, 0.3), (2.6, 0)], n, "smooth")
	return fade(verb_mono(clunk + hiss * 0.8 + whoosh * 0.8, "metal_room", 0.15), 0.0005, 0.2)


@sound("pickup_item", target=-21, pitch_var=0.05, max_dist=12, unit=3, prio=5, poly=2)
def pickup_item(r, v):
	n = ns(0.4)
	click = hp(white(n, r), 2000) * env_perc(n, 0.0003, 0.012) * 0.7
	clink = metal_hit(n, r, base=680, n_modes=7, decay=0.18) * 0.3
	whoosh = bp(white(n, r), 600, 2500) * curve([(0, 0), (0.08, 0.6), (0.3, 0)], n, "smooth") * 0.4
	rat = bp(white(n, r), 2000, 6000) * np.abs(sine(55, n)) * env_perc(n, 0.002, 0.08) * 0.25
	out = whoosh.copy()
	place(out, click + clink + rat, 0.05)
	return fade(out, 0.001, 0.05)


def _motor(n, f0, f1, r):
	f = curve([(0, f0), (n / SR, f1)], n)
	m = lp(saw(f, n) * 0.5 + sine(f * 2, n) * 0.3 + square(f * 0.5, n) * 0.2, 1800)
	return m * (1.0 + 0.1 * np.sin(2 * np.pi * 31 * taxis(n)))


@sound("door_open", target=-18, pitch_var=0.04, max_dist=25, unit=5, prio=5, poly=3)
def door_open(r, v):
	n = ns(1.25)
	hiss = hp(white(n, r), 2000) * curve([(0, 0), (0.02, 1), (0.25, 0.2), (0.4, 0)], n, "smooth") * 0.6
	mot = _motor(ns(0.85), 180, 320, r) * curve([(0, 0), (0.1, 1), (0.7, 0.8), (0.85, 0)], ns(0.85), "smooth") * 0.4
	slide = lp(white(ns(0.85), r), 600) * 0.4
	out = hiss
	place(out, mot + slide * curve([(0, 0), (0.15, 1), (0.85, 0)], ns(0.85), "smooth"), 0.08)
	m = ns(0.3)
	clunk = metal_hit(m, r, base=210, n_modes=8, decay=0.25, brightness=0.6) * 0.4 + kick(m, 100, 50, 0.03, 0.12, 0.3, r) * 0.6
	place(out, clunk, 0.92)
	return fade(verb_mono(out, "metal_room", 0.12), 0.0005, 0.1)


@sound("door_close", target=-18, pitch_var=0.04, max_dist=25, unit=5, prio=5, poly=3)
def door_close(r, v):
	n = ns(1.15)
	m0 = ns(0.75)
	mot = _motor(m0, 320, 190, r) * curve([(0, 0), (0.08, 1), (0.6, 0.8), (0.75, 0)], m0, "smooth") * 0.4
	slide = lp(white(m0, r), 600) * curve([(0, 0), (0.1, 1), (0.75, 0.4)], m0, "smooth") * 0.4
	out = np.zeros(n)
	place(out, mot + slide, 0.0)
	m = ns(0.35)
	thunk = sat(kick(m, 120, 45, 0.03, 0.2, 0.6, r) * 1.4, 1.5) * 0.7 + metal_hit(m, r, base=160, n_modes=8, decay=0.3) * 0.4
	place(out, thunk, 0.72)
	place(out, hp(white(ns(0.03), r), 2500) * env_perc(ns(0.03), 0.0003, 0.012) * 0.4, 0.84)
	seal = hp(white(ns(0.3), r), 3000) * curve([(0, 0), (0.02, 0.4), (0.3, 0)], ns(0.3), "smooth")
	place(out, seal, 0.78)
	return fade(verb_mono(out, "metal_room", 0.12), 0.0005, 0.1)


# ============================================================================
#  Power
# ============================================================================
def _hum(f, n, harmonics=8, bright=0.75):
	out = np.zeros(n)
	for k in range(1, harmonics + 1):
		out += sine(f * k, n) * (bright ** (k - 1)) / k ** 0.5
	return out


@sound("power_down", target=-15, pitch_var=0.0, prio=9, poly=1, stereo=True)
def power_down(r, v):
	n = ns(4.0)
	f = curve([(0, 120), (0.3, 110), (2.8, 18)], n, "exp")
	hum = _hum(f, n, 10, 0.8) * curve([(0, 0.9), (0.5, 1.0), (3.2, 0.0)], n, "smooth") * 0.45
	hum = sat(hum, 1.6)
	whine = sine(curve([(0, 3800), (2.6, 180)], n, "exp"), n) * curve([(0, 0.18), (2.4, 0.0)], n, "smooth")
	zap = bp(crackle(n, r, curve([(0, 9000), (0.25, 600), (0.5, 0)], n), 0.6), 1500, 9000) * 0.7
	thoom = sine(curve([(0, 70), (0.6, 28)], n), n) * env_perc(n, 0.004, 1.6) * 0.9
	out = hum + whine + zap + thoom
	for t0, base in ((0.02, 190), (0.35, 150), (0.8, 120), (1.4, 95)):
		m = ns(0.4)
		cl = metal_hit(m, r, base=base, n_modes=8, decay=0.3, brightness=0.6) * 0.35 + kick(m, 110, 50, 0.03, 0.15, 0.5, r) * 0.45
		place(out, cl, t0)
	st = stereoize(out, r, 0.25)
	return fade(verb_st(st, "hall", 0.14), 0.0005, 0.4)


@sound("power_up", target=-15, pitch_var=0.0, prio=9, poly=1, stereo=True)
def power_up(r, v):
	n = ns(3.4)
	m = ns(0.4)
	out = np.zeros(n)
	place(out, metal_hit(m, r, base=170, n_modes=8, decay=0.3) * 0.4 + kick(m, 120, 50, 0.03, 0.18, 0.5, r) * 0.5, 0.0)
	wf = curve([(0, 300), (1.65, 5200)], n, "exp")
	whine = (sine(wf, n) + 0.3 * sine(wf * 2.01, n)) * curve([(0, 0), (0.2, 0.05), (1.6, 0.22), (1.68, 0.0)], n, "smooth")
	out += whine
	hf = curve([(0, 22), (1.7, 100), (3.4, 100)], n, "exp")
	hum = sat(_hum(hf, n, 10, 0.78) * curve([(0, 0), (0.5, 0.25), (1.8, 0.6), (2.6, 0.45), (3.4, 0.0)], n, "smooth"), 1.5) * 0.6
	out += hum
	for t0 in (1.72, 1.98, 2.27):
		k = ns(0.8)
		thunk = sat(kick(k, 130, 42, 0.04, 0.35, 0.7, r) * 1.5, 1.4) * 0.6 + metal_hit(k, r, base=r.uniform(120, 170), n_modes=9, decay=0.6, brightness=0.6) * 0.35
		place(out, thunk, t0)
	st = stereoize(out, r, 0.25)
	return fade(verb_st(st, "hall", 0.16), 0.0005, 0.3)


@sound("lever_pull", target=-16, pitch_var=0.03, max_dist=20, unit=4, prio=8, poly=2)
def lever_pull(r, v):
	n = ns(1.1)
	m = ns(0.55)
	scrape = bp(white(m, r), 700, 3200) * (0.6 + 0.4 * np.abs(lp(r.standard_normal(m), 40) * 10)) * curve([(0, 0), (0.05, 1), (0.5, 0.7), (0.55, 0)], m, "smooth") * 0.4
	creak = sine(curve([(0, 880), (0.5, 640)], m), m) * (0.5 + 0.5 * np.sin(2 * np.pi * 9 * taxis(m))) * curve([(0, 0), (0.1, 0.12), (0.5, 0)], m, "smooth")
	out = np.zeros(n)
	place(out, scrape + creak, 0.0)
	k = ns(0.6)
	clunk = metal_hit(k, r, base=150, n_modes=10, decay=0.55, brightness=0.7) * 0.5 + sat(kick(k, 125, 48, 0.03, 0.25, 0.8, r) * 1.6, 1.5) * 0.65
	place(out, clunk, 0.52)
	place(out, bp(white(ns(0.15), r), 2500, 7000) * np.abs(sine(60, ns(0.15))) * env_perc(ns(0.15), 0.001, 0.1) * 0.3, 0.55)
	return fade(verb_mono(out, "metal_room", 0.14), 0.0005, 0.12)


@sound("breaker_click", target=-18, pitch_var=0.04, max_dist=18, unit=4, prio=6, poly=3)
def breaker_click(r, v):
	n = ns(0.35)
	snap = hp(white(n, r), 2500) * env_perc(n, 0.0002, 0.006)
	ring = metal_hit(n, r, base=1700, n_modes=6, decay=0.08, brightness=1.2) * 0.3
	arc = bp(crackle(n, r, curve([(0, 6000), (0.04, 0)], n), 0.4), 2000, 9000) * 0.6
	thump = kick(n, 160, 70, 0.02, 0.06, 0.0, r) * 0.4
	return fade(verb_mono(snap * 0.9 + ring + arc + thump, "metal_room", 0.08), 0.0002, 0.05)


@sound("electric_buzz", loop=True, target=-22, pitch_var=0.0, max_dist=15, unit=3, prio=3, poly=3)
def electric_buzz(r, v):
	L = ns(2.0)
	t = taxis(L)
	base = np.sin(2 * np.pi * 50 * t)
	buzz = np.clip(base * 3.0, -1, 1) * 0.5 + np.sin(2 * np.pi * 100 * t) * 0.3
	buzz = bp(np.concatenate([buzz, buzz]), 90, 3200)[L:]  # steady-state filtering (periodic)
	buzz *= 0.75 + 0.25 * np.abs(np.sin(2 * np.pi * 50 * t))
	out = buzz * 0.5
	for k in range(5):
		m = ns(r.uniform(0.03, 0.12))
		cr = bp(crackle(m, r, 5000, 0.4), 1500, 8000) * env_adsr(m, 0.002, 0.01, 0.8, 0.01) * r.uniform(0.3, 0.7)
		place(out, cr, r.uniform(0, 2.0), wrap=True)
	return out


@sound("sparks", variants=3, target=-17, pitch_var=0.08, max_dist=25, unit=4, prio=5, poly=4)
def sparks(r, v):
	dur = (0.7, 0.9, 1.1)[v]
	n = ns(dur)
	cr = bp(crackle(n, r, curve([(0, 9000), (0.1, 5000), (dur * 0.7, 300), (dur, 0)], n), 0.45), 2000, 10000) * 1.1
	out = cr
	for i in range(3 + v):
		m = ns(0.04)
		z = sine(curve([(0, r.uniform(2500, 4500)), (0.035, r.uniform(500, 900))], m), m) * env_perc(m, 0.0005, 0.03)
		place(out, z * 0.35, r.uniform(0, dur * 0.4))
	sizzle = hp(white(n, r), 4000) * env_perc(n, 0.002, dur * 0.8) * 0.25
	pop = kick(ns(0.1), 220, 90, 0.01, 0.05, 0.6, r) * 0.4
	place(out, pop, 0.0)
	return fade(verb_mono(out + sizzle, "metal_room", 0.1), 0.0003, 0.1)


@sound("siren", loop=True, target=-15, pitch_var=0.0, max_dist=60, unit=10, prio=8, poly=2)
def siren(r, v):
	P = 2.4
	L = ns(P * 2)
	t = taxis(L)
	u = 0.5 - 0.5 * np.cos(2 * np.pi * t / P)
	f = 600.0 + 620.0 * u ** 0.9
	f = lf_curve(f * (1.0 + 0.004 * np.sin(2 * np.pi * lf(6.0, L) * t)))
	# band-limited horn: saw + square through a horn formant + soft distortion
	tone = saw(np.concatenate([f, f]), 2 * L)[L:] * 0.55 + square(np.concatenate([f, f]), 2 * L, 0.42)[L:] * 0.35
	tone2 = np.concatenate([tone, tone])
	tone2 = lp(tone2, 3400, 2)
	tone2 = peak(tone2, 1250, 5.0, 1.2)
	tone2 = hp(tone2, 300)
	tone = tone2[L:]
	tone = sat(tone * 1.6, 1.8)
	amp = 0.8 + 0.2 * u
	out = tone * amp
	out = convolve_circular(np.vstack([out, out]), ir("metal_room"), wet=0.35, dry=1.0)[0]
	return out


# ============================================================================
#  Weapon
# ============================================================================
@sound("blaster_equip", target=-18, pitch_var=0.02, max_dist=10, unit=3, prio=7, poly=1)
def blaster_equip(r, v):
	n = ns(1.0)
	grab = hp(white(n, r), 1800) * env_perc(n, 0.0003, 0.015) * 0.6 + metal_hit(n, r, base=520, n_modes=7, decay=0.12) * 0.25
	wf = curve([(0, 400), (0.55, 2400)], n, "exp")
	whine = (sine(wf, n) + 0.25 * saw(wf * 0.5, n)) * curve([(0, 0), (0.08, 0.1), (0.55, 0.3), (0.62, 0)], n, "smooth")
	whine *= 1.0 + 0.4 * np.sin(2 * np.pi * curve([(0, 8), (0.55, 30)], n) * taxis(n))
	m = ns(0.45)
	ding = fm(2400, 2.0, curve([(0, 1.5), (0.3, 0.1)], m), m) * env_perc(m, 0.002, 0.4) * 0.3
	out = grab + whine * 0.5
	place(out, ding, 0.58)
	hum = sine(120, n) * curve([(0, 0), (0.6, 0.15), (1.0, 0)], n, "smooth") + sine(240, n) * curve([(0, 0), (0.6, 0.06), (1.0, 0)], n, "smooth")
	return fade(verb_mono(out + hum, "metal_room", 0.1), 0.0005, 0.1)


@sound("blaster_fire", variants=4, target=-13, pitch_var=0.04, max_dist=40, unit=6, prio=9, poly=6)
def blaster_fire(r, v):
	n = ns(0.6)
	f_hi = 2300 + 180 * v + r.uniform(-60, 60)
	f = curve([(0, f_hi), (0.11, 150 + 10 * v), (0.4, 95)], n, "exp")
	zap = (sine(f, n) + 0.35 * saw(f * 0.5, n)) * env_perc(n, 0.0008, 0.17)
	sizz = fm(f * 1.5, 1.41, curve([(0, 6.0), (0.1, 0.4)], n), n) * env_perc(n, 0.0005, 0.07) * 0.45
	body = kick(n, 165, 55, 0.025, 0.22, 0.0, r) * 0.95
	crack = hp(white(n, r), 3000) * env_perc(n, 0.0003, 0.02) * 0.45
	out = sat((zap * 0.7 + sizz + body + crack) * 1.3, 1.6)
	out = lp(out, 12000)
	echo = np.zeros(n)
	place(echo, lp(out, 3000) * 0.18, 0.09)
	place(echo, lp(out, 2000) * 0.07, 0.19)
	out = out + echo
	return fade(verb_mono(out, "metal_room", 0.16), 0.0003, 0.12)


@sound("blaster_reload", target=-18, pitch_var=0.02, max_dist=10, unit=3, prio=7, poly=1)
def blaster_reload(r, v):
	n = ns(1.55)
	out = np.zeros(n)
	cl = lambda base, dec: hp(white(ns(0.2), r), 1800) * env_perc(ns(0.2), 0.0003, 0.012) * 0.6 + metal_hit(ns(0.2), r, base=base, n_modes=7, decay=dec) * 0.3
	place(out, cl(900, 0.08), 0.0)
	m = ns(0.25)
	slide = bp(white(m, r), 1200, 5000) * curve([(0, 0), (0.05, 1), (0.22, 0)], m, "smooth") * 0.35
	place(out, slide, 0.06)
	place(out, bp(white(ns(0.25), r), 400, 1800) * curve([(0, 0), (0.08, 0.5), (0.25, 0)], ns(0.25), "smooth"), 0.2)
	k = ns(0.3)
	clunk = metal_hit(k, r, base=330, n_modes=8, decay=0.2) * 0.5 + kick(k, 140, 60, 0.02, 0.1, 0.6, r) * 0.5
	place(out, clunk, 0.62)
	place(out, cl(1300, 0.06), 0.77)
	w = ns(0.62)
	wf = curve([(0, 600), (0.6, 3200)], w, "exp")
	whine = (sine(wf, w) + 0.2 * sine(wf * 2, w)) * curve([(0, 0), (0.1, 0.12), (0.58, 0.25), (0.62, 0)], w, "smooth")
	place(out, whine, 0.82)
	d = ns(0.35)
	place(out, fm(2637, 2.0, curve([(0, 1.2), (0.2, 0.1)], d), d) * env_perc(d, 0.002, 0.3) * 0.28, 1.42)
	return fade(verb_mono(out, "metal_room", 0.1), 0.0003, 0.08)


@sound("blaster_empty", target=-21, pitch_var=0.04, max_dist=8, unit=2, prio=5, poly=2)
def blaster_empty(r, v):
	n = ns(0.3)
	c1 = hp(white(n, r), 2000) * env_perc(n, 0.0002, 0.008) * 0.7
	out = c1 + metal_hit(n, r, base=1100, n_modes=5, decay=0.05) * 0.2
	place(out, hp(white(ns(0.03), r), 2500) * env_perc(ns(0.03), 0.0002, 0.006) * 0.5, 0.045)
	fz = bp(crackle(ns(0.06), r, 4000, 0.3), 2500, 9000) * 0.25
	place(out, fz, 0.06)
	m = ns(0.12)
	place(out, sine(curve([(0, 520), (0.1, 300)], m), m) * env_perc(m, 0.002, 0.1) * 0.2, 0.08)
	return fade(out, 0.0002, 0.04)


@sound("laser_impact", variants=3, target=-17, pitch_var=0.06, max_dist=30, unit=4, prio=5, poly=6)
def laser_impact(r, v):
	n = ns(0.5)
	sizzle = (bp(crackle(n, r, curve([(0, 7000), (0.2, 400)], n), 0.4), 2000, 10000) + hp(white(n, r), 4000) * 0.3) * env_perc(n, 0.001, 0.22)
	ping = metal_hit(n, r, base=r.uniform(1100, 1900) / 2.3, n_modes=8, decay=0.25, brightness=1.2) * 0.35
	thump = kick(n, 130, 60, 0.02, 0.08, 0.4, r) * 0.5
	m = ns(0.05)
	zap = np.zeros(n)
	place(zap, sine(curve([(0, 2000 + 300 * v), (0.04, 400)], m), m) * env_perc(m, 0.0005, 0.04) * 0.35, 0.0)
	return fade(verb_mono(sizzle * 0.7 + ping + thump + zap, "metal_room", 0.1), 0.0003, 0.08)


# ============================================================================
#  Enemies
# ============================================================================
@sound("key_fly_loop", loop=True, target=-23, pitch_var=0.08, max_dist=14, unit=2.5, prio=3, poly=4)
def key_fly_loop(r, v):
	L = ns(3.0)
	n = L + ns(0.3)
	t = taxis(n)
	wob = 1.0 + 0.01 * np.sin(2 * np.pi * lf(0.7, L) * t)
	drone = lp(saw(lf(92, L) * wob, n) + saw(lf(93.7, L) * wob, n) + 0.5 * square(lf(184.5, L), n, 0.3), 650) * 0.22
	flutter = bp(white(n, r), 450, 2200) * (0.5 + 0.5 * np.abs(np.sin(2 * np.pi * lf(21, L) * t))) ** 2 * 0.35
	whine = sine(lf(1760, L) * (1 + 0.006 * np.sin(2 * np.pi * lf(5.5, L) * t)), n) * 0.025
	out = drone + flutter + whine
	out = loop_crossfade(out, L, ns(0.3))
	jg = np.zeros(L)
	for k in range(6):
		m = ns(0.12)
		hit = metal_hit(m, r, base=r.uniform(900, 2000), n_modes=6, decay=r.uniform(0.05, 0.1), brightness=1.3)
		place(jg, hit * r.uniform(0.15, 0.35), r.uniform(0, 3.0), wrap=True)
	return out + jg


@sound("key_attack", variants=3, target=-16, pitch_var=0.05, max_dist=25, unit=4, prio=8, poly=4)
def key_attack(r, v):
	n = ns(0.8)
	t = taxis(n)
	f = curve([(0, 260 + 40 * v), (0.45, 820 + 60 * v), (0.6, 600)], n, "exp")
	shriek = saw(f, n) * np.sin(2 * np.pi * (131 + 17 * v) * t)  # ring-mod metal
	shriek = bp(shriek, 400, 5000) * curve([(0, 0), (0.35, 0.6), (0.5, 1.0), (0.62, 0)], n, "smooth")
	scr = tv_filter(white(n, r), curve([(0, 1500), (0.5, 5200)], n, "exp"), "bp", 6.0) * curve([(0, 0), (0.45, 0.8), (0.6, 0)], n, "smooth")
	jg = jangle(n, r, count=14, span=0.45, gain=0.6)
	wh = tv_filter(white(n, r), curve([(0, 400), (0.5, 400), (0.75, 2600)], n, "exp"), "bp", 1.5) * curve([(0, 0), (0.48, 0), (0.6, 0.9), (0.8, 0)], n, "smooth")
	out = sat((shriek * 0.6 + scr * 0.35 + jg + wh * 0.7) * 1.4, 1.6)
	return fade(verb_mono(out, "metal_room", 0.15), 0.002, 0.08)


@sound("key_hit", variants=3, target=-16, pitch_var=0.06, max_dist=30, unit=4, prio=7, poly=5)
def key_hit(r, v):
	n = ns(0.5)
	clang = metal_hit(n, r, base=r.uniform(850, 1300) / 2.0, n_modes=10, decay=0.38, brightness=1.4, inharm=1.1) * 0.7
	thump = kick(n, 170, 70, 0.02, 0.08, 0.7, r) * 0.6
	t = taxis(n)
	m = ns(0.18)
	sq = formant_voice(curve([(0, 640 + 60 * v), (0.15, 420)], m), m, "i", r, breath=0.2) * np.sin(2 * np.pi * 97 * taxis(m))
	sq *= curve([(0, 0), (0.02, 1), (0.18, 0)], m, "smooth") * 0.25
	out = clang + thump
	place(out, sq, 0.01)
	return fade(verb_mono(sat(out * 1.2, 1.4), "metal_room", 0.1), 0.0003, 0.08)


@sound("key_death", variants=3, target=-14, pitch_var=0.05, max_dist=40, unit=5, prio=8, poly=5)
def key_death(r, v):
	n = ns(1.6)
	boom = sat(kick(n, 120, 40, 0.04, 0.5, 0.8, r) * 1.6, 1.6) * 0.7
	burst = lp(white(n, r), 2500) * env_perc(n, 0.001, 0.25) * 0.6
	out = boom + burst
	for i in range(4 + v):
		m = ns(0.7)
		c = metal_hit(m, r, base=r.uniform(300, 900), n_modes=9, decay=r.uniform(0.3, 0.6), brightness=1.2)
		place(out, c * r.uniform(0.2, 0.45), r.uniform(0.0, 0.3))
	cr = bp(crackle(n, r, curve([(0, 4000), (0.3, 300), (1.0, 0)], n), 1.0), 900, 7000) * 0.5
	m = ns(1.0)
	scream = formant_voice(curve([(0, 950 - 80 * v), (0.9, 160)], m, "exp"), m, "i", r, breath=0.3)
	scream = scream * np.sin(2 * np.pi * (113 + 21 * v) * taxis(m)) * curve([(0, 0), (0.04, 1), (0.6, 0.4), (1.0, 0)], m, "smooth") * 0.3
	place(out, sat(scream * 2, 1.5), 0.02)
	sparkle = jangle(n, r, count=16, span=1.0, start=0.1, gain=0.35)
	out = out + cr + sparkle
	return fade(verb_mono(out, "metal_room", 0.18), 0.0003, 0.2)


@sound("hull_breach", variants=3, target=-13, pitch_var=0.04, max_dist=60, unit=8, prio=9, poly=4)
def hull_breach(r, v):
	n = ns(2.8)
	boom = sat(kick(n, 75, 28, 0.08, 1.3, 1.0, r) * 2.0, 1.8) * 0.8
	blast = sat(lp(white(n, r), 1800) * env_perc(n, 0.002, 0.5) * 1.5, 1.5) * 0.6
	m = ns(1.1)
	nz = white(m, r) * 0.6 + saw(curve([(0, 160 + 30 * v), (1.0, 95)], m), m) * 0.3
	tear = np.zeros(m)
	for k in range(4):
		fc = curve([(0, r.uniform(500, 1400)), (1.0, r.uniform(300, 900))], m) * (1 + 0.05 * lp(r.standard_normal(m), 20) * 10)
		tear += tv_filter(nz, fc, "bp", 18.0)
	tear = sat(tear * 2.5, 1.5) * curve([(0, 0), (0.08, 1), (0.6, 0.6), (1.1, 0)], m, "smooth") * 0.45
	out = boom + blast
	place(out, tear, 0.06)
	for i in range(9):
		k = ns(0.35)
		place(out, metal_hit(k, r, base=r.uniform(400, 1500), n_modes=7, decay=r.uniform(0.1, 0.25)) * r.uniform(0.08, 0.25), r.uniform(0.15, 1.4))
	hiss = hp(white(n, r), 1800) * curve([(0, 0), (0.1, 0.5), (0.8, 0.35), (2.7, 0)], n, "smooth") * 0.5
	out += hiss
	return fade(verb_mono(out, "metal_room", 0.2), 0.0003, 0.3)


# ============================================================================
#  Ambience loops (stereo)
# ============================================================================
@sound("amb_ship_hum", folder="amb", bus="Ambience", loop=True, target=-26, mode="lufs", stereo=True, pitch_var=0.0,
	kind="amb", max_dist=40, unit=10, prio=2, poly=2)
def amb_ship_hum(r, v):
	L = ns(24.0)
	xf = ns(2.0)
	n = L + xf
	t = taxis(n)
	chans = []
	for c in range(2):
		hum = np.zeros(n)
		for k, f in enumerate((55.0, 110.0, 165.0, 220.0, 330.0)):
			drift = 0.6 + 0.4 * np.sin(2 * np.pi * lf(0.05 + 0.02 * k + 0.01 * c, L) * t + r.random() * 6.28)
			hum += np.sin(2 * np.pi * lf(f * (1 + 0.0008 * c), L) * t) * drift * (0.5 / (k + 1))
		vent = lp(pink(n, r), 900) * 0.35 + bp(pink(n, r), 300, 2400) * 0.12 * (0.7 + 0.3 * np.sin(2 * np.pi * lf(0.08, L) * t + c))
		chans.append(hum * 0.5 + vent)
	x = np.vstack(chans)
	pulse = np.zeros(n)
	k = ns(0.5)
	thump = lp(kick(k, 70, 40, 0.05, 0.3, 0.0, r), 200)
	tt = 0.0
	while tt < n / SR:
		place(pulse, thump * 0.12, tt)
		tt += 1.25
	x += np.vstack([pulse, pulse])
	x = loop_crossfade(x, L, xf)
	for i in range(2):
		m = ns(1.2)
		creak = metal_hit(m, r, base=r.uniform(180, 320), n_modes=7, decay=0.9, brightness=0.5)
		creak = lp(creak, 1500) * 0.05
		place(x, pan(creak, r.uniform(-0.8, 0.8)), r.uniform(1.0, 22.0), wrap=True)
	return x


@sound("amb_engine", folder="amb", bus="Ambience", loop=True, target=-24, mode="lufs", stereo=True, pitch_var=0.0,
	kind="amb", max_dist=40, unit=10, prio=2, poly=2)
def amb_engine(r, v):
	L = ns(16.0)
	xf = ns(2.0)
	n = L + xf
	t = taxis(n)
	chans = []
	for c in range(2):
		rumble = lp(brown(n, r), 180) * (0.75 + 0.25 * np.sin(2 * np.pi * lf(0.2, L) * t + c))
		turb = np.zeros(n)
		for k, f in enumerate((110.0, 220.0, 330.0, 440.0, 660.0)):
			turb += np.sin(2 * np.pi * lf(f * (1 + 0.0015 * (c - 0.5)), L) * t) * (0.25 / (k + 1))
		whoosh = bp(pink(n, r), 300, 1200) * 0.25
		throb = 0.75 + 0.25 * np.sin(2 * np.pi * lf(2.8, L) * t) ** 2
		chans.append((rumble * 0.9 + turb * 0.5 + whoosh) * throb)
	x = np.vstack(chans)
	return loop_crossfade(x, L, xf)


@sound("amb_orbit", folder="amb", bus="Ambience", loop=True, target=-27, mode="lufs", stereo=True, pitch_var=0.0,
	kind="amb", max_dist=40, unit=10, prio=2, poly=2)
def amb_orbit(r, v):
	L = ns(24.0)
	xf = ns(3.0)
	n = L + xf
	t = taxis(n)
	chans = []
	for c in range(2):
		hum = (np.sin(2 * np.pi * 55 * t) * 0.3 + np.sin(2 * np.pi * 110 * t) * 0.12) * (0.8 + 0.2 * np.sin(2 * np.pi * lf(0.06, L) * t + c))
		wind = tv_filter(pink(n, r), 600 + 400 * np.sin(2 * np.pi * lf(0.045, L) * t + c * 1.3), "bp", 0.9) * 0.4
		tones = np.zeros(n)
		for k, f in enumerate((220.0, 329.6, 493.9, 659.3)):
			tones += np.sin(2 * np.pi * lf(f * (1 + 0.002 * c), L) * t) * (0.5 + 0.5 * np.sin(2 * np.pi * lf(0.03 + 0.017 * k, L) * t + k + c)) ** 3 * 0.05
		chans.append(hum * 0.6 + wind + tones)
	x = np.vstack(chans)
	x = loop_crossfade(x, L, xf)
	for i in range(3):
		m = ns(0.8)
		st = bp(crackle(m, r, 600, 2.0), 1200, 5000) * curve([(0, 0), (0.2, 1), (0.8, 0)], m, "smooth") * 0.06
		place(x, pan(st, r.uniform(-0.6, 0.6)), r.uniform(0.5, 23.0), wrap=True)
	return x


# ============================================================================
#  Cutscene SFX (stereo, mostly non-positional)
# ============================================================================
def _rocket_noise(n, r, intensity, dark=1.0, crack_rate=450.0):
	"""Turbulent rocket roar (stereo): rumble + mid turbulence + signature crackle."""
	t = taxis(n)
	chans = []
	for c in range(2):
		fl_slow = 0.75 + 0.25 * lp(r.standard_normal(n), 1.5) * 25
		fl_fast = 0.8 + 0.2 * lp(r.standard_normal(n), 9.0) * 9
		low = lp(brown(n, r), 260 * dark) * fl_slow
		mid = bp(pink(n, r), 180, 2400 * dark) * fl_fast * 0.55
		cr = crackle(n, r, crack_rate * intensity, 2.5, 2.2)
		cr = bp(cr, 400, 6000 * dark)
		cr = np.tanh(cr * 1.5 + 0.2) - np.tanh(0.2)
		sub = (np.sin(2 * np.pi * 31 * t + c) * 0.4 + np.sin(2 * np.pi * 46 * t) * 0.25) * fl_slow
		chans.append(low * 0.9 + mid + cr * 0.32 + sub * 0.35)
	x = np.vstack(chans)
	return x * intensity


@sound("rocket_ignition", target=-13, stereo=True, pitch_var=0.0, prio=9, poly=1, max_dist=500, unit=60)
def rocket_ignition(r, v):
	n = ns(4.2)
	t = taxis(n)
	spark = np.vstack([bp(crackle(n, r, curve([(0, 2500), (0.2, 900), (0.6, 0)], n), 0.5), 1500, 9000)] * 2) * 0.35
	whump = sat(kick(n, 65, 26, 0.12, 1.8, 1.0, r) * 2.2, 1.8)
	blast = tv_filter(white(n, r), curve([(0, 3000), (1.0, 900)], n, "exp"), "lp", 0.7) * env_perc(n, 0.005, 1.0) * 0.9
	roar = _rocket_noise(n, r, 1.0, 1.0, 420.0) * curve([(0, 0), (0.2, 0.25), (1.2, 0.6), (3.8, 1.0), (4.2, 1.0)], n, "smooth")
	out = roar.copy()
	place(out, np.vstack([whump, whump]) * 0.9, 0.15)
	place(out, np.vstack([blast, blast]), 0.15)
	out += spark
	out = verb_st(out, "outdoor", 0.25, tail=False)
	return fade(out, 0.002, 0.15)


@sound("rocket_engine_loop", loop=True, target=-14, stereo=True, pitch_var=0.0, prio=8, poly=1, max_dist=600, unit=60)
def rocket_engine_loop(r, v):
	L = ns(6.0)
	xf = ns(1.0)
	x = _rocket_noise(L + xf, r, 1.0, 1.0, 450.0)
	return loop_crossfade(x, L, xf)


@sound("liftoff_roar", target=-12, stereo=True, pitch_var=0.0, prio=9, poly=1, max_dist=800, unit=80)
def liftoff_roar(r, v):
	n = ns(9.0)
	x = _rocket_noise(n, r, 1.0, 1.0, 600.0)
	dark = curve([(0, 9000), (3.0, 6000), (9.0, 1500)], n, "exp")
	x = np.vstack([tv_filter(x[c], dark, "lp", 0.7, block=256) for c in range(2)])
	thunder = np.vstack([lp(brown(n, r), 120) for _ in range(2)]) * curve([(0, 0.4), (1.5, 1.2), (5.0, 0.9), (9.0, 0.3)], n, "smooth")
	x = x * curve([(0, 0.7), (0.6, 1.0), (5.0, 0.95), (8.6, 0.25), (9.0, 0)], n, "smooth") + thunder * 0.8
	return fade(verb_st(x, "outdoor", 0.22, tail=False), 0.01, 0.4)


@sound("rocket_rumble", target=-15, stereo=True, pitch_var=0.0, prio=7, poly=1, max_dist=600, unit=60)
def rocket_rumble(r, v):
	n = ns(6.0)
	t = taxis(n)
	chans = []
	for c in range(2):
		b = lp(brown(n, r), 90) * (0.7 + 0.3 * lp(r.standard_normal(n), 2) * 20)
		chans.append(b + np.sin(2 * np.pi * (28 + c) * t) * 0.3)
	x = np.vstack(chans)
	x = sat(x * 1.8, 1.6)  # harmonics for small speakers
	x = x * curve([(0, 0), (0.8, 1), (4.5, 0.9), (6.0, 0)], n, "smooth")
	return fade(x, 0.05, 0.5)


@sound("sonic_whoosh", target=-14, stereo=True, pitch_var=0.03, prio=7, poly=2, max_dist=300, unit=30)
def sonic_whoosh(r, v):
	n = ns(3.2)
	t = taxis(n)
	tp = 1.15
	fc = curve([(0, 350), (tp, 3200), (tp + 0.35, 900), (3.2, 300)], n, "exp")
	nz = tv_filter(white(n, r), fc, "bp", 1.6) * 0.8 + tv_filter(pink(n, r), fc * 0.5, "lp", 0.8) * 0.7
	amp = np.exp(-((t - tp) / 0.45) ** 2) * 1.0 + np.exp(-((t - tp) / 1.2) ** 2) * 0.35
	tone = saw(curve([(0, 175), (tp - 0.1, 165), (tp + 0.25, 108), (3.2, 100)], n), n)
	tone = lp(tone, 1200) * amp * 0.25
	body = lp(brown(n, r), 160) * amp * 0.9
	m = (nz * amp + tone + body)
	p = np.clip((t - tp) / 0.8, -1, 1)
	a = (p + 1) * np.pi / 4
	x = np.vstack([m * np.cos(a), m * np.sin(a)]) * np.sqrt(2)
	return fade(verb_st(x, "hall", 0.15), 0.01, 0.4)


@sound("ship_engine_burn", loop=True, target=-15, stereo=True, pitch_var=0.0, prio=8, poly=1, max_dist=600, unit=60)
def ship_engine_burn(r, v):
	L = ns(5.0)
	xf = ns(1.0)
	n = L + xf
	t = taxis(n)
	chans = []
	for c in range(2):
		throb = 0.7 + 0.3 * np.sin(2 * np.pi * 3.0 * t) ** 2
		deep = (np.sin(2 * np.pi * 41 * t) + 0.5 * np.sin(2 * np.pi * 82 * t) + 0.25 * np.sin(2 * np.pi * 123 * t)) * throb * 0.35
		drone = lp(saw(lf(82 * (1 + 0.003 * c), L), n) + saw(lf(82.6, L), n), 500) * 0.25
		hiss = hp(white(n, r), 3000) * (0.8 + 0.2 * np.sin(2 * np.pi * 17 * t + c)) * 0.12
		turb = lp(brown(n, r), 300) * 0.7
		chans.append(sat(deep + drone + hiss + turb, 1.3))
	x = np.vstack(chans)
	return loop_crossfade(x, L, xf)


@sound("ship_thrusters", target=-16, stereo=True, pitch_var=0.05, prio=6, poly=2, max_dist=300, unit=30)
def ship_thrusters(r, v):
	n = ns(1.9)
	out = np.zeros((2, n))
	for t0, p, d in ((0.0, -0.6, 0.18), (0.32, 0.5, 0.14), (0.58, -0.2, 0.22), (1.05, 0.7, 0.3)):
		m = ns(d + 0.25)
		puff = tv_filter(white(m, r), curve([(0, 9000), (d + 0.2, 1800)], m, "exp"), "lp", 0.7)
		puff = hp(puff, 700) * env_perc(m, 0.004, d)
		pff = lp(white(m, r), 300) * env_perc(m, 0.003, d * 0.6) * 0.8
		click = hp(white(m, r), 2500) * env_perc(m, 0.0003, 0.008) * 0.3
		place(out, pan(puff * 0.8 + pff + click, p), t0)
	return fade(verb_st(out, "hall", 0.12), 0.001, 0.3)


@sound("cinematic_hit", target=-12, stereo=True, pitch_var=0.0, prio=9, poly=2, max_dist=500, unit=50)
def cinematic_hit(r, v):
	n = ns(4.5)
	sub = sine(curve([(0, 85), (1.2, 30)], n, "exp"), n) * env_perc(n, 0.002, 3.0)
	sub = sat(sub * 1.8, 1.6)
	imp = lp(white(n, r), 3500) * env_perc(n, 0.001, 0.35) * 0.9
	metal = metal_hit(n, r, base=110, n_modes=12, decay=2.6, brightness=0.6, inharm=1.2) * 0.35
	boom = kick(n, 120, 40, 0.05, 0.9, 0.8, r) * 0.8
	m = sub * 0.9 + imp + metal + boom
	return fade(verb_st(stereoize(m, r, 0.3), "hall", 0.35), 0.0005, 0.8)
