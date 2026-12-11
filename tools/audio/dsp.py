"""Shared DSP toolkit for the Jupiter Incident 2011 audio generators.

Pure numpy/scipy building blocks (oscillators, noise, filters, envelopes,
saturation, convolution reverb, modal synthesis, limiter, loudness, loop
helpers, OGG export).  Everything is deterministic: every random source takes
an explicit numpy Generator, so re-running the generators reproduces the same
files bit-for-bit (modulo the Vorbis encoder version).
"""
from __future__ import annotations

import os
import subprocess
import tempfile

import numpy as np
from scipy import signal
from scipy.ndimage import minimum_filter1d, uniform_filter1d
import soundfile as sf

SR = 44100
EPS = 1e-12


# ----------------------------------------------------------------------------
#  Basics
# ----------------------------------------------------------------------------
def ns(dur: float) -> int:
	"""Seconds -> sample count."""
	return max(1, int(round(dur * SR)))


def taxis(n: int) -> np.ndarray:
	return np.arange(n) / SR


def rng(seed: int) -> np.random.Generator:
	return np.random.default_rng(seed)


def db(x: float) -> float:
	"""dB -> linear gain."""
	return float(10.0 ** (x / 20.0))


def to_db(x: float) -> float:
	return float(20.0 * np.log10(max(abs(x), EPS)))


def _as_curve(v, n: int) -> np.ndarray:
	if np.ndim(v) == 0:
		return np.full(n, float(v))
	v = np.asarray(v, dtype=np.float64)
	if len(v) >= n:
		return v[:n]
	return np.concatenate([v, np.full(n - len(v), v[-1])])


def curve(points, n: int, shape: str = "lin") -> np.ndarray:
	"""Piecewise curve from [(t_seconds, value), ...]. shape: lin | exp | smooth."""
	t = taxis(n)
	ts = np.array([p[0] for p in points], dtype=np.float64)
	vs = np.array([p[1] for p in points], dtype=np.float64)
	if shape == "exp":
		vs_safe = np.maximum(vs, 1e-6)
		return np.exp(np.interp(t, ts, np.log(vs_safe)))
	if shape == "smooth":
		out = np.empty(n)
		idx = np.clip(np.searchsorted(ts, t, side="right") - 1, 0, len(ts) - 1)
		nxt = np.clip(idx + 1, 0, len(ts) - 1)
		span = np.maximum(ts[nxt] - ts[idx], EPS)
		u = np.clip((t - ts[idx]) / span, 0.0, 1.0)
		u = u * u * (3.0 - 2.0 * u)
		out[:] = vs[idx] + (vs[nxt] - vs[idx]) * u
		return out
	return np.interp(t, ts, vs)


# ----------------------------------------------------------------------------
#  Oscillators (phase-accumulating, polyBLEP band-limited saw/square)
# ----------------------------------------------------------------------------
def phase(freq, n: int, phase0: float = 0.0) -> np.ndarray:
	f = _as_curve(freq, n)
	dt = f / SR
	return (phase0 + np.cumsum(dt) - dt) % 1.0


def sine(freq, n: int, phase0: float = 0.0) -> np.ndarray:
	return np.sin(2.0 * np.pi * phase(freq, n, phase0))


def _polyblep(t: np.ndarray, dt: np.ndarray) -> np.ndarray:
	out = np.zeros_like(t)
	dt = np.maximum(dt, 1e-9)
	m1 = t < dt
	x = t[m1] / dt[m1]
	out[m1] = x + x - x * x - 1.0
	m2 = t > 1.0 - dt
	x = (t[m2] - 1.0) / dt[m2]
	out[m2] = x * x + x + x + 1.0
	return out


def saw(freq, n: int, phase0: float = 0.0) -> np.ndarray:
	f = _as_curve(freq, n)
	dt = f / SR
	ph = (phase0 + np.cumsum(dt) - dt) % 1.0
	return 2.0 * ph - 1.0 - _polyblep(ph, dt)


def square(freq, n: int, pw: float = 0.5, phase0: float = 0.0) -> np.ndarray:
	f = _as_curve(freq, n)
	dt = f / SR
	ph = (phase0 + np.cumsum(dt) - dt) % 1.0
	ph2 = (ph + (1.0 - pw)) % 1.0
	s1 = 2.0 * ph - 1.0 - _polyblep(ph, dt)
	s2 = 2.0 * ph2 - 1.0 - _polyblep(ph2, dt)
	return 0.5 * (s1 - s2)


