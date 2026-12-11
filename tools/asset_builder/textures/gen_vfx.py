"""Particle / effect textures (assets/textures/vfx/).

spark.png      64x256  velocity-aligned spark streak (white, alpha = intensity)
glow.png       128     soft radial glow dot
flare.png      256     muzzle-flash star (spikes + core + halo)
smoke.png      512     4x4 flipbook of soft lit smoke puffs (RGB shading, A density)
scorch.png     256     burn mark decal (RGBA, normal-free)
scorch_n.png   256     decal normal map
ring.png       256     shockwave ring
bolt.png       128x32  electric arc cross-section (soft core line)
"""
from __future__ import annotations

import os

import numpy as np

import texlib as T

OUT = os.path.join(T.ROOT, "assets", "textures", "vfx")


def _grid(h: int, w: int):
	yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
	return (xx + 0.5) / w * 2 - 1, (yy + 0.5) / h * 2 - 1


def spark() -> None:
	h, w = 256, 64
	x, y = _grid(h, w)
	# head near top (y=-1 .. tail at +1), streak fades towards tail
	core = np.exp(-(x * 4.5) ** 2) * T.smoothstep(1.0, 0.2, y) * T.smoothstep(-1.0, -0.82, y)
	head = np.exp(-((x * 3.0) ** 2 + ((y + 0.72) * 5.0) ** 2))
	a = np.clip(core * 0.85 + head, 0, 1)
	rgb = np.ones((h, w, 3), np.float32)
	img = np.concatenate([rgb, a[..., None]], -1)
	p = os.path.join(OUT, "spark.png")
	T.save_png(p, img)
	T.write_import(p, vram=False)


def glow() -> None:
	s = 128
	x, y = _grid(s, s)
	r = np.sqrt(x * x + y * y)
	a = np.exp(-(r * 3.2) ** 2) * 0.75 + np.exp(-(r * 9.0) ** 2) * 0.5 + np.clip(1 - r, 0, 1) ** 4 * 0.15
	a = np.clip(a, 0, 1)
	img = np.concatenate([np.ones((s, s, 3), np.float32), a[..., None]], -1)
	p = os.path.join(OUT, "glow.png")
	T.save_png(p, img)
	T.write_import(p, vram=False)


def flare() -> None:
	s = 256
	x, y = _grid(s, s)
	r = np.sqrt(x * x + y * y) + 1e-6
	ang = np.arctan2(y, x)
	spikes = np.zeros_like(r)
	rr = T.rng(77)
	for k in range(6):
		a0 = k * np.pi / 3 + rr.normal(0, 0.08)
		da = np.angle(np.exp(1j * (ang - a0)))
		ln = 0.75 + 0.25 * rr.random()
		spikes += np.exp(-(da * r * 26) ** 2) * np.clip(1 - r / ln, 0, 1) ** 1.5
	core = np.exp(-(r * 6.0) ** 2)
	halo = np.exp(-(r * 2.4) ** 2) * 0.35
	n = T.fbm(s, 78, beta=1.6)
	a = np.clip(core + spikes * 0.9 + halo * (0.7 + 0.6 * n), 0, 1)
	img = np.concatenate([np.ones((s, s, 3), np.float32), a[..., None]], -1)
	p = os.path.join(OUT, "flare.png")
	T.save_png(p, img)
	T.write_import(p, vram=False)


def smoke() -> None:
	fs = 128
	n = 4
	out = np.zeros((fs * n, fs * n, 4), np.float32)
	x, y = _grid(fs, fs)
	for i in range(n * n):
		t = i / (n * n - 1)
		r = np.sqrt(x * x + y * y)
		base = T.fbm(fs, 900 + i // 3, beta=2.4)
		det = T.fbm(fs, 950 + i, beta=1.6)
		radius = 0.55 + 0.35 * t
		blob = T.smoothstep(radius, radius * 0.12, r + (base - 0.5) * 0.55 + (det - 0.5) * 0.25)
		dens = blob ** 0.7 * (1.0 - 0.42 * t)
		# fake lighting from the top-left using density gradient
		gy = np.gradient(blob, axis=0)
		gx = np.gradient(blob, axis=1)
		light = np.clip(0.72 + (-gy * 4.0 - gx * 2.0) * 3.0 + (det - 0.5) * 0.3, 0.25, 1.15)
		rgb = np.repeat(np.clip(light, 0, 1)[..., None], 3, -1)
		fx, fy = (i % n) * fs, (i // n) * fs
		out[fy:fy + fs, fx:fx + fs, :3] = rgb
		out[fy:fy + fs, fx:fx + fs, 3] = np.clip(dens, 0, 1)
	p = os.path.join(OUT, "smoke.png")
	T.save_png(p, out)
	T.write_import(p, vram=False)


def scorch() -> None:
	s = 256
	x, y = _grid(s, s)
	r = np.sqrt(x * x + y * y)
	n = T.fbm(s, 1200, beta=2.0)
	n2 = T.fbm(s, 1201, beta=1.2, low_cut=10)
	edge = r + (n - 0.5) * 0.45
	a = T.smoothstep(0.95, 0.35, edge) * (0.75 + 0.25 * n2)
	burnt = T.smoothstep(0.7, 0.05, edge)
	col = np.stack([0.05 + 0.10 * (1 - burnt), 0.045 + 0.08 * (1 - burnt), 0.04 + 0.06 * (1 - burnt)], -1)
	col *= (0.7 + 0.5 * n2)[..., None]
	img = np.concatenate([np.clip(col, 0, 1), np.clip(a, 0, 1)[..., None]], -1)
	p = os.path.join(OUT, "scorch.png")
	T.save_png(p, img)
	T.write_import(p, vram=True)
	hgt = (1 - burnt) * 0.3 + n2 * 0.2 - T.smoothstep(0.4, 0.0, r) * 0.2
	nm = T.height_to_normal(hgt, 4.0, wrap=False)
	p = os.path.join(OUT, "scorch_n.png")
	T.save_png(p, nm)
	T.write_import(p, vram=True, normal=True)


def ring() -> None:
	s = 256
	x, y = _grid(s, s)
	r = np.sqrt(x * x + y * y)
	n = T.fbm(s, 1300, beta=1.8)
	a = np.exp(-((r - 0.78) * 14) ** 2) * (0.6 + 0.4 * n) + np.exp(-((r - 0.74) * 40) ** 2) * 0.5
	img = np.concatenate([np.ones((s, s, 3), np.float32), np.clip(a, 0, 1)[..., None]], -1)
	p = os.path.join(OUT, "ring.png")
	T.save_png(p, img)
	T.write_import(p, vram=False)


def bolt() -> None:
	h, w = 32, 128
	x, y = _grid(h, w)
	a = np.exp(-(y * 7.0) ** 2) * 0.9 + np.exp(-(y * 2.2) ** 2) * 0.35
	img = np.concatenate([np.ones((h, w, 3), np.float32), np.clip(a, 0, 1)[..., None]], -1)
	p = os.path.join(OUT, "bolt.png")
	T.save_png(p, img)
	T.write_import(p, vram=False)


def run() -> None:
	spark()
	glow()
	flare()
	smoke()
	scorch()
	ring()
	bolt()


if __name__ == "__main__":
	run()
