"""Shared helpers for the procedural texture generators (Jupiter Incident 2011).

Everything here is deterministic (seeded numpy RNG) so re-running the
generators reproduces byte-identical PNGs.

Conventions
-----------
* Arrays are float32 in [0, 1], shape (H, W) or (H, W, C).
* All "tileable" helpers produce periodic results (FFT based noise, np.roll
  based derivatives, wrap-around stamping) so textures repeat seamlessly.
* Normal maps follow Godot's OpenGL convention (green = +Y up).
"""
from __future__ import annotations

import os
import re
from typing import Iterable

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
FONT_DIR = os.path.join(ROOT, "tools", "asset_builder", "fonts")
FONT_SIGN = os.path.join(FONT_DIR, "RussoOne-Regular.ttf")
FONT_NARROW = os.path.join(FONT_DIR, "PT_Sans-Narrow-Web-Bold.ttf")
FONT_MONO = os.path.join(FONT_DIR, "PTM55FT.ttf")


# --------------------------------------------------------------------------- noise
def rng(seed: int) -> np.random.Generator:
	return np.random.default_rng(seed)


def fbm(size: int | tuple[int, int], seed: int, beta: float = 2.0, low_cut: float = 1.0,
		high_cut: float | None = None, aniso: tuple[float, float] = (1.0, 1.0)) -> np.ndarray:
	"""Periodic fractal noise via spectral synthesis (power ~ 1/f^beta).

	aniso stretches the spectrum: (1, 8) gives streaks along X (brushed metal).
	Result normalised to [0, 1].
	"""
	if isinstance(size, int):
		h, w = size, size
	else:
		h, w = size
	r = rng(seed)
	white = r.standard_normal((h, w)).astype(np.float32)
	fy = np.fft.fftfreq(h)[:, None] * h * aniso[1]
	fx = np.fft.fftfreq(w)[None, :] * w * aniso[0]
	f = np.sqrt(fx * fx + fy * fy)
	f[0, 0] = 1.0
	amp = 1.0 / np.power(np.maximum(f, low_cut), beta * 0.5)
	if high_cut is not None:
		amp *= np.exp(-np.square(f / high_cut))
	amp[0, 0] = 0.0
	spec = np.fft.fft2(white) * amp
	n = np.real(np.fft.ifft2(spec)).astype(np.float32)
	return normalize(n)


def normalize(a: np.ndarray) -> np.ndarray:
	lo = float(a.min())
	hi = float(a.max())
	if hi - lo < 1e-9:
		return np.zeros_like(a, dtype=np.float32)
	return ((a - lo) / (hi - lo)).astype(np.float32)


def blur_wrap(a: np.ndarray, sigma: float) -> np.ndarray:
	"""Periodic gaussian blur via FFT."""
	if sigma <= 0:
		return a
	h, w = a.shape[:2]
	fy = np.fft.fftfreq(h)[:, None]
	fx = np.fft.fftfreq(w)[None, :]
	g = np.exp(-2.0 * (np.pi ** 2) * (sigma ** 2) * (fx * fx + fy * fy))
	if a.ndim == 2:
		return np.real(np.fft.ifft2(np.fft.fft2(a) * g)).astype(np.float32)
	out = np.empty_like(a)
	for c in range(a.shape[2]):
		out[..., c] = np.real(np.fft.ifft2(np.fft.fft2(a[..., c]) * g))
	return out.astype(np.float32)


def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
	t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


def voronoi_cells(size: int, n_points: int, seed: int) -> tuple[np.ndarray, np.ndarray]:
	"""Periodic Voronoi: returns (F1 distance in px, cell id)."""
	r = rng(seed)
	pts = r.random((n_points, 2)) * size
	yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
	best = np.full((size, size), 1e9, np.float32)
	ids = np.zeros((size, size), np.int32)
	for i, (px, py) in enumerate(pts):
		dx = np.abs(xx - px)
		dx = np.minimum(dx, size - dx)
		dy = np.abs(yy - py)
		dy = np.minimum(dy, size - dy)
		d = np.sqrt(dx * dx + dy * dy)
		m = d < best
		best[m] = d[m]
		ids[m] = i
	return best, ids