def tri(freq, n: int, phase0: float = 0.0) -> np.ndarray:
	ph = phase(freq, n, phase0)
	return 2.0 * np.abs(2.0 * ph - 1.0) - 1.0


def supersaw(freq, n: int, r: np.random.Generator, voices: int = 7, detune: float = 0.18, mix_center: float = 0.35) -> np.ndarray:
	"""JP-8000 style supersaw: detuned saws with random phases. detune in semitones (max spread)."""
	f = _as_curve(freq, n)
	out = np.zeros(n)
	offs = np.linspace(-1.0, 1.0, voices)
	for i, o in enumerate(offs):
		ratio = 2.0 ** (o * detune / 12.0)
		g = mix_center if abs(o) < 1e-6 else (1.0 - mix_center) / max(1, voices - 1) * 2.0
		out += g * saw(f * ratio, n, r.random())
	return out / 1.6


def fm(carrier, mod_ratio: float, index, n: int, phase0: float = 0.0) -> np.ndarray:
	"""Simple 2-op FM: sin(2pi fc t + I(t) sin(2pi fm t))."""
	fc = _as_curve(carrier, n)
	idx = _as_curve(index, n)
	m = sine(fc * mod_ratio, n)
	ph = phase(fc, n, phase0)
	return np.sin(2.0 * np.pi * ph + idx * m)


# ----------------------------------------------------------------------------
#  Noise
# ----------------------------------------------------------------------------
def white(n: int, r: np.random.Generator) -> np.ndarray:
	return r.uniform(-1.0, 1.0, n)


def pink(n: int, r: np.random.Generator) -> np.ndarray:
	# Paul Kellet's refined filter approximated with a 3-pole IIR (good enough).
	w = r.standard_normal(n)
	b = [0.049922035, -0.095993537, 0.050612699, -0.004408786]
	a = [1, -2.494956002, 2.017265875, -0.522189400]
	y = signal.lfilter(b, a, w)
	return y / (np.max(np.abs(y)) + EPS)


def brown(n: int, r: np.random.Generator) -> np.ndarray:
	w = r.standard_normal(n)
	y = signal.lfilter([1.0], [1.0, -0.995], w)
	y = hp(y, 15.0)
	return y / (np.max(np.abs(y)) + EPS)


def crackle(n: int, r: np.random.Generator, rate: float, decay_ms: float = 1.5, amp_spread: float = 2.0) -> np.ndarray:
	"""Sparse random impulses (rate per second, may be an array) -> exp-decayed clicks."""
	rate_c = _as_curve(rate, n)
	p = np.clip(rate_c / SR, 0.0, 1.0)
	hits = r.random(n) < p
	amps = np.where(hits, r.standard_normal(n) * np.exp(r.standard_normal(n) * 0.5 * amp_spread), 0.0)
	k = int(max(1, decay_ms * 1e-3 * SR * 6))
	kern = np.exp(-np.arange(k) / (decay_ms * 1e-3 * SR))
	return signal.fftconvolve(amps, kern)[:n]


# ----------------------------------------------------------------------------
#  Filters
# ----------------------------------------------------------------------------
def _sos(kind: str, fc, order: int):
	nyq = SR * 0.5
	if kind == "bandpass":
		lo, hi = fc
		lo = min(max(lo, 5.0), nyq * 0.98)
		hi = min(max(hi, lo * 1.01), nyq * 0.99)
		return signal.butter(order, [lo, hi], btype="bandpass", fs=SR, output="sos")
	f = min(max(float(fc), 5.0), nyq * 0.99)
	return signal.butter(order, f, btype=kind, fs=SR, output="sos")


def lp(x: np.ndarray, fc: float, order: int = 2) -> np.ndarray:
	return signal.sosfilt(_sos("lowpass", fc, order), x, axis=-1)


def hp(x: np.ndarray, fc: float, order: int = 2) -> np.ndarray:
	return signal.sosfilt(_sos("highpass", fc, order), x, axis=-1)


def bp(x: np.ndarray, lo: float, hi: float, order: int = 2) -> np.ndarray:
	return signal.sosfilt(_sos("bandpass", (lo, hi), order), x, axis=-1)


