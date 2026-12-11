"""Tiling PBR surface sets for the ship interior (albedo RGBA + normal + ORM).

Albedo alpha holds a "chip/wear" noise mask used by ship_surface.gdshader for
edge wear (vertex alpha = edge potential). ORM = (cavity AO, roughness, metallic).
Most albedos are neutral/light so vertex colours can tint them (one material
for many paint colours = fewer draw calls).
"""
from __future__ import annotations

import os

import numpy as np

import texlib as T

OUT = os.path.join(T.ROOT, "assets", "textures", "ship")


def _scratches(size: int, seed: int, count: int, max_len: float, width: tuple[float, float],
		angle_bias: float | None = None) -> np.ndarray:
	r = T.rng(seed)
	lines = []
	for _ in range(count):
		x = r.random() * size
		y = r.random() * size
		if angle_bias is None:
			a = r.random() * np.pi
		else:
			a = angle_bias + r.normal(0, 0.25)
		ln = (0.15 + 0.85 * r.random() ** 2) * max_len
		# slightly bent scratch: 3 segments
		pts = [(x, y)]
		for k in range(3):
			a += r.normal(0, 0.08)
			x += np.cos(a) * ln / 3
			y += np.sin(a) * ln / 3
			pts.append((x, y))
		w = width[0] + (width[1] - width[0]) * r.random()
		v = 0.35 + 0.65 * r.random()
		for i in range(3):
			lines.append((pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], w, v))
	return T.draw_lines_wrap(size, lines)


def painted_metal(size: int = 1024) -> None:
	s = size
	peel = T.fbm(s, 11, beta=1.0, low_cut=40)          # orange peel (fine)
	dents = T.fbm(s, 12, beta=3.2)                       # big soft dents
	mott = T.fbm(s, 13, beta=2.4)                        # paint mottling
	grime = T.fbm(s, 14, beta=1.9)
	chips = T.fbm(s, 15, beta=1.5, low_cut=6)
	streak = T.fbm(s, 16, beta=2.0, aniso=(6.0, 1.0))    # vertical run streaks
	scr = _scratches(s, 17, 260, s * 0.10, (0.8, 2.0))
	scr_fine = _scratches(s, 18, 500, s * 0.04, (0.6, 1.0))

	height = 0.5 + 0.012 * (peel - 0.5) + 0.06 * (dents - 0.5) - 0.10 * scr - 0.04 * scr_fine
	base = 0.86 + 0.05 * (mott - 0.5)
	g = T.smoothstep(0.55, 0.85, grime) * 0.10 + T.smoothstep(0.5, 0.9, streak) * 0.06
	alb = np.full((s, s, 3), base[..., None], np.float32)
	alb *= (1.0 - g)[..., None]
	stain_col = T.srgb((0.80, 0.70, 0.58))
	stain = T.smoothstep(0.72, 0.92, T.fbm(s, 19, beta=2.6)) * 0.35
	alb = T.lerp(alb, alb * stain_col, stain[..., None])
	primer = T.srgb((0.62, 0.63, 0.62))
	alb = T.lerp(alb, primer[None, None, :] * np.ones_like(alb), (scr * 0.55 + scr_fine * 0.3)[..., None])
	chip_mask = T.normalize(chips * 0.7 + T.fbm(s, 20, beta=0.8, low_cut=30) * 0.3)

	rough = 0.52 + 0.08 * (mott - 0.5) + 0.18 * g + 0.1 * stain - 0.12 * scr
	cav = T.cavity_from_height(height, 2.0, 30.0)
	normal = T.height_to_normal(height, 9.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1.0), np.zeros_like(cav)], -1)
	albedo = np.concatenate([np.clip(alb, 0, 1), chip_mask[..., None]], -1)
	T.save_set(OUT, "painted_metal", albedo, normal, orm)


