"""Voice generators: the creepy key chant ("Keys, keys, keys... o algo, o algo") and the
Russian ship-computer announcements. Base speech comes from espeak-ng (deterministic),
then gets heavily processed in numpy/pedalboard.
"""
from __future__ import annotations

import os
import subprocess
import tempfile

import numpy as np
import soundfile as sf
from scipy import signal
from scipy.ndimage import uniform_filter1d

from bank import sound
from dsp import (SR, EPS, ns, taxis, curve, sine, saw, white, lp, hp, bp, peak, shelf, reson, comb, env_perc, fade, sat,
	frac_delay, chorus, make_ir, convolve, metal_hit, place, mono, stereoize, resample_from, fm, env_adsr, trim_silence)
from sfx import ir, jangle


# ============================================================================
#  espeak-ng
# ============================================================================
def espeak(text: str, voice: str, speed: int = 130, pitch: int = 50, amp: int = 150, word_gap: int = 0) -> np.ndarray:
	with tempfile.TemporaryDirectory() as td:
		wav = os.path.join(td, "v.wav")
		cmd = ["espeak-ng", "-v", voice, "-s", str(speed), "-p", str(pitch), "-a", str(amp), "-g", str(word_gap),
			"-w", wav, text]
		subprocess.run(cmd, check=True, capture_output=True)
		x, sr = sf.read(wav, dtype="float64")
	if x.ndim == 2:
		x = x.mean(axis=1)
	x = resample_from(x, sr)
	x = trim_silence(x, -60.0, 20.0)
	# trim leading silence too
	m = np.abs(x)
	idx = np.nonzero(m > 0.003 * m.max())[0]
	if len(idx):
		x = x[max(0, idx[0] - ns(0.01)):]
	return x / (np.max(np.abs(x)) + EPS)


def pitch_shift(x: np.ndarray, semitones: float) -> np.ndarray:
	if abs(semitones) < 1e-3:
		return x.copy()
	from pedalboard import Pedalboard, PitchShift
	board = Pedalboard([PitchShift(semitones=float(semitones))])
	y = board(x.astype(np.float32)[None, :], SR)[0].astype(np.float64)
	return y[: len(x)] if len(y) >= len(x) else np.concatenate([y, np.zeros(len(x) - len(y))])


def noise_vocode(x: np.ndarray, r: np.random.Generator, n_fft: int = 1024, smooth_bins: int = 5) -> np.ndarray:
	"""Whisper: the voice's smoothed spectral envelope imposed on white noise."""
	hop = n_fft // 4
	_, _, Z = signal.stft(x, SR, nperseg=n_fft, noverlap=n_fft - hop)
	env = uniform_filter1d(np.abs(Z), size=smooth_bins, axis=0)
	nz = white(len(x), r)
	_, _, N = signal.stft(nz, SR, nperseg=n_fft, noverlap=n_fft - hop)
	Y = N / (np.abs(N) + EPS) * env
	_, y = signal.istft(Y, SR, nperseg=n_fft, noverlap=n_fft - hop)
	y = y[: len(x)]
	if len(y) < len(x):
		y = np.concatenate([y, np.zeros(len(x) - len(y))])
	y = hp(y, 1200)
	return y / (np.max(np.abs(y)) + EPS)


def delayed(x: np.ndarray, sec: float, total: int) -> np.ndarray:
	out = np.zeros(total)
	place(out, x, sec)
	return out


def reverse_swell(x: np.ndarray, r: np.random.Generator, length: float = 1.4) -> np.ndarray:
	"""Reverse-reverb swell that rises INTO the voice onset (sample ns(length) = voice onset)."""
	rv = x[::-1]
	irr = make_ir(length + 0.3, length, r, predelay=0.0, lp_start=7000, lp_end=1500, stereo=False, early=4)
	wet = signal.fftconvolve(rv, irr)[: len(rv) + ns(length)]
	sw = wet[::-1]
	return sw / (np.max(np.abs(sw)) + EPS)


# ============================================================================
#  Key chant
# ============================================================================
KEY_TEXTS = {
	"keys1": ("en-us", "Keys.", 95),
	"keys3": ("en-us", "Keys, keys, keys.", 115),
	"keys3f": ("en-us", "Keys keys keys", 150),
	"oalgo": ("es", "o algo, o algo.", 105),
	"oalgo1": ("es", "o algo.", 100),
	"phrase": (None, None, None),  # composed from keys3 + oalgo
}