def _biquad(kind: str, f0: float, q: float, gain_db: float = 0.0):
	"""RBJ cookbook biquad -> (b, a)."""
	f0 = min(max(f0, 10.0), SR * 0.49)
	w0 = 2.0 * np.pi * f0 / SR
	cw, sw = np.cos(w0), np.sin(w0)
	alpha = sw / (2.0 * q)
	A = 10.0 ** (gain_db / 40.0)
	if kind == "lp":
		b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
		a = [1 + alpha, -2 * cw, 1 - alpha]
	elif kind == "hp":
		b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
		a = [1 + alpha, -2 * cw, 1 - alpha]
	elif kind == "bp":
		b = [alpha, 0.0, -alpha]
		a = [1 + alpha, -2 * cw, 1 - alpha]
	elif kind == "peak":
		b = [1 + alpha * A, -2 * cw, 1 - alpha * A]
		a = [1 + alpha / A, -2 * cw, 1 - alpha / A]
	elif kind == "lowshelf":
		sq = 2 * np.sqrt(A) * alpha
		b = [A * ((A + 1) - (A - 1) * cw + sq), 2 * A * ((A - 1) - (A + 1) * cw), A * ((A + 1) - (A - 1) * cw - sq)]
		a = [(A + 1) + (A - 1) * cw + sq, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - sq]
	elif kind == "highshelf":
		sq = 2 * np.sqrt(A) * alpha
		b = [A * ((A + 1) + (A - 1) * cw + sq), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - sq)]
		a = [(A + 1) - (A - 1) * cw + sq, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - sq]
	else:
		raise ValueError(kind)
	b = np.array(b) / a[0]
	a = np.array(a) / a[0]
	return b, a


def peak(x: np.ndarray, f0: float, gain_db: float, q: float = 1.0) -> np.ndarray:
	b, a = _biquad("peak", f0, q, gain_db)
	return signal.lfilter(b, a, x, axis=-1)


def shelf(x: np.ndarray, f0: float, gain_db: float, high: bool = True) -> np.ndarray:
	b, a = _biquad("highshelf" if high else "lowshelf", f0, 0.707, gain_db)
	return signal.lfilter(b, a, x, axis=-1)


def reson(x: np.ndarray, f0: float, q: float) -> np.ndarray:
	"""Constant 0 dB peak band-pass resonator."""
	b, a = _biquad("bp", f0, q)
	return signal.lfilter(b, a, x, axis=-1)


def tv_filter(x: np.ndarray, fc, kind: str = "lp", q: float = 0.707, block: int = 64) -> np.ndarray:
	"""Time-varying biquad (cutoff curve per sample), processed in short blocks with state carry."""
	n = x.shape[-1]
	fcs = _as_curve(fc, n)
	out = np.empty_like(x)
	zi = np.zeros(2)
	b_prev = None
	for s in range(0, n, block):
		e = min(n, s + block)
		f = float(np.mean(fcs[s:e]))
		b, a = _biquad(kind, f, q)
		# transposed DF-II state is compatible between similar coefficient sets
		y, zi = signal.lfilter(b, a, x[s:e], zi=zi)
		out[s:e] = y
		b_prev = b
	return out


def comb(x: np.ndarray, delay_s: float, feedback: float, damp: float = 0.2) -> np.ndarray:
	"""Feedback comb (metallic resonance). damp = one-pole LP in the loop (0..0.9)."""
	d = max(1, int(round(delay_s * SR)))
	# IIR: y[n] = x[n] + fb * lp(y[n-d]); with damping approximated by averaging two taps
	a = np.zeros(d + 2)
	a[0] = 1.0
	a[d] = -feedback * (1.0 - damp)
	a[d + 1] = -feedback * damp
	return signal.lfilter([1.0], a, x)


def allpass_chain(x: np.ndarray, delays_ms=(4.7, 7.1, 11.3), g: float = 0.6) -> np.ndarray:
	y = x
	for dms in delays_ms:
		d = max(1, int(dms * 1e-3 * SR))
		b = np.zeros(d + 1)
		a = np.zeros(d + 1)
		b[0] = -g
		b[d] = 1.0
		a[0] = 1.0
		a[d] = -g
		y = signal.lfilter(b, a, y)
	return y


# ----------------------------------------------------------------------------
#  Envelopes
# ----------------------------------------------------------------------------
def env_adsr(n: int, a: float, d: float, s: float, r: float, hold: float | None = None) -> np.ndarray:
	"""ADSR over n samples; release starts at n - r (or after hold if given)."""
	na, nd, nr = ns(a), ns(d), ns(r)
	e = np.full(n, s, dtype=np.float64)
	na = min(na, n)
	e[:na] = np.linspace(0.0, 1.0, na, endpoint=False) if na > 0 else e[:na]
	d_end = min(n, na + nd)
	if d_end > na:
		k = np.arange(d_end - na) / max(1, nd)
		e[na:d_end] = s + (1.0 - s) * np.exp(-5.0 * k)
	rs = n - nr if hold is None else min(n, ns(hold))
	rs = max(rs, 0)
	if rs < n:
		lvl = e[rs]
		k = np.arange(n - rs) / max(1, nr)
		e[rs:] = lvl * np.exp(-6.0 * k) * (1.0 - np.clip(k, 0.0, 1.0)) ** 0.5
	return e