# --------------------------------------------------------------------------- stamping
def stamp_wrap(dst: np.ndarray, src: np.ndarray, cx: float, cy: float, mode: str = "max") -> None:
	"""Stamp `src` (h, w) centred at (cx, cy) into dst with wrap-around."""
	H, W = dst.shape[:2]
	h, w = src.shape[:2]
	x0 = int(round(cx - w / 2))
	y0 = int(round(cy - h / 2))
	ys = (np.arange(h) + y0) % H
	xs = (np.arange(w) + x0) % W
	region = dst[np.ix_(ys, xs)]
	if mode == "max":
		dst[np.ix_(ys, xs)] = np.maximum(region, src)
	elif mode == "min":
		dst[np.ix_(ys, xs)] = np.minimum(region, src)
	elif mode == "add":
		dst[np.ix_(ys, xs)] = region + src
	elif mode == "mul":
		dst[np.ix_(ys, xs)] = region * src
	else:
		raise ValueError(mode)


def dome(radius_px: float, profile: float = 1.0) -> np.ndarray:
	"""Round bump (rivet / bolt head) height 0..1."""
	r = int(np.ceil(radius_px)) + 1
	yy, xx = np.mgrid[-r:r + 1, -r:r + 1].astype(np.float32)
	d = np.sqrt(xx * xx + yy * yy) / radius_px
	h = np.sqrt(np.clip(1.0 - d * d, 0.0, 1.0)) ** profile
	return h.astype(np.float32)


def disc(radius_px: float, soft: float = 1.0) -> np.ndarray:
	r = int(np.ceil(radius_px + soft)) + 1
	yy, xx = np.mgrid[-r:r + 1, -r:r + 1].astype(np.float32)
	d = np.sqrt(xx * xx + yy * yy)
	return np.clip((radius_px - d) / max(soft, 1e-3) + 0.5, 0.0, 1.0).astype(np.float32)


def draw_lines_wrap(size: int, lines: Iterable[tuple[float, float, float, float, float, float]],
		supersample: int = 2) -> np.ndarray:
	"""Draw anti-aliased lines (x0, y0, x1, y1, width, value) with wrap-around.

	Returns float array (size, size) holding the max value per pixel.
	"""
	ss = supersample
	img = Image.new("L", (size * 3 * ss, size * 3 * ss), 0)
	d = ImageDraw.Draw(img)
	for (x0, y0, x1, y1, w, v) in lines:
		c = int(np.clip(v, 0, 1) * 255)
		for ox in (0, size, 2 * size):
			for oy in (0, size, 2 * size):
				d.line([((x0 + ox) * ss, (y0 + oy) * ss), ((x1 + ox) * ss, (y1 + oy) * ss)], fill=c,
						width=max(1, int(round(w * ss))))
	img = img.resize((size * 3, size * 3), Image.LANCZOS)
	a = np.asarray(img, np.float32) / 255.0
	tiles = [a[oy:oy + size, ox:ox + size] for ox in (0, size, 2 * size) for oy in (0, size, 2 * size)]
	return np.maximum.reduce(tiles)


# --------------------------------------------------------------------------- maps
def height_to_normal(h: np.ndarray, strength: float, wrap: bool = True) -> np.ndarray:
	"""Height (H, W) in [0,1] -> normal map RGB [0,1] (OpenGL, +Y up = green)."""
	if wrap:
		dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5
		dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5
	else:
		dx = np.gradient(h, axis=1)
		dy = np.gradient(h, axis=0)
	nx = -dx * strength
	ny = dy * strength  # image rows go down; OpenGL normal Y goes up
	nz = np.ones_like(h)
	ln = np.sqrt(nx * nx + ny * ny + nz * nz)
	n = np.stack([nx / ln, ny / ln, nz / ln], axis=-1)
	return (n * 0.5 + 0.5).astype(np.float32)