def bare_metal(size: int = 1024) -> None:
	s = size
	brush = T.fbm(s, 31, beta=1.2, low_cut=2, aniso=(1.0, 14.0))
	brush2 = T.fbm(s, 32, beta=2.0, aniso=(1.0, 6.0))
	smudge = T.fbm(s, 33, beta=2.6)
	spots = T.fbm(s, 34, beta=1.4, low_cut=12)
	scr = _scratches(s, 35, 320, s * 0.08, (0.6, 1.6))
	alb_v = 0.60 + 0.07 * (brush - 0.5) + 0.05 * (brush2 - 0.5)
	sm = T.smoothstep(0.55, 0.85, smudge)
	alb_v = alb_v * (1.0 - 0.18 * sm) + 0.12 * scr
	alb = np.repeat(alb_v[..., None], 3, -1)
	tintwarm = T.srgb((0.97, 0.96, 0.94))
	alb *= tintwarm
	rough = 0.30 + 0.12 * (brush - 0.5) + 0.25 * sm + 0.12 * T.smoothstep(0.7, 0.95, spots) - 0.1 * scr
	metal = 1.0 - 0.35 * T.smoothstep(0.75, 0.95, spots)
	height = 0.5 + 0.02 * (brush - 0.5) - 0.08 * scr
	normal = T.height_to_normal(height, 6.0)
	cav = T.cavity_from_height(height, 2.0, 20.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1.0), metal], -1)
	chip = T.fbm(s, 36, beta=1.5, low_cut=6)
	albedo = np.concatenate([np.clip(alb, 0, 1), chip[..., None]], -1)
	T.save_set(OUT, "bare_metal", albedo, normal, orm)


def floor_plate(size: int = 1024) -> None:
	"""Diamond tread plate (1 m tile)."""
	s = size
	pitch = s / 24.0
	height = np.zeros((s, s), np.float32)
	# elongated lozenges, alternating orientation
	L = pitch * 0.42
	W = pitch * 0.11
	r = int(L) + 3
	yy, xx = np.mgrid[-r:r + 1, -r:r + 1].astype(np.float32)
	lozenges = []
	for ang in (np.pi / 4, -np.pi / 4):
		c, sn = np.cos(ang), np.sin(ang)
		u = xx * c + yy * sn
		v = -xx * sn + yy * c
		d = np.sqrt((u / L) ** 2 + (v / W) ** 2)
		lozenges.append(np.sqrt(np.clip(1.0 - d * d, 0, 1)) ** 0.6)
	for j in range(24):
		for i in range(24):
			cx = (i + 0.5) * pitch
			cy = (j + 0.5) * pitch
			lz = lozenges[(i + j) % 2]
			T.stamp_wrap(height, lz, cx, cy, "max")
	wear = T.fbm(s, 41, beta=2.2)
	dirt = T.fbm(s, 42, beta=1.8)
	scr = _scratches(s, 43, 380, s * 0.12, (0.7, 1.8))
	h = height * 0.85 + 0.03 * (T.fbm(s, 44, beta=1.0, low_cut=30) - 0.5) - 0.05 * scr
	top = T.smoothstep(0.55, 0.95, height)
	low = 1.0 - T.smoothstep(0.02, 0.25, height)
	dmask = np.clip(low * (0.45 + 0.8 * dirt) * 0.85 + T.smoothstep(0.6, 0.9, dirt) * 0.3, 0, 1)
	alb_v = 0.50 + 0.10 * (wear - 0.5) + 0.20 * top * T.smoothstep(0.3, 0.8, wear) + 0.10 * scr
	alb = np.repeat(alb_v[..., None], 3, -1) * T.srgb((0.95, 0.96, 0.98))
	dirt_col = T.srgb((0.20, 0.18, 0.15))
	alb = T.lerp(alb, dirt_col[None, None, :] * np.ones_like(alb), (dmask * 0.75)[..., None])
	rough = 0.55 - 0.25 * top * T.smoothstep(0.3, 0.8, wear) + 0.35 * dmask - 0.1 * scr
	metal = 0.95 - 0.55 * dmask
	normal = T.height_to_normal(h, 7.0)
	cav = T.cavity_from_height(h, 4.0, 3.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1), np.clip(metal, 0, 1)], -1)
	chip = T.fbm(s, 45, beta=1.5, low_cut=6)
	albedo = np.concatenate([np.clip(alb, 0, 1), chip[..., None]], -1)
	T.save_set(OUT, "floor_plate", albedo, normal, orm)