def env_perc(n: int, attack: float, decay: float, curve_pow: float = 1.0) -> np.ndarray:
	"""Fast attack + exponential decay (decay = time constant to -60 dB)."""
	t = taxis(n)
	na = max(1, ns(attack))
	e = np.exp(-6.907 * t / max(decay, 1e-4))
	e[:na] *= np.linspace(0.0, 1.0, na) ** curve_pow
	return e


def env_exp(n: int, tau: float) -> np.ndarray:
	return np.exp(-taxis(n) / max(tau, 1e-5))


def fade(x: np.ndarray, fin: float = 0.002, fout: float = 0.01) -> np.ndarray:
	y = x.copy()
	n = y.shape[-1]
	a = min(ns(fin), n)
	b = min(ns(fout), n)
	if a > 1:
		y[..., :a] *= np.linspace(0.0, 1.0, a) ** 1.5
	if b > 1:
		y[..., n - b:] *= np.linspace(1.0, 0.0, b) ** 1.5
	return y


# ----------------------------------------------------------------------------
#  Nonlinearities / dynamics
# ----------------------------------------------------------------------------
def sat(x: np.ndarray, drive: float = 2.0) -> np.ndarray:
	return np.tanh(x * drive) / np.tanh(drive)


def softclip(x: np.ndarray, thr: float = 0.8) -> np.ndarray:
	y = x.copy()
	m = np.abs(y) > thr
	y[m] = np.sign(y[m]) * (thr + (1 - thr) * np.tanh((np.abs(y[m]) - thr) / (1 - thr)))
	return y


def bitcrush(x: np.ndarray, bits: int = 8, down: int = 2) -> np.ndarray:
	q = 2 ** (bits - 1)
	y = np.round(x * q) / q
	if down > 1:
		y = np.repeat(y[::down], down)[: len(x)]
	return y


def limiter(x: np.ndarray, ceiling_db: float = -1.5, lookahead_ms: float = 4.0, release_ms: float = 80.0) -> np.ndarray:
	"""Look-ahead peak limiter (mono or [ch, n]); output sample peak <= ceiling."""
	ceil = db(ceiling_db)
	mono = x.ndim == 1
	X = x[None, :] if mono else x
	peakv = np.max(np.abs(X), axis=0)
	g = np.minimum(1.0, ceil / np.maximum(peakv, EPS))
	la = max(1, int(lookahead_ms * 1e-3 * SR))
	# min over [n - la, n + la] then smooth with a moving average of la -> never exceeds required gain
	gmin = minimum_filter1d(g, size=2 * la + 1, mode="nearest")
	gs = uniform_filter1d(gmin, size=la, mode="nearest")
	gs = np.minimum(gs, gmin)
	# release smoothing (one-pole on the upward direction only)
	rel = np.exp(-1.0 / (release_ms * 1e-3 * SR))
	gr = _release_smooth(gs, rel)
	Y = X * gr[None, :]
	Y = np.clip(Y, -ceil, ceil)
	return Y[0] if mono else Y


def _release_smooth(g: np.ndarray, rel: float) -> np.ndarray:
	# vectorised approximation: y = min(g, lfilter release of g)
	sm = signal.lfilter([1.0 - rel], [1.0, -rel], g, zi=[g[0] * rel])[0]
	return np.minimum(g, sm)


def compress(x: np.ndarray, thr_db: float = -18.0, ratio: float = 3.0, attack_ms: float = 10.0, release_ms: float = 150.0, makeup_db: float = 0.0) -> np.ndarray:
	mono = x.ndim == 1
	X = x[None, :] if mono else x
	lvl = np.max(np.abs(X), axis=0)
	att = np.exp(-1.0 / (attack_ms * 1e-3 * SR))
	rel = np.exp(-1.0 / (release_ms * 1e-3 * SR))
	# envelope follower: fast attack via max of two one-poles
	env_a = signal.lfilter([1 - att], [1, -att], lvl)
	env_r = signal.lfilter([1 - rel], [1, -rel], lvl)
	env = np.maximum(env_a, env_r)
	env_db = 20 * np.log10(np.maximum(env, EPS))
	over = np.maximum(env_db - thr_db, 0.0)
	gain_db = -over * (1.0 - 1.0 / ratio) + makeup_db
	Y = X * (10 ** (gain_db / 20.0))[None, :]
	return Y[0] if mono else Y