def cavity_from_height(h: np.ndarray, radius: float = 3.0, strength: float = 4.0) -> np.ndarray:
	"""Cheap AO/cavity: pixels below their blurred neighbourhood get darker."""
	b = blur_wrap(h, radius)
	c = 1.0 - np.clip((b - h) * strength, 0.0, 1.0)
	return c.astype(np.float32)


# --------------------------------------------------------------------------- colour
def srgb(c: tuple[float, float, float] | str) -> np.ndarray:
	if isinstance(c, str):
		c = c.lstrip("#")
		return np.array([int(c[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)
	return np.array(c, np.float32)


def lerp(a, b, t):
	return a + (b - a) * t


# --------------------------------------------------------------------------- IO
def to_u8(a: np.ndarray) -> np.ndarray:
	return (np.clip(a, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


def save_png(path: str, a: np.ndarray) -> None:
	os.makedirs(os.path.dirname(path), exist_ok=True)
	if a.ndim == 2:
		img = Image.fromarray(to_u8(a), "L")
	elif a.shape[2] == 3:
		img = Image.fromarray(to_u8(a), "RGB")
	else:
		img = Image.fromarray(to_u8(a), "RGBA")
	img.save(path, optimize=True)


def save_image(path: str, img: Image.Image) -> None:
	os.makedirs(os.path.dirname(path), exist_ok=True)
	img.save(path, optimize=True)


_UID_RE = re.compile(r'^uid="(uid://[a-z0-9]+)"', re.M)

IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"
{uid_line}
[params]

compress/mode={mode}
compress/high_quality={hq}
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map={normal}
compress/channel_pack=0
mipmaps/generate={mips}
mipmaps/limit=-1
roughness/mode={rough_mode}
roughness/src_normal="{rough_src}"
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit={size_limit}
detect_3d/compress_to=0
"""


def write_import(png_path: str, *, vram: bool = True, normal: bool = False, mipmaps: bool = True,
		high_quality: bool = False, size_limit: int = 0) -> None:
	"""Writes/refreshes the Godot .import file next to a generated PNG.

	Keeps an existing uid so scenes/materials referencing the texture stay valid.
	"""
	imp = png_path + ".import"
	uid_line = ""
	if os.path.exists(imp):
		with open(imp, "r", encoding="utf-8") as f:
			m = _UID_RE.search(f.read())
		if m:
			uid_line = 'uid="%s"\n' % m.group(1)
	text = IMPORT_TEMPLATE.format(
		uid_line=uid_line,
		mode=2 if vram else 0,
		hq="true" if high_quality else "false",
		normal=1 if normal else 2,
		mips="true" if mipmaps else "false",
		rough_mode=0,
		rough_src="",
		size_limit=size_limit,
	)
	with open(imp, "w", encoding="utf-8", newline="\n") as f:
		f.write(text)


def save_set(out_dir: str, name: str, albedo: np.ndarray, normal: np.ndarray, orm: np.ndarray,
		size_limit: int = 0) -> None:
	"""Saves <name>_albedo.png (RGBA), <name>_normal.png, <name>_orm.png + .import files."""
	pa = os.path.join(out_dir, name + "_albedo.png")
	pn = os.path.join(out_dir, name + "_normal.png")
	po = os.path.join(out_dir, name + "_orm.png")
	save_png(pa, albedo)
	save_png(pn, normal)
	save_png(po, orm)
	write_import(pa, size_limit=size_limit)
	write_import(pn, normal=True, size_limit=size_limit)
	write_import(po, size_limit=size_limit)


# --------------------------------------------------------------------------- packing
def pack_skyline(sizes: dict[str, tuple[int, int]], width: int, height: int, pad: int = 8,
		y_start: int = 0) -> dict[str, tuple[int, int]]:
	"""Skyline bottom-left rectangle packing. Returns name -> (x, y)."""
	items = sorted(sizes.items(), key=lambda kv: (-kv[1][0] * kv[1][1], kv[0]))
	sky = [[0, y_start, width]]
	out: dict[str, tuple[int, int]] = {}
	for name, (w, h) in items:
		W = w + pad
		H = h + pad
		best = None
		for i in range(len(sky)):
			x0 = sky[i][0]
			if x0 + W > width + pad:
				break
			top = 0
			span = 0
			j = i
			while span < W and j < len(sky):
				top = max(top, sky[j][1])
				span += sky[j][2]
				j += 1
			if span < W or top + H > height + pad:
				continue
			if best is None or top < best[1] or (top == best[1] and x0 < best[0]):
				best = (x0, top)
		if best is None:
			raise RuntimeError("atlas overflow at %s" % name)
		x, y = best
		out[name] = (x, y)
		segs = []
		for seg in sky:
			sx, sy, sw = seg
			ex = sx + sw
			if ex <= x or sx >= x + W:
				segs.append(seg)
				continue
			if sx < x:
				segs.append([sx, sy, x - sx])
			if ex > x + W:
				segs.append([x + W, sy, ex - (x + W)])
		segs.append([x, y + H, W])
		segs.sort(key=lambda s: s[0])
		merged: list[list[int]] = []
		for seg in segs:
			if merged and merged[-1][1] == seg[1] and merged[-1][0] + merged[-1][2] == seg[0]:
				merged[-1][2] += seg[2]
			else:
				merged.append(seg)
		sky = merged
	return out


# --------------------------------------------------------------------------- text
_font_cache: dict[tuple[str, int], ImageFont.FreeTypeFont] = {}


def font(path: str, size: int) -> ImageFont.FreeTypeFont:
	key = (path, size)
	if key not in _font_cache:
		_font_cache[key] = ImageFont.truetype(path, size)
	return _font_cache[key]


def fit_font(path: str, text: str, max_w: int, max_h: int, start: int = 400) -> ImageFont.FreeTypeFont:
	"""Largest font size so that `text` fits in max_w x max_h."""
	size = start
	while size > 6:
		f = font(path, size)
		l, t, r, b = f.getbbox(text)
		if r - l <= max_w and b - t <= max_h:
			return f
		size = int(size * 0.94)
	return font(path, 6)


def draw_text_centered(d: ImageDraw.ImageDraw, box: tuple[int, int, int, int], text: str, path: str,
		fill, max_fill: float = 0.86, max_h_frac: float = 0.62, anchor_x: str = "c") -> None:
	x0, y0, x1, y1 = box
	w = x1 - x0
	h = y1 - y0
	f = fit_font(path, text, int(w * max_fill), int(h * max_h_frac))
	l, t, r, b = f.getbbox(text)
	tw = r - l
	th = b - t
	if anchor_x == "c":
		tx = x0 + (w - tw) / 2 - l
	elif anchor_x == "l":
		tx = x0 + w * (1 - max_fill) / 2 - l
	else:
		tx = x1 - w * (1 - max_fill) / 2 - tw - l
	ty = y0 + (h - th) / 2 - t
	d.text((tx, ty), text, font=f, fill=fill)


def grunge_overlay(img: Image.Image, seed: int, amount: float = 0.25, scale_beta: float = 2.2) -> Image.Image:
	"""Multiplies an RGBA/RGB image by tileable grime noise (wear for signs)."""
	w, h = img.size
	n = fbm((h, w), seed, beta=scale_beta)
	n2 = fbm((h, w), seed + 1, beta=1.2)
	g = 1.0 - amount * smoothstep(0.45, 0.9, n) - amount * 0.35 * n2
	a = np.asarray(img).astype(np.float32) / 255.0
	a[..., :3] *= g[..., None]
	return Image.fromarray(to_u8(a), img.mode)