# variant -> (text key, espeak pitch, [layers semitone/gain/delay], whisper gain, ring Hz, jangle, swell)
KEY_VARIANTS = [
	("keys1", 22, [(-12, 0.8, 0.0), (-7, 0.45, 0.021), (5, 0.25, 0.037), (0, 0.35, 0.0)], 0.35, 110.0, True, True),
	("keys1", 60, [(-5, 0.6, 0.0), (7, 0.35, 0.017), (12, 0.2, 0.031), (0, 0.5, 0.0)], 0.55, 145.0, True, False),
	("keys3", 30, [(-12, 0.75, 0.0), (-7, 0.5, 0.023), (5, 0.28, 0.041), (0, 0.4, 0.0)], 0.4, 118.0, True, True),
	("keys3f", 45, [(-10, 0.7, 0.0), (-3, 0.45, 0.015), (9, 0.22, 0.029), (0, 0.35, 0.0)], 0.45, 131.0, True, False),
	("oalgo", 28, [(-12, 0.8, 0.0), (-7, 0.45, 0.025), (5, 0.25, 0.043), (0, 0.4, 0.0)], 0.4, 104.0, False, True),
	("oalgo1", 52, [(-8, 0.65, 0.0), (4, 0.35, 0.02), (11, 0.2, 0.035), (0, 0.45, 0.0)], 0.6, 150.0, True, False),
	("phrase", 30, [(-12, 0.8, 0.0), (-7, 0.5, 0.022), (5, 0.25, 0.04), (0, 0.4, 0.0)], 0.4, 112.0, True, True),
	("phrase", 40, [(-14, 0.7, 0.0), (-5, 0.45, 0.019), (7, 0.3, 0.033), (0, 0.35, 0.0)], 0.5, 127.0, True, True),
	("keys3", 70, [(0, 0.1, 0.0)], 1.0, 0.0, True, False),   # whisper-only "keys keys keys"
	("oalgo", 60, [(0, 0.1, 0.0)], 1.0, 0.0, False, True),   # whisper-only "o algo o algo"
]


def _key_base(text_key: str, epitch: int) -> np.ndarray:
	if text_key == "phrase":
		a = _key_base("keys3", epitch)
		b = _key_base("oalgo", epitch - 4)
		gap = np.zeros(ns(0.32))
		return np.concatenate([a, gap, b])
	voice, text, speed = KEY_TEXTS[text_key]
	return espeak(text, voice, speed=speed, pitch=epitch, amp=160)


@sound("key_voice", variants=len(KEY_VARIANTS), folder="voice", bus="SFX", kind="sfx", target=-15, pitch_var=0.06,
	max_dist=26, unit=4.5, prio=6, poly=3)
def key_voice(r, v):
	text_key, epitch, layers, wgain, ring_hz, jang, swell = KEY_VARIANTS[v]
	base = _key_base(text_key, epitch)
	base = hp(base, 90)
	lead = 0.9 if swell else 0.08
	total = len(base) + ns(lead + 1.6)
	mix = np.zeros(total)
	whisper_only = len(layers) == 1 and layers[0][1] < 0.2
	for semi, g, dly in layers:
		lay = pitch_shift(base, semi + r.uniform(-0.12, 0.12))
		if semi == 0 and ring_hz > 0:
			car = np.sin(2 * np.pi * ring_hz * taxis(len(lay)))
			lay = lay * (0.35 + 0.65 * car)  # ring-mod metallic robot layer
		place(mix, lay * g, lead + dly)
	# whisper layer (noise vocoded), slightly AHEAD of the voice -> creepy pre-echo
	wh = noise_vocode(base, r)
	place(mix, wh * wgain * (1.0 if whisper_only else 0.8), lead - (0.0 if whisper_only else 0.045))
	if whisper_only:
		wh2 = noise_vocode(pitch_shift(base, -5), r)
		place(mix, wh2 * 0.5, lead + 0.03)
	# robotic wobble + metal tube resonance
	mix = frac_delay(mix, (0.6e-3 * SR) * (1.0 + np.sin(2 * np.pi * (6.5 + r.random()) * taxis(total))) + 2)
	mix = mix * (0.85 + 0.15 * np.sin(2 * np.pi * (7.0 + 2 * r.random()) * taxis(total)))
	tube = comb(mix, 1.0 / (310.0 + 40 * r.random()), 0.5, 0.25)
	mix = mix * 0.7 + tube * 0.3
	# reverse-reverb swell rising into the phrase
	if swell:
		# sw[ns(1.3)] lines up with the voice onset -> place it 1.3 s before `lead`
		sw = reverse_swell(base, r, 1.3)
		place(mix, pitch_shift(sw, -7) * 0.35, lead - 1.3)
	# jangling key ring under "keys"
	if jang:
		mix += jangle(total, r, count=22, span=max(0.4, len(base) / SR * 0.8), start=lead, gain=0.18)
	mix = shelf(mix, 3000, 3.0, True)
	mix = sat(mix * 1.6, 1.5)
	out = convolve(mix, ir("metal_room"), wet=0.22, dry=1.0, tail=False)
	out = mono(out)
	out = trim_silence(out, -55.0, 60.0)
	return fade(out, 0.01, 0.15)