def floor_rubber(size: int = 1024) -> None:
	"""Studded rubber flooring (1 m tile), tintable."""
	s = size
	n = 20
	pitch = s / n
	height = np.zeros((s, s), np.float32)
	stud = T.dome(pitch * 0.30, 0.35)
	for j in range(n):
		for i in range(n):
			ox = pitch * 0.5 if j % 2 else 0.0
			T.stamp_wrap(height, stud, (i + 0.5) * pitch + ox, (j + 0.5) * pitch, "max")
	grain = T.fbm(s, 51, beta=0.8, low_cut=60)
	mott = T.fbm(s, 52, beta=2.4)
	scuff = _scratches(s, 53, 160, s * 0.15, (2.0, 5.0))
	dirt = T.fbm(s, 54, beta=2.0)
	h = height * 0.6 + 0.03 * (grain - 0.5)
	alb_v = 0.72 + 0.06 * (mott - 0.5) + 0.04 * (grain - 0.5) - 0.12 * (1 - T.smoothstep(0.0, 0.15, height)) * dirt
	alb_v = alb_v - 0.1 * T.smoothstep(0.6, 0.9, dirt)
	alb = np.repeat(alb_v[..., None], 3, -1)
	rough = 0.78 + 0.06 * (grain - 0.5) - 0.22 * scuff * 0.6 - 0.08 * T.smoothstep(0.4, 1.0, height)
	normal = T.height_to_normal(h, 5.0)
	cav = T.cavity_from_height(h, 3.0, 4.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1), np.zeros_like(cav)], -1)
	chip = T.fbm(s, 55, beta=1.5, low_cut=6)
	albedo = np.concatenate([np.clip(alb, 0, 1), chip[..., None]], -1)
	T.save_set(OUT, "floor_rubber", albedo, normal, orm)


def rubber(size: int = 512) -> None:
	"""Generic rubber / plastic / cable insulation (1 m tile), tintable."""
	s = size
	grain = T.fbm(s, 61, beta=0.9, low_cut=40)
	mott = T.fbm(s, 62, beta=2.3)
	scuff = _scratches(s, 63, 120, s * 0.1, (1.0, 3.0))
	alb_v = 0.78 + 0.05 * (mott - 0.5) + 0.03 * (grain - 0.5) - 0.06 * T.smoothstep(0.6, 0.9, mott)
	alb = np.repeat(alb_v[..., None], 3, -1)
	rough = 0.72 + 0.08 * (grain - 0.5) - 0.18 * scuff + 0.06 * (mott - 0.5)
	h = 0.5 + 0.02 * (grain - 0.5) - 0.03 * scuff
	normal = T.height_to_normal(h, 4.0)
	cav = T.cavity_from_height(h, 2.0, 10.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1), np.zeros_like(cav)], -1)
	chip = T.fbm(s, 64, beta=1.5, low_cut=6)
	albedo = np.concatenate([np.clip(alb, 0, 1), chip[..., None]], -1)
	T.save_set(OUT, "rubber", albedo, normal, orm)


def fabric(size: int = 512) -> None:
	"""Woven fabric (0.25 m tile), tintable."""
	s = size
	threads = 64
	yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
	u = xx / s * threads * 2 * np.pi
	v = yy / s * threads * 2 * np.pi
	warp = 0.5 + 0.5 * np.sin(u)  # vertical threads
	weft = 0.5 + 0.5 * np.sin(v)
	over = (np.sin(u * 0.5) * np.sin(v * 0.5)) > 0
	h = np.where(over, warp * 0.7 + 0.3 * weft, weft * 0.7 + 0.3 * warp).astype(np.float32)
	fuzz = T.fbm(s, 71, beta=0.7, low_cut=50)
	mott = T.fbm(s, 72, beta=2.2)
	stain = T.smoothstep(0.7, 0.95, T.fbm(s, 73, beta=2.6))
	h = h * 0.8 + 0.2 * fuzz
	alb_v = 0.80 + 0.06 * (h - 0.5) + 0.05 * (mott - 0.5) - 0.08 * stain
	alb = np.repeat(alb_v[..., None], 3, -1)
	rough = 0.9 + 0.05 * (fuzz - 0.5)
	normal = T.height_to_normal(h, 3.0)
	cav = T.cavity_from_height(h, 1.5, 3.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1), np.zeros_like(cav)], -1)
	albedo = np.concatenate([np.clip(alb, 0, 1), np.ones_like(cav)[..., None]], -1)
	T.save_set(OUT, "fabric", albedo, normal, orm)