# ----------------------------------------------------------------------------
#  Time-domain effects
# ----------------------------------------------------------------------------
def frac_delay(x: np.ndarray, delay_samples: np.ndarray) -> np.ndarray:
	"""Variable fractional delay via linear interpolation (vibrato/chorus/doppler)."""
	n = len(x)
	idx = np.arange(n) - delay_samples
	return np.interp(idx, np.arange(n), x, left=0.0, right=0.0)


def vibrato(x: np.ndarray, rate: float, depth_ms: float, r: np.random.Generator | None = None, jitter: float = 0.0) -> np.ndarray:
	n = len(x)
	t = taxis(n)
	lfo = np.sin(2 * np.pi * rate * t + (r.random() * 6.28 if r is not None else 0.0))
	if jitter > 0 and r is not None:
		lfo += jitter * lp(r.standard_normal(n), 8.0, 1) * 20
	d = (depth_ms * 1e-3 * SR) * (1.0 + lfo) + 2
	return frac_delay(x, d)


def chorus(x: np.ndarray, r: np.random.Generator, voices: int = 3, depth_ms: float = 6.0, rate: float = 0.35, mix: float = 0.45, stereo_out: bool = True) -> np.ndarray:
	n = len(x)
	t = taxis(n)
	L = np.zeros(n)
	R = np.zeros(n)
	for v in range(voices):
		ph = r.random() * 2 * np.pi
		rt = rate * (0.8 + 0.4 * r.random())
		d = (depth_ms * (0.5 + 0.5 * np.sin(2 * np.pi * rt * t + ph)) + 7.0) * 1e-3 * SR
		y = frac_delay(x, d)
		pan = (v / max(1, voices - 1)) * 2 - 1 if voices > 1 else 0
		L += y * (0.5 - 0.5 * pan)
		R += y * (0.5 + 0.5 * pan)
	L = x * (1 - mix) + L * mix * 2 / voices
	R = x * (1 - mix) + R * mix * 2 / voices
	if stereo_out:
		return np.vstack([L, R])
	return 0.5 * (L + R)


def delay_fx(x: np.ndarray, time_s: float, feedback: float = 0.35, mix: float = 0.3, lp_fc: float = 4500.0, pingpong: bool = True, tail_s: float = 0.0) -> np.ndarray:
	"""Stereo (ping-pong) feedback delay. Returns stereo [2, n + tail]."""
	mono = x if x.ndim == 1 else 0.5 * (x[0] + x[1])
	n = len(mono) + ns(tail_s)
	src = np.zeros(n)
	src[: len(mono)] = mono
	d = max(1, int(time_s * SR))
	L = np.zeros(n)
	R = np.zeros(n)
	tap = src.copy()
	g = 1.0
	k = 1
	while g > 0.01 and k * d < n:
		tap = lp(tap, lp_fc, 1)
		g = feedback ** (k - 1)
		sh = np.zeros(n)
		sh[k * d:] = tap[: n - k * d]
		if pingpong:
			if k % 2 == 1:
				L += sh * g
			else:
				R += sh * g
		else:
			L += sh * g
			R += sh * g
		k += 1
	if x.ndim == 1:
		base = np.vstack([src, src])
	else:
		base = np.zeros((2, n))
		base[:, : x.shape[1]] = x
	return base + mix * np.vstack([L, R])


def make_ir(dur: float, rt60: float, r: np.random.Generator, predelay: float = 0.012, lp_start: float = 9000.0,
		lp_end: float = 2200.0, stereo: bool = True, early: int = 10, early_span: float = 0.05,
		metal_modes: tuple = (), hp_fc: float = 120.0) -> np.ndarray:
	"""Synthetic room impulse response: early reflections + decorrelated exponentially-decaying
	noise tail with frequency-dependent damping (+ optional metallic ringing modes)."""
	n = ns(dur)
	t = taxis(n)
	env = 10.0 ** (-3.0 * t / rt60)
	chans = []
	for c in range(2 if stereo else 1):
		nz = r.standard_normal(n) * env
		nz = tv_filter(nz, np.geomspace(lp_start, lp_end, n), "lp", 0.6, block=256)
		nz = hp(nz, hp_fc, 1)
		# smooth onset of the diffuse tail
		on = np.clip(t / max(early_span, 1e-3), 0, 1) ** 1.5
		nz *= on
		er = np.zeros(n)
		for i in range(early):
			tt = predelay + r.random() * early_span
			k = int(tt * SR)
			if k < n:
				er[k] += (r.random() * 0.8 + 0.2) * (1.0 - tt / (predelay + early_span + 1e-3)) * 0.9 * (1 if r.random() > 0.5 else -1)
		y = er * 0.6 + nz
		for (f0, q, g) in metal_modes:
			y = y + reson(nz, f0 * (1.0 + 0.003 * c), q) * g
		pd = ns(predelay)
		y = np.concatenate([np.zeros(pd), y])[:n]
		chans.append(y)
	ir = np.vstack(chans) if stereo else chans[0]
	ir = ir / (np.sqrt(np.sum(ir ** 2) / (2 if stereo else 1)) + EPS)
	return ir