# ============================================================================
#  Ship computer (Russian PA voice)
# ============================================================================
VO_LINES = {
	"vo_autopilot": ("Автопилот активирован. Курс — Юпитер.", "calm"),
	"vo_orbit": ("Выход на орбиту Юпитера завершён.", "calm"),
	"vo_power_failure": ("Внимание! Критический сбой энергосистемы!", "alert"),
	"vo_oxygen_low": ("Уровень кислорода критический.", "alert"),
	"vo_power_restored": ("Питание восстановлено.", "calm"),
	"vo_intruders": ("Внимание! Обнаружено вторжение!", "alert"),
	"vo_weapon": ("Оружие получено.", "calm"),
	"vo_all_clear": ("Угроза устранена. Курс — Земля.", "calm"),
}


def _chime(kind: str, r: np.random.Generator) -> np.ndarray:
	if kind == "calm":
		n = ns(0.75)
		out = np.zeros(n)
		for i, f in enumerate((1046.5, 784.0)):
			m = ns(0.6)
			b = fm(f, 2.0, curve([(0, 1.0), (0.4, 0.1)], m), m) * env_perc(m, 0.003, 0.55)
			b += np.sin(2 * np.pi * f * 2 * taxis(m)) * env_perc(m, 0.003, 0.2) * 0.1
			place(out, b * 0.4, i * 0.2)
		return out
	n = ns(0.6)
	out = np.zeros(n)
	for i in range(3):
		m = ns(0.12)
		f = 1318.5
		b = (np.sin(2 * np.pi * f * taxis(m)) + 0.3 * np.sign(np.sin(2 * np.pi * f * taxis(m))) * 0.3) * env_adsr(m, 0.004, 0.02, 0.8, 0.03)
		place(out, b * 0.35, i * 0.15)
	return out


def _pa_voice(text: str, r: np.random.Generator) -> np.ndarray:
	x = espeak(text, "ru", speed=128, pitch=42, amp=170, word_gap=2)
	x = hp(x, 160, 2)
	x = lp(x, 6500, 2)
	x = peak(x, 2600, 3.0, 0.9)
	x = peak(x, 350, -2.0, 1.0)
	x = sat(x * 1.2, 1.2)
	st = chorus(x, r, voices=2, depth_ms=2.0, rate=0.25, mix=0.2, stereo_out=True)
	return st


def _make_vo(sid: str):
	text, kind = VO_LINES[sid]

	@sound(sid, folder="voice", bus="Voice", kind="voice", target=-16, mode="lufs", stereo=True, pitch_var=0.0, prio=10, poly=1)
	def gen(r, v):
		chime = _chime(kind, r)
		voice = _pa_voice(text, r)
		lead = len(chime) / SR - (0.12 if kind == "calm" else 0.05)
		total = ns(lead) + voice.shape[1] + ns(1.0)
		out = np.zeros((2, total))
		place(out, chime, 0.0)
		place(out, voice, lead)
		out = convolve(out, ir("pa"), wet=0.16, dry=1.0, tail=False)
		return fade(trim_silence(out, -60.0, 80.0), 0.002, 0.2)
	return gen


for _sid in VO_LINES:
	_make_vo(_sid)