def grate(size: int = 1024) -> None:
	"""Welded bar grating (0.5 m tile) with alpha cut-out (alpha scissor)."""
	s = size
	pitch_x = s / 12.0   # bearing bars
	pitch_y = s / 4.0    # cross rods
	bar_w = pitch_x * 0.16
	rod_w = pitch_y * 0.05
	yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
	fx = np.abs(((xx + pitch_x / 2) % pitch_x) - pitch_x / 2)
	fy = np.abs(((yy + pitch_y / 2) % pitch_y) - pitch_y / 2)
	bars = np.clip(1.0 - (fx - bar_w / 2) / 1.2, 0, 1)
	rods = np.clip(1.0 - (fy - rod_w / 2) / 1.2, 0, 1)
	mask = np.maximum(bars, rods)
	hb = np.sqrt(np.clip(1 - (fx / (bar_w / 2 + 1)) ** 2, 0, 1)) * bars
	hr = (np.sqrt(np.clip(1 - (fy / (rod_w / 2 + 1)) ** 2, 0, 1)) * 1.15) * rods
	h = np.maximum(hb * 0.8, hr)
	wear = T.fbm(s, 81, beta=2.0)
	dirt = T.fbm(s, 82, beta=1.7)
	alb_v = 0.38 + 0.12 * (wear - 0.5) + 0.12 * T.smoothstep(0.7, 1.0, h) * wear
	alb_v -= 0.1 * T.smoothstep(0.55, 0.9, dirt)
	alb = np.repeat(alb_v[..., None], 3, -1)
	rough = 0.5 + 0.2 * (dirt - 0.5) - 0.15 * T.smoothstep(0.7, 1.0, h)
	normal = T.height_to_normal(h * 0.5, 12.0)
	cav = 0.6 + 0.4 * h
	orm = np.stack([cav, np.clip(rough, 0.05, 1), np.full_like(cav, 0.9)], -1)
	alpha = T.smoothstep(0.35, 0.6, mask)
	albedo = np.concatenate([np.clip(alb, 0, 1), alpha[..., None]], -1)
	T.save_set(OUT, "grate", albedo, normal, orm)


def padded(size: int = 512) -> None:
	"""Quilted padded wall cloth (0.5 m tile) like Mir/Soyuz habitation modules."""
	s = size
	cells = 4
	p = s / cells
	yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
	# diamond quilting: rotate coordinates 45 deg
	u = (xx + yy) / p
	v = (xx - yy) / p
	fu = np.abs((u % 1.0) - 0.5) * 2
	fv = np.abs((v % 1.0) - 0.5) * 2
	cushion = (1 - fu ** 2) * (1 - fv ** 2)
	seam = 1 - np.clip(np.minimum(1 - fu, 1 - fv) * p * 0.5, 0, 1)
	weave = T.fbm(s, 91, beta=0.6, low_cut=80)
	h = cushion ** 0.6 * 0.8 + 0.04 * weave - 0.25 * seam
	h = T.normalize(h)
	alb_v = 0.84 + 0.04 * (weave - 0.5) - 0.12 * seam + 0.03 * (T.fbm(s, 92, beta=2.4) - 0.5)
	alb = np.repeat(alb_v[..., None], 3, -1)
	rough = 0.88 + 0.04 * (weave - 0.5)
	normal = T.height_to_normal(h, 10.0)
	cav = T.cavity_from_height(h, 6.0, 2.0)
	orm = np.stack([cav, np.clip(rough, 0.05, 1), np.zeros_like(cav)], -1)
	albedo = np.concatenate([np.clip(alb, 0, 1), np.ones_like(cav)[..., None]], -1)
	T.save_set(OUT, "padded", albedo, normal, orm)


def run() -> None:
	painted_metal()
	bare_metal()
	floor_plate()
	floor_rubber()
	rubber()
	fabric()
	grate()
	padded()


if __name__ == "__main__":
	run()