def convolve(x: np.ndarray, ir: np.ndarray, wet: float = 0.25, dry: float = 1.0, tail: bool = True) -> np.ndarray:
	"""Convolution reverb. x mono or [2, n]; ir mono or [2, m]. Returns stereo [2, n(+m)]."""
	X = np.vstack([x, x]) if x.ndim == 1 else x
	I = np.vstack([ir, ir]) if ir.ndim == 1 else ir
	n = X.shape[1]
	m = I.shape[1]
	out_n = n + m - 1 if tail else n
	out = np.zeros((2, out_n))
	for c in range(2):
		w = signal.fftconvolve(X[c], I[c])[:out_n]
		out[c, :out_n] += w * wet
		out[c, :n] += X[c] * dry
	return out


def convolve_circular(x: np.ndarray, ir: np.ndarray, wet: float, dry: float = 1.0) -> np.ndarray:
	"""Convolution reverb whose tail wraps around (for seamless loops). x [2, n]."""
	X = np.vstack([x, x]) if x.ndim == 1 else x
	I = np.vstack([ir, ir]) if ir.ndim == 1 else ir
	n = X.shape[1]
	out = X * dry
	for c in range(2):
		w = signal.fftconvolve(X[c], I[c])
		acc = np.zeros(n)
		for s in range(0, len(w), n):
			seg = w[s:s + n]
			acc[: len(seg)] += seg
		out[c] += acc * wet
	return out


# ----------------------------------------------------------------------------
#  Synthesis helpers
# ----------------------------------------------------------------------------
def modal(n: int, freqs, decays, amps, excitation: np.ndarray | None = None, r: np.random.Generator | None = None) -> np.ndarray:
	"""Modal synthesis: sum of exponentially damped sinusoids (optionally driven by an excitation)."""
	t = taxis(n)
	out = np.zeros(n)
	for f, d, a in zip(freqs, decays, amps):
		if f >= SR * 0.48:
			continue
		ph = r.random() * 2 * np.pi if r is not None else 0.0
		out += a * np.exp(-6.907 * t / d) * np.sin(2 * np.pi * f * t + ph)
	if excitation is not None:
		out = signal.fftconvolve(excitation, out)[:n]
	return out


def metal_hit(n: int, r: np.random.Generator, base: float = 520.0, n_modes: int = 9, decay: float = 0.6,
		brightness: float = 1.0, inharm: float = 1.0) -> np.ndarray:
	"""Struck metal plate/bar: inharmonic modes with frequency-dependent decay + click."""
	ratios = np.array([1.0, 2.32, 2.76, 3.99, 4.42, 5.41, 6.7, 7.8, 9.3, 10.9, 12.6, 14.1][:n_modes])
	ratios = 1.0 + (ratios - 1.0) * inharm
	ratios = ratios * (1.0 + r.normal(0, 0.012, len(ratios)))
	freqs = base * ratios
	decays = decay / (1.0 + 0.35 * np.arange(len(freqs)) / brightness) * (0.7 + 0.6 * r.random(len(freqs)))
	amps = (1.0 / (1.0 + np.arange(len(freqs)) * 0.45)) * (0.5 + r.random(len(freqs)))
	y = modal(n, freqs, decays, amps, r=r)
	click = white(min(n, ns(0.004)), r) * np.linspace(1, 0, min(n, ns(0.004))) ** 2
	y[: len(click)] += click * 0.6 * brightness
	return y


def kick(n: int, f_start: float = 140.0, f_end: float = 45.0, sweep: float = 0.06, decay: float = 0.45, click: float = 0.3,
		r: np.random.Generator | None = None) -> np.ndarray:
	t = taxis(n)
	f = f_end + (f_start - f_end) * np.exp(-t / sweep)
	y = sine(f, n) * env_perc(n, 0.001, decay)
	if click > 0 and r is not None:
		c = hp(white(n, r), 1500) * env_perc(n, 0.0005, 0.018)
		y += c * click
	return y


def noise_burst(n: int, r: np.random.Generator, lo: float, hi: float, attack: float = 0.002, decay: float = 0.2) -> np.ndarray:
	return bp(white(n, r), lo, hi) * env_perc(n, attack, decay)


def formant_voice(f0, n: int, vowel: str, r: np.random.Generator, breath: float = 0.15) -> np.ndarray:
	"""Glottal-ish pulse train through vowel formant resonators (grunts, choirs)."""
	formants = {
		"a": [(800, 80, 1.0), (1150, 90, 0.5), (2900, 120, 0.25), (3900, 130, 0.1)],
		"o": [(450, 70, 1.0), (800, 80, 0.45), (2830, 100, 0.12), (3800, 120, 0.06)],
		"u": [(325, 50, 1.0), (700, 60, 0.3), (2530, 170, 0.08), (3500, 180, 0.04)],
		"e": [(400, 60, 1.0), (1700, 90, 0.4), (2600, 100, 0.3), (3200, 120, 0.15)],
		"i": [(270, 60, 1.0), (2140, 90, 0.3), (2950, 100, 0.2), (3900, 120, 0.1)],
	}[vowel]
	f = _as_curve(f0, n)
	src = saw(f, n) * 0.6 + square(f, n, 0.3) * 0.2
	src = lp(src, 3800, 1)
	src += white(n, r) * breath
	out = np.zeros(n)
	for (fc, bw, g) in formants:
		out += reson(src, fc, fc / bw) * g
	return out


# ----------------------------------------------------------------------------
#  Mixing utilities
# ----------------------------------------------------------------------------
def place(dst: np.ndarray, src: np.ndarray, at: float, gain: float = 1.0, wrap: bool = False) -> None:
	"""Adds src into dst at time `at` (seconds). Works for mono or [2, n] (src may be mono)."""
	k = int(round(at * SR))
	if dst.ndim == 2 and src.ndim == 1:
		src = np.vstack([src, src])
	m = src.shape[-1]
	n = dst.shape[-1]
	if wrap:
		k %= n
		pos = 0
		while pos < m:
			s = (k + pos) % n
			take = min(m - pos, n - s)
			dst[..., s:s + take] += src[..., pos:pos + take] * gain
			pos += take
		return
	if k >= n or k + m <= 0:
		return
	s0 = max(0, -k)
	e = min(m, n - k)
	dst[..., k + s0:k + e] += src[..., s0:e] * gain


def pan(x: np.ndarray, p: float) -> np.ndarray:
	"""Equal-power pan of a mono signal, p in [-1, 1] -> [2, n]."""
	a = (p + 1.0) * np.pi / 4.0
	return np.vstack([x * np.cos(a), x * np.sin(a)]) * np.sqrt(2.0)


def widen(x2: np.ndarray, width: float = 1.3) -> np.ndarray:
	m = 0.5 * (x2[0] + x2[1])
	s = 0.5 * (x2[0] - x2[1]) * width
	return np.vstack([m + s, m - s])


def stereoize(x: np.ndarray, r: np.random.Generator, amount: float = 0.3, delay_ms: float = 11.0) -> np.ndarray:
	"""Mono -> pseudo-stereo via decorrelating all-pass + Haas-ish micro delay on the side signal."""
	d = ns(delay_ms * 1e-3)
	side = allpass_chain(x, (3.1 + r.random(), 5.3 + r.random(), 8.9 + r.random()), 0.55)
	side = np.concatenate([np.zeros(d), side])[: len(x)]
	return np.vstack([x + side * amount, x - side * amount])


def mono(x: np.ndarray) -> np.ndarray:
	return x if x.ndim == 1 else 0.5 * (x[0] + x[1])


def trim_silence(x: np.ndarray, thr_db: float = -70.0, keep_ms: float = 15.0) -> np.ndarray:
	m = np.abs(mono(x))
	thr = db(thr_db) * max(np.max(m), EPS)
	idx = np.nonzero(m > thr)[0]
	if len(idx) == 0:
		return x
	end = min(x.shape[-1], idx[-1] + ns(keep_ms * 1e-3))
	return x[..., :end]


def loop_crossfade(x: np.ndarray, loop_len: int, xfade: int) -> np.ndarray:
	"""x must have >= loop_len + xfade samples. Blends the overflow into the head (equal power)."""
	y = x[..., :loop_len].copy()
	tail = x[..., loop_len:loop_len + xfade]
	k = np.linspace(0.0, 1.0, xfade)
	fi = np.sin(k * np.pi / 2)
	fo = np.cos(k * np.pi / 2)
	y[..., :xfade] = y[..., :xfade] * fi + tail * fo
	return y


# ----------------------------------------------------------------------------
#  Loudness & export
# ----------------------------------------------------------------------------
_K_SOS = None


def _k_weight(x: np.ndarray) -> np.ndarray:
	global _K_SOS
	if _K_SOS is None:
		# ITU-R BS.1770 K-weighting (pre-filter + RLB) at 44.1 kHz
		b1, a1 = _biquad("highshelf", 1681.97, 0.707, 4.0)
		b2, a2 = _biquad("hp", 38.13, 0.5)
		_K_SOS = (b1, a1, b2, a2)
	b1, a1, b2, a2 = _K_SOS
	return signal.lfilter(b2, a2, signal.lfilter(b1, a1, x, axis=-1), axis=-1)


def integrated_lufs(x: np.ndarray) -> float:
	import pyloudnorm as pyln
	data = x.T if x.ndim == 2 else x
	n = data.shape[0]
	if n < ns(0.45):
		pad = np.zeros((ns(0.45) - n,) + data.shape[1:])
		data = np.concatenate([data, pad])
	meter = pyln.Meter(SR)
	v = meter.integrated_loudness(data)
	return float(v) if np.isfinite(v) else -99.0


def max_momentary(x: np.ndarray, win: float = 0.1) -> float:
	"""Max short-window K-weighted loudness (LUFS-like), robust for very short SFX."""
	X = x[None, :] if x.ndim == 1 else x
	k = _k_weight(X)
	p = np.sum(k ** 2, axis=0)
	w = max(1, ns(win))
	if len(p) < w:
		p = np.concatenate([p, np.zeros(w - len(p))])
	ms = uniform_filter1d(p, size=w, mode="constant")
	return float(-0.691 + 10 * np.log10(np.max(ms) + EPS))


def normalize_momentary(x: np.ndarray, target: float, ceiling_db: float = -1.5) -> np.ndarray:
	g = db(target - max_momentary(x))
	return limiter(x * g, ceiling_db)


def normalize_lufs(x: np.ndarray, target: float, ceiling_db: float = -1.5) -> np.ndarray:
	g = db(target - integrated_lufs(x))
	return limiter(x * g, ceiling_db)


def peak_db(x: np.ndarray) -> float:
	return to_db(float(np.max(np.abs(x))))


def write_ogg(path: str, x: np.ndarray, quality: float | None = None, bitrate_k: int | None = None) -> None:
	"""Encodes float audio (mono or [2, n]) to OGG Vorbis via ffmpeg/libvorbis (deterministic settings)."""
	os.makedirs(os.path.dirname(path), exist_ok=True)
	data = x.T if x.ndim == 2 else x
	data = np.clip(data, -1.0, 1.0).astype(np.float32)
	with tempfile.TemporaryDirectory() as td:
		wav = os.path.join(td, "in.wav")
		sf.write(wav, data, SR, subtype="FLOAT")
		cmd = ["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-map_metadata", "-1", "-fflags", "+bitexact",
			"-flags:a", "+bitexact", "-c:a", "libvorbis"]
		if bitrate_k is not None:
			cmd += ["-b:a", f"{bitrate_k}k"]
		else:
			cmd += ["-q:a", str(quality if quality is not None else 4)]
		cmd += [path]
		subprocess.run(cmd, check=True)


def read_audio(path: str) -> np.ndarray:
	"""Decodes any audio file to float [ch, n] at SR via ffmpeg."""
	out = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-f", "f32le", "-ar", str(SR), "-"],
		check=True, capture_output=True).stdout
	probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=channels",
		"-of", "csv=p=0", path], check=True, capture_output=True, text=True).stdout.strip()
	ch = int(probe.split(",")[0]) if probe else 1
	a = np.frombuffer(out, dtype=np.float32).astype(np.float64)
	return a.reshape(-1, ch).T


def resample_from(x: np.ndarray, sr_in: int) -> np.ndarray:
	if sr_in == SR:
		return x
	from math import gcd
	g = gcd(SR, sr_in)
	return signal.resample_poly(x, SR // g, sr_in // g, axis=-1)
