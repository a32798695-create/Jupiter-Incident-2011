"""Signage / labels / trims atlas (2048x2048 RGBA) with Russian text + JSON rect map.

Top rows are full-width horizontal trims that tile in U (hazard stripes etc.).
Everything else is shelf-packed below. The JSON (signs_atlas.json) maps each
region name to [u0, v0, u1, v1] (UV, v down) and its pixel size; the GDScript
mesh builder reads it to UV-map sign quads.
"""
from __future__ import annotations

import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import texlib as T

OUT = os.path.join(T.ROOT, "assets", "textures", "ship")
SIZE = 2048

CREAM = (232, 226, 207, 255)
CREAM_D = (205, 198, 178, 255)
RED = (186, 32, 28, 255)
NAVY = (26, 40, 66, 255)
YELLOW = (240, 186, 24, 255)
BLACK = (22, 22, 22, 255)
WHITE = (244, 243, 236, 255)
GREEN = (22, 140, 72, 255)
BLUE = (34, 92, 176, 255)
ORANGE = (226, 110, 24, 255)
GREY = (120, 124, 128, 255)

regions: dict[str, Image.Image] = {}
trims: dict[str, Image.Image] = {}


# --------------------------------------------------------------------------- primitives
def new(w: int, h: int, col=(0, 0, 0, 0)) -> tuple[Image.Image, ImageDraw.ImageDraw]:
	im = Image.new("RGBA", (w, h), col)
	return im, ImageDraw.Draw(im)


def bolt(d: ImageDraw.ImageDraw, x: float, y: float, r: float) -> None:
	d.ellipse([x - r, y - r, x + r, y + r], fill=(150, 150, 146, 255), outline=(70, 70, 70, 255), width=max(1, int(r * 0.25)))
	d.ellipse([x - r * 0.45, y - r * 0.6, x + r * 0.2, y - r * 0.05], fill=(205, 205, 200, 255))
	d.line([x - r * 0.6, y + r * 0.1, x + r * 0.6, y - r * 0.1], fill=(60, 60, 60, 255), width=max(1, int(r * 0.22)))


def plate(w: int, h: int, bg, border=None, bw: int = 6, radius: int = 10, bolts: bool = True,
		inner_border=None) -> tuple[Image.Image, ImageDraw.ImageDraw]:
	im, d = new(w, h)
	d.rounded_rectangle([0, 0, w - 1, h - 1], radius=radius, fill=bg)
	if border:
		d.rounded_rectangle([bw // 2, bw // 2, w - 1 - bw // 2, h - 1 - bw // 2], radius=max(1, radius - 2), outline=border, width=bw)
	if inner_border:
		m = bw * 2 + 4
		d.rounded_rectangle([m, m, w - 1 - m, h - 1 - m], radius=max(1, radius - 4), outline=inner_border, width=2)
	if bolts:
		r = max(3, min(w, h) * 0.045)
		m = r * 2.2
		for (x, y) in ((m, m), (w - m, m), (m, h - m), (w - m, h - m)):
			bolt(d, x, y, r)
	return im, d


def arrow(d: ImageDraw.ImageDraw, cx: float, cy: float, size: float, direction: str, fill) -> None:
	s = size
	pts = [(-0.5, -0.18), (0.08, -0.18), (0.08, -0.45), (0.5, 0.0), (0.08, 0.45), (0.08, 0.18), (-0.5, 0.18)]
	ang = {"r": 0.0, "l": math.pi, "u": -math.pi / 2, "d": math.pi / 2}[direction]
	c, sn = math.cos(ang), math.sin(ang)
	poly = [(cx + (x * c - y * sn) * s, cy + (x * sn + y * c) * s) for (x, y) in pts]
	d.polygon(poly, fill=fill)


def bolt_symbol(d: ImageDraw.ImageDraw, cx: float, cy: float, s: float, fill) -> None:
	pts = [(0.12, -0.5), (-0.28, 0.08), (-0.02, 0.08), (-0.14, 0.5), (0.28, -0.1), (0.02, -0.1), (0.16, -0.5)]
	d.polygon([(cx + x * s, cy + y * s) for (x, y) in pts], fill=fill)


def triangle(d: ImageDraw.ImageDraw, cx: float, cy: float, s: float, fill, outline, ow: int) -> None:
	h = s * math.sqrt(3) / 2
	pts = [(cx, cy - h * 0.62), (cx + s / 2, cy + h * 0.38), (cx - s / 2, cy + h * 0.38)]
	d.polygon(pts, fill=outline)
	k = ow * 1.9
	inner = [(cx, cy - h * 0.62 + k * 1.15), (cx + s / 2 - k, cy + h * 0.38 - k * 0.55), (cx - s / 2 + k, cy + h * 0.38 - k * 0.55)]
	d.polygon(inner, fill=fill)


def text(d, box, s, fill, fnt=T.FONT_SIGN, max_fill=0.86, max_h=0.62, anchor="c"):
	T.draw_text_centered(d, box, s, fnt, fill, max_fill, max_h, anchor)


def wear(im: Image.Image, seed: int, amount: float = 0.22) -> Image.Image:
	return T.grunge_overlay(im, seed, amount)


REGION_SCALE = 0.7


def add(name: str, im: Image.Image, seed: int | None = None, amount: float = 0.2) -> None:
	if seed is not None:
		im = wear(im, seed, amount)
	if REGION_SCALE != 1.0:
		im = im.resize((max(8, round(im.width * REGION_SCALE)), max(8, round(im.height * REGION_SCALE))), Image.LANCZOS)
	regions[name] = im


# --------------------------------------------------------------------------- content
ROOMS = [
	("room_bridge", "01", "МОСТИК"),
	("room_quarters", "02", "ЖИЛОЙ ОТСЕК"),
	("room_food", "03", "СКЛАД ПРОДОВОЛЬСТВИЯ"),
	("room_electrical", "04", "ЭЛЕКТРОЩИТОВАЯ"),
	("room_armory", "05", "ОРУЖЕЙНАЯ"),
	("room_airlock", "06", "ШЛЮЗ"),
]

DIRS = [
	("bridge", "МОСТИК"),
	("quarters", "ЖИЛОЙ ОТСЕК"),
	("food", "СКЛАД"),
	("electrical", "ЭЛЕКТРОЩИТОВАЯ"),
	("armory", "ОРУЖЕЙНАЯ"),
	("airlock", "ШЛЮЗ"),
]


def build_room_signs() -> None:
	for i, (name, num, label) in enumerate(ROOMS):
		w, h = 640, 128
		im, d = plate(w, h, CREAM, border=BLACK, bw=5, radius=8, bolts=False)
		d.rectangle([5, 5, 128, h - 6], fill=RED)
		text(d, (5, 5, 128, h - 6), num, WHITE, T.FONT_SIGN, 0.8, 0.6)
		text(d, (134, 4, w - 8, h - 4), label, BLACK, T.FONT_SIGN, 0.9, 0.5)
		add(name, im, 100 + i, 0.15)


def build_dir_signs() -> None:
	for i, (key, label) in enumerate(DIRS):
		for a in (("l", "r", "u") if key in ("bridge", "airlock") else ("l", "r")):
			w, h = 384, 96
			im, d = plate(w, h, NAVY, border=WHITE, bw=3, radius=6, bolts=False)
			if a == "r":
				text(d, (10, 6, w - 96, h - 6), label, WHITE, T.FONT_SIGN, 0.92, 0.48, "l")
				arrow(d, w - 50, h / 2, 64, "r", YELLOW)
			elif a == "l":
				arrow(d, 50, h / 2, 64, "l", YELLOW)
				text(d, (96, 6, w - 10, h - 6), label, WHITE, T.FONT_SIGN, 0.92, 0.48, "r")
			else:
				arrow(d, 50, h / 2, 60, "u", YELLOW)
				text(d, (96, 6, w - 10, h - 6), label, WHITE, T.FONT_SIGN, 0.92, 0.48, "l")
			add("dir_%s_%s" % (key, a), im, 200 + i * 3 + "lru".index(a), 0.12)


def build_warnings() -> None:
	# Big high-voltage sign (portrait)
	w, h = 384, 512
	im, d = plate(w, h, WHITE, border=RED, bw=10, radius=10)
	triangle(d, w / 2, 190, 280, YELLOW, BLACK, 16)
	bolt_symbol(d, w / 2, 205, 150, BLACK)
	text(d, (20, 320, w - 20, 400), "ОПАСНО!", RED, T.FONT_SIGN, 0.86, 0.75)
	text(d, (20, 395, w - 20, 445), "ВЫСОКОЕ", BLACK, T.FONT_SIGN, 0.86, 0.75)
	text(d, (20, 440, w - 20, 490), "НАПРЯЖЕНИЕ", BLACK, T.FONT_SIGN, 0.86, 0.75)
	add("warn_voltage", im, 300, 0.25)
	# Landscape voltage sign
	w, h = 512, 192
	im, d = plate(w, h, YELLOW, border=BLACK, bw=8, radius=8)
	triangle(d, 92, 100, 140, YELLOW, BLACK, 10)
	bolt_symbol(d, 92, 108, 74, BLACK)
	text(d, (170, 20, w - 20, 100), "ОПАСНО!", BLACK, T.FONT_SIGN, 0.9, 0.8)
	text(d, (170, 95, w - 20, 175), "ВЫСОКОЕ НАПРЯЖЕНИЕ", BLACK, T.FONT_NARROW, 0.95, 0.6)
	add("warn_voltage_wide", im, 301, 0.25)
	# small triangle only
	w = 160
	im, d = new(w, w)
	triangle(d, w / 2, w * 0.56, w * 0.96, YELLOW, BLACK, 9)
	bolt_symbol(d, w / 2, w * 0.62, w * 0.5, BLACK)
	add("warn_tri_bolt", im, 302, 0.2)
	im, d = new(w, w)
	triangle(d, w / 2, w * 0.56, w * 0.96, YELLOW, BLACK, 9)
	d.rectangle([w / 2 - 7, w * 0.36, w / 2 + 7, w * 0.66], fill=BLACK)
	d.ellipse([w / 2 - 8, w * 0.71, w / 2 + 8, w * 0.81], fill=BLACK)
	add("warn_tri_excl", im, 303, 0.2)
	# Decompression
	w, h = 512, 256
	im, d = plate(w, h, YELLOW, border=BLACK, bw=8, radius=8)
	d.rectangle([8, 8, w - 9, 70], fill=BLACK)
	text(d, (8, 8, w - 9, 70), "ВНИМАНИЕ!", YELLOW, T.FONT_SIGN, 0.8, 0.7)
	text(d, (16, 78, w - 16, 160), "РАЗГЕРМЕТИЗАЦИЯ", BLACK, T.FONT_SIGN, 0.92, 0.6)
	text(d, (16, 160, w - 16, 240), "ПРОВЕРЬ ДАВЛЕНИЕ ПЕРЕД ВЫХОДОМ", BLACK, T.FONT_NARROW, 0.92, 0.45)
	add("warn_decompression", im, 304, 0.22)
	# "Do not switch on! People working" — classic
	w, h = 448, 224
	im, d = plate(w, h, WHITE, border=RED, bw=12, radius=4, bolts=False)
	text(d, (20, 24, w - 20, 112), "НЕ ВКЛЮЧАТЬ!", RED, T.FONT_SIGN, 0.9, 0.7)
	text(d, (20, 112, w - 20, 200), "РАБОТАЮТ ЛЮДИ", BLACK, T.FONT_SIGN, 0.9, 0.62)
	add("warn_people", im, 305, 0.3)
	# Oxygen label
	w, h = 384, 128
	im, d = plate(w, h, BLUE, border=WHITE, bw=4, radius=8)
	text(d, (10, 8, 150, h - 8), "O2", WHITE, T.FONT_SIGN, 0.8, 0.7)
	text(d, (140, 8, w - 14, h - 8), "КИСЛОРОД", WHITE, T.FONT_SIGN, 0.92, 0.5)
	add("label_oxygen", im, 306, 0.18)
	# Exit (lightbox)
	w, h = 320, 112
	im, d = plate(w, h, GREEN, border=WHITE, bw=4, radius=6, bolts=False)
	text(d, (10, 8, w - 10, h - 8), "ВЫХОД", WHITE, T.FONT_SIGN, 0.8, 0.6)
	add("sign_exit", im)
	im, d = plate(w, h, RED, border=WHITE, bw=4, radius=6, bolts=False)
	text(d, (10, 8, w - 10, h - 8), "ОГНЕТУШИТЕЛЬ", WHITE, T.FONT_SIGN, 0.88, 0.48)
	add("sign_extinguisher", im)
	im, d = plate(w, h, RED, border=WHITE, bw=4, radius=6, bolts=False)
	text(d, (10, 8, w - 10, h - 8), "АВАРИЯ", WHITE, T.FONT_SIGN, 0.8, 0.6)
	add("sign_alarm", im)
	im, d = plate(w, h, (20, 20, 20, 255), border=YELLOW, bw=4, radius=6, bolts=False)
	text(d, (10, 8, w - 10, h - 8), "ДОСТУП ОГРАНИЧЕН", YELLOW, T.FONT_NARROW, 0.9, 0.5)
	add("sign_restricted", im, 307, 0.15)
	# no smoking (prohibition)
	w = 192
	im, d = plate(w, w, WHITE, bolts=False, radius=6)
	d.ellipse([16, 12, w - 16, w - 20], outline=RED, width=16)
	d.rectangle([60, 92, 130, 104], fill=BLACK)
	d.rectangle([132, 92, 142, 104], fill=ORANGE)
	d.line([40, 40, w - 40, w - 48], fill=RED, width=16)
	add("sign_no_smoking", im, 308, 0.2)


def build_labels() -> None:
	small = [
		("lbl_main_switch", "ГЛАВНЫЙ РУБИЛЬНИК", CREAM, BLACK),
		("lbl_on", "ВКЛ", GREEN, WHITE),
		("lbl_off", "ВЫКЛ", RED, WHITE),
		("lbl_panel", "ЩИТ РАСПРЕДЕЛИТЕЛЬНЫЙ ЩР-1", CREAM, BLACK),
		("lbl_volt", "380 В  50 Гц", BLACK, YELLOW),
		("lbl_emergency_power", "АВАРИЙНОЕ ПИТАНИЕ", RED, WHITE),
		("lbl_grounded", "ЗАЗЕМЛЕНО", GREEN, WHITE),
		("lbl_transformer", "ТРАНСФОРМАТОР Т-1", CREAM, BLACK),
		("lbl_transformer2", "ТРАНСФОРМАТОР Т-2", CREAM, BLACK),
		("lbl_nav", "НАВИГАЦИЯ", NAVY, WHITE),
		("lbl_scanner", "СКАНЕР", NAVY, WHITE),
		("lbl_pressure", "ДАВЛЕНИЕ", NAVY, WHITE),
		("lbl_comms", "СВЯЗЬ", NAVY, WHITE),
		("lbl_engine", "ДВИГАТЕЛЬ", NAVY, WHITE),
		("lbl_life", "ЖИЗНЕОБЕСПЕЧЕНИЕ", NAVY, WHITE),
		("lbl_power", "ПИТАНИЕ", NAVY, WHITE),
		("lbl_airlock1", "ШЛЮЗ №1", NAVY, WHITE),
		("lbl_outer_hatch", "ВНЕШНИЙ ЛЮК", YELLOW, BLACK),
		("lbl_suit1", "СКАФАНДР СК-1", CREAM, BLACK),
		("lbl_suit2", "СКАФАНДР СК-2", CREAM, BLACK),
		("lbl_blaster", "БЛАСТЕР Б-11", BLACK, YELLOW),
		("lbl_cells", "ЭНЕРГОЯЧЕЙКИ", BLACK, YELLOW),
		("lbl_ammo", "БОЕКОМПЛЕКТ", BLACK, YELLOW),
		("lbl_dispenser", "ПИЩЕВОЙ АВТОМАТ", CREAM, BLACK),
		("lbl_water", "ВОДА ПИТЬЕВАЯ", BLUE, WHITE),
		("lbl_freezer", "ХРАНИТЬ ПРИ −18 °C", (200, 230, 245, 255), NAVY),
		("lbl_bunk1", "КОЙКА 1", CREAM, BLACK),
		("lbl_bunk2", "КОЙКА 2", CREAM, BLACK),
		("lbl_bunk3", "КОЙКА 3", CREAM, BLACK),
		("lbl_bunk4", "КОЙКА 4", CREAM, BLACK),
		("lbl_reactor", "РЕАКТОР", YELLOW, BLACK),
		("lbl_deck", "ПАЛУБА 2", BLACK, WHITE),
		("lbl_first_aid", "АПТЕЧКА", WHITE, RED),
		("lbl_fire_hose", "ПОЖАРНЫЙ ЩИТ", RED, WHITE),
	]
	for i, (name, s, bg, fg) in enumerate(small):
		w, h = 320, 72
		im, d = plate(w, h, bg, border=None, radius=5, bolts=False)
		d.rounded_rectangle([3, 3, w - 4, h - 4], radius=4, outline=(0, 0, 0, 90), width=2)
		text(d, (6, 4, w - 6, h - 4), s, fg, T.FONT_NARROW, 0.92, 0.66)
		add(name, im, 400 + i, 0.14)
	# breaker numbers 1..8 (small squares)
	for n in range(1, 9):
		im, d = plate(64, 64, CREAM, radius=4, bolts=False)
		text(d, (0, 0, 64, 64), str(n), BLACK, T.FONT_SIGN, 0.7, 0.7)
		add("num_%d" % n, im)


def build_crate_labels() -> None:
	crates = [
		("crate_food", "ПРОДОВОЛЬСТВИЕ", "ПАЁК СУТОЧНЫЙ  ·  ГОСТ 2011", CREAM, BLACK, RED),
		("crate_food2", "ПРОДОВОЛЬСТВИЕ", "КОНСЕРВЫ МЯСНЫЕ  ·  48 ШТ.", CREAM, BLACK, GREEN),
		("crate_food3", "ПРОДОВОЛЬСТВИЕ", "СУБЛИМИРОВАННЫЕ ПРОДУКТЫ", CREAM, BLACK, ORANGE),
		("crate_water", "ВОДА ПИТЬЕВАЯ", "20 Л  ·  РЕГЕНЕРАЦИЯ", (210, 228, 240, 255), NAVY, BLUE),
		("crate_frozen", "ЗАМОРОЖЕННОЕ", "ХРАНИТЬ ПРИ −18 °C", (210, 228, 240, 255), NAVY, BLUE),
		("crate_cells", "ЭНЕРГОЯЧЕЙКИ", "ЭЯ-7  ·  ОГНЕОПАСНО", (40, 44, 40, 255), YELLOW, YELLOW),
		("crate_ammo", "БОЕКОМПЛЕКТ", "ДЛЯ БЛАСТЕРА Б-11", (60, 66, 50, 255), WHITE, RED),
		("crate_parts", "ЗАПЧАСТИ", "ЭЛЕКТРООБОРУДОВАНИЕ", CREAM, BLACK, GREY),
	]
	for i, (name, title, sub, bg, fg, band) in enumerate(crates):
		w, h = 384, 192
		im, d = plate(w, h, bg, border=fg, bw=4, radius=6, bolts=False)
		d.rectangle([4, 4, w - 5, 30], fill=band)
		text(d, (14, 34, w - 14, 120), title, fg, T.FONT_SIGN, 0.92, 0.6)
		text(d, (14, 116, w - 14, 160), sub, fg, T.FONT_NARROW, 0.92, 0.7)
		# barcode-ish lot number
		rr = T.rng(500 + i)
		x = 16
		while x < 150:
			bw = int(rr.integers(1, 4))
			d.rectangle([x, 164, x + bw, 182], fill=fg)
			x += bw + int(rr.integers(1, 4))
		text(d, (160, 160, w - 14, 186), "ПАРТИЯ № %04d" % (1100 + i * 37), fg, T.FONT_MONO, 0.92, 0.8, "r")
		add(name, im, 520 + i, 0.25)


def build_stencils() -> None:
	"""Alpha stencils (painted on walls/floors). White or yellow paint."""
	st = [
		("st_deck2", "ПАЛУБА 2", WHITE),
		("st_section1", "СЕКЦИЯ 1", WHITE),
		("st_section2", "СЕКЦИЯ 2", WHITE),
		("st_section3", "СЕКЦИЯ 3", WHITE),
		("st_galileo", "ГАЛИЛЕЙ", WHITE),
		("st_crew", "ЭКИПАЖ", WHITE),
		("st_stop", "СТОП", YELLOW),
		("st_zone_airlock", "ЗОНА ШЛЮЗА", YELLOW),
		("st_c01", "С-01", WHITE),
		("st_c02", "С-02", WHITE),
		("st_c03", "С-03", WHITE),
		("st_c04", "С-04", WHITE),
		("st_kk11", "КК-11", WHITE),
		("st_o2", "O2", WHITE),
		("st_380", "380 В", YELLOW),
		("st_hatch", "ЛЮК", YELLOW),
	]
	for i, (name, s, col) in enumerate(st):
		w, h = 320, 96
		im, d = new(w, h)
		text(d, (4, 4, w - 4, h - 4), s, col, T.FONT_SIGN, 0.94, 0.8)
		# stencil bridges & paint breakup via alpha noise
		a = np.asarray(im).astype(np.float32) / 255.0
		n = T.fbm((h, w), 600 + i, beta=1.4, low_cut=8)
		a[..., 3] *= np.clip((n - 0.18) * 3.0, 0, 1)
		add(name, Image.fromarray(T.to_u8(a), "RGBA"))
	# big numerals (painted section numbers)
	for n in range(1, 7):
		w, h = 160, 160
		im, d = new(w, h)
		text(d, (0, 0, w, h), "%02d" % n, WHITE, T.FONT_SIGN, 0.9, 0.8)
		a = np.asarray(im).astype(np.float32) / 255.0
		nz = T.fbm((h, w), 700 + n, beta=1.4, low_cut=8)
		a[..., 3] *= np.clip((nz - 0.15) * 3.0, 0, 1)
		add("big_%02d" % n, Image.fromarray(T.to_u8(a), "RGBA"))


def gauge(name: str, unit: str, vmax: int, red_from: float, seed: int) -> None:
	s = 256
	im, d = new(s, s)
	c = s / 2
	d.ellipse([2, 2, s - 3, s - 3], fill=(40, 40, 42, 255))
	d.ellipse([12, 12, s - 13, s - 13], fill=(236, 232, 218, 255))
	a0, a1 = math.radians(135), math.radians(405)
	# red zone arc
	for k in range(60):
		t = red_from + (1 - red_from) * k / 59
		a = a0 + (a1 - a0) * t
		x = c + math.cos(a) * (c - 30)
		y = c + math.sin(a) * (c - 30)
		d.ellipse([x - 7, y - 7, x + 7, y + 7], fill=RED)
	for k in range(41):
		t = k / 40
		a = a0 + (a1 - a0) * t
		r0 = c - 22
		r1 = c - (44 if k % 5 == 0 else 34)
		d.line([c + math.cos(a) * r0, c + math.sin(a) * r0, c + math.cos(a) * r1, c + math.sin(a) * r1],
				fill=BLACK, width=4 if k % 5 == 0 else 2)
		if k % 10 == 0:
			v = int(vmax * t)
			f = T.font(T.FONT_NARROW, 22)
			tx = c + math.cos(a) * (c - 62)
			ty = c + math.sin(a) * (c - 62)
			l, tt, r, b = f.getbbox(str(v))
			d.text((tx - (r - l) / 2 - l, ty - (b - tt) / 2 - tt), str(v), font=f, fill=BLACK)
	f = T.font(T.FONT_SIGN, 30)
	l, tt, r, b = f.getbbox(unit)
	d.text((c - (r - l) / 2 - l, c + 40), unit, font=f, fill=BLACK)
	add(name, wear(im, seed, 0.12))


def build_gauges() -> None:
	gauge("gauge_pressure", "кПа", 200, 0.8, 800)
	gauge("gauge_volt", "В", 500, 0.85, 801)
	gauge("gauge_amp", "А", 100, 0.8, 802)


def build_keyboard() -> None:
	"""Keycap legends: 4 rows x 12 keys (Cyrillic ЙЦУКЕН) on 512x192."""
	rows = ["1234567890-=", "ЙЦУКЕНГШЩЗХЪ", "ФЫВАПРОЛДЖЭ↵", "ЯЧСМИТЬБЮ.▲▼"]
	w, h = 576, 192
	im, d = new(w, h, (30, 30, 32, 255))
	kw = w / 12
	kh = h / 4
	f = T.font(T.FONT_NARROW, 30)
	for j, row in enumerate(rows):
		for i, ch in enumerate(row):
			x0, y0 = i * kw, j * kh
			d.rounded_rectangle([x0 + 3, y0 + 3, x0 + kw - 4, y0 + kh - 4], radius=6, fill=(214, 210, 196, 255))
			l, t, r, b = f.getbbox(ch)
			d.text((x0 + kw / 2 - (r - l) / 2 - l, y0 + kh / 2 - (b - t) / 2 - t - 2), ch, font=f, fill=(30, 30, 30, 255))
	add("keyboard", im, 850, 0.15)


def build_posters() -> None:
	# Retro space-program poster: "ВПЕРЁД, К ЮПИТЕРУ!"
	w, h = 384, 576
	im, d = new(w, h, (232, 216, 180, 255))
	# sky gradient
	for y in range(40, 400):
		t = (y - 40) / 360
		col = (int(20 + 40 * t), int(24 + 30 * t), int(60 + 60 * t), 255)
		d.line([24, y, w - 24, y], fill=col)
	# stars
	rr = T.rng(901)
	for _ in range(90):
		x = rr.uniform(26, w - 26)
		y = rr.uniform(42, 380)
		r = rr.uniform(0.6, 1.8)
		d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 250, 230, 255))
	# Jupiter with bands
	cx, cy, R = w * 0.62, 250, 120
	for yy in range(int(cy - R), int(cy + R)):
		dy = (yy - cy) / R
		half = R * math.sqrt(max(0.0, 1 - dy * dy))
		band = 0.5 + 0.5 * math.sin(dy * 14 + math.sin(dy * 5) * 1.5)
		col = (int(200 + 40 * band), int(140 + 50 * band), int(90 + 40 * band), 255)
		d.line([cx - half, yy, cx + half, yy], fill=col)
	d.ellipse([cx - 25, cy + 30, cx + 15, cy + 52], fill=(190, 90, 60, 255))
	# shadow side
	sh = Image.new("L", (w, h), 0)
	sd = ImageDraw.Draw(sh)
	sd.ellipse([cx - R - 70, cy - R - 10, cx + R - 90, cy + R + 10], fill=140)
	sh = sh.filter(ImageFilter.GaussianBlur(18))
	mask = Image.new("L", (w, h), 0)
	ImageDraw.Draw(mask).ellipse([cx - R, cy - R, cx + R, cy + R], fill=255)
	from PIL import ImageChops
	sh = ImageChops.multiply(sh, mask)
	dark = Image.new("RGBA", (w, h), (10, 12, 30, 255))
	im = Image.composite(dark, im, sh.point(lambda v: int(v * 0.8)))
	d = ImageDraw.Draw(im)
	# rocket silhouette
	rx, ry = 110, 300
	d.polygon([(rx, ry - 90), (rx + 16, ry - 50), (rx + 16, ry + 30), (rx - 16, ry + 30), (rx - 16, ry - 50)], fill=(240, 236, 224, 255))
	d.polygon([(rx - 16, ry + 5), (rx - 34, ry + 40), (rx - 16, ry + 30)], fill=RED)
	d.polygon([(rx + 16, ry + 5), (rx + 34, ry + 40), (rx + 16, ry + 30)], fill=RED)
	d.polygon([(rx - 10, ry + 30), (rx + 10, ry + 30), (rx, ry + 80)], fill=ORANGE)
	d.rectangle([24, 400, w - 24, h - 24], fill=RED)
	text(d, (30, 408, w - 30, 470), "ВПЕРЁД,", WHITE, T.FONT_SIGN, 0.9, 0.8)
	text(d, (30, 466, w - 30, 530), "К ЮПИТЕРУ!", WHITE, T.FONT_SIGN, 0.9, 0.8)
	text(d, (30, 528, w - 30, 548), "ЭКСПЕДИЦИЯ «ГАЛИЛЕЙ» · 2011", (250, 220, 200, 255), T.FONT_NARROW, 0.9, 0.9)
	add("poster_jupiter", im, 902, 0.3)
	# Calendar 2011
	w, h = 256, 352
	im, d = new(w, h, (240, 238, 230, 255))
	d.rectangle([0, 0, w, 84], fill=RED)
	text(d, (0, 4, w, 60), "2011", WHITE, T.FONT_SIGN, 0.7, 0.8)
	text(d, (0, 54, w, 82), "НОЯБРЬ", WHITE, T.FONT_NARROW, 0.6, 0.85)
	f = T.font(T.FONT_NARROW, 20)
	days = "ПН ВТ СР ЧТ ПТ СБ ВС".split()
	for i, dd in enumerate(days):
		d.text((14 + i * 33, 96), dd, font=f, fill=RED if i >= 5 else BLACK)
	n = 1
	for row in range(5):
		for col in range(7):
			if row == 0 and col < 1:
				continue
			if n > 30:
				break
			c = RED if col >= 5 else BLACK
			d.text((16 + col * 33, 130 + row * 40), str(n), font=f, fill=c)
			if n < 24:
				d.line([12 + col * 33, 150 + row * 40, 40 + col * 33, 128 + row * 40], fill=(40, 40, 160, 255), width=2)
			n += 1
	add("calendar", im, 903, 0.2)
	# Daily schedule sheet
	w, h = 256, 352
	im, d = new(w, h, (236, 234, 222, 255))
	text(d, (10, 8, w - 10, 44), "РАСПОРЯДОК ДНЯ", BLACK, T.FONT_SIGN, 0.92, 0.7)
	items = ["07:00  ПОДЪЁМ", "07:30  ЗАВТРАК", "08:00  ПРОВЕРКА СИСТЕМ", "10:00  НАУЧНАЯ РАБОТА",
		"13:00  ОБЕД", "14:00  ТРЕНИРОВКА", "16:00  СВЯЗЬ С ЦУП", "19:00  УЖИН", "21:00  СВОБОДНОЕ ВРЕМЯ", "23:00  ОТБОЙ"]
	f = T.font(T.FONT_NARROW, 19)
	for i, it in enumerate(items):
		d.text((14, 56 + i * 28), it, font=f, fill=(30, 30, 40, 255))
		d.line([12, 80 + i * 28, w - 12, 80 + i * 28], fill=(170, 170, 190, 255), width=1)
	add("schedule", im, 904, 0.2)
	# mission patch
	s = 256
	im, d = new(s, s)
	d.ellipse([2, 2, s - 3, s - 3], fill=NAVY, outline=(220, 180, 60, 255), width=8)
	d.ellipse([60, 60, s - 60, s - 60], fill=(214, 150, 92, 255))
	for k in range(6):
		y = 80 + k * 17
		d.line([70, y, s - 70, y + 4], fill=(180, 110, 70, 255), width=5)
	d.arc([24, 90, s - 24, s - 90], 200, 340, fill=WHITE, width=4)
	d.ellipse([200, 104, 214, 118], fill=WHITE)
	f = T.font(T.FONT_SIGN, 24)
	txt = "ГАЛИЛЕЙ"
	l, t, r, b = f.getbbox(txt)
	d.text((s / 2 - (r - l) / 2 - l, 22), txt, font=f, fill=(240, 210, 120, 255))
	txt = "ЮПИТЕР · 2011"
	f = T.font(T.FONT_NARROW, 24)
	l, t, r, b = f.getbbox(txt)
	d.text((s / 2 - (r - l) / 2 - l, s - 52), txt, font=f, fill=(240, 210, 120, 255))
	add("patch", im, 905, 0.12)
	# ship name plate
	w, h = 640, 128
	im, d = plate(w, h, (40, 44, 50, 255), border=(200, 170, 90, 255), bw=4, radius=6)
	text(d, (20, 10, w - 20, 80), "КОСМИЧЕСКИЙ КОРАБЛЬ «ГАЛИЛЕЙ»", (230, 200, 120, 255), T.FONT_SIGN, 0.92, 0.6)
	text(d, (20, 78, w - 20, 118), "КК-11  ·  ЗАВОД № 17  ·  2011", (200, 190, 160, 255), T.FONT_NARROW, 0.8, 0.8)
	add("nameplate", im, 906, 0.2)


# --------------------------------------------------------------------------- trims
def build_trims() -> None:
	w = SIZE
	# hazard stripes (period 128 px), worn
	h = 96
	im, d = new(w, h, YELLOW)
	period = 128
	for k in range(-2, w // period + 3):
		x = k * period
		d.polygon([(x, 0), (x + period / 2, 0), (x + period / 2 + h, h), (x + h, h)], fill=BLACK)
	a = np.asarray(im).astype(np.float32) / 255.0
	n = T.fbm((h, w), 1001, beta=1.6, low_cut=6)
	chip = T.smoothstep(0.72, 0.8, n)
	metal = np.array([0.42, 0.42, 0.44, 1.0], np.float32)
	a = a * (1 - chip[..., None]) + metal * chip[..., None]
	g = T.fbm((h, w), 1002, beta=2.0)
	a[..., :3] *= (0.85 + 0.15 * g)[..., None]
	trims["trim_hazard"] = Image.fromarray(T.to_u8(a), "RGBA")
	# red/white stripes
	h = 48
	im, d = new(w, h, WHITE)
	period = 128
	for k in range(-2, w // period + 3):
		x = k * period
		d.polygon([(x, 0), (x + period / 2, 0), (x + period / 2 + h, h), (x + h, h)], fill=RED)
	trims["trim_redwhite"] = wear(im, 1003, 0.25)
	# floor guidance chevrons (green on dark)
	h = 48
	im, d = new(w, h, (26, 28, 30, 255))
	period = 128
	for k in range(w // period):
		x = k * period + 30
		d.polygon([(x, 8), (x + 30, 8), (x + 58, h / 2), (x + 30, h - 8), (x, h - 8), (x + 28, h / 2)], fill=(60, 220, 120, 255))
	trims["trim_chevron"] = wear(im, 1004, 0.2)
	# deck text band
	h = 48
	im, d = new(w, h, (52, 58, 62, 255))
	f = T.font(T.FONT_NARROW, 34)
	label = "ПАЛУБА 2  ·  ЖИЛОЙ МОДУЛЬ  ·  "
	x = 0
	l, t, r, b = f.getbbox(label)
	tw = r - l
	reps = max(1, round(w / tw))
	step = w / reps
	for k in range(reps):
		d.text((k * step - l + 8, h / 2 - (b - t) / 2 - t), label, font=f, fill=(225, 220, 200, 255))
	trims["trim_deckband"] = wear(im, 1005, 0.2)
	# pipe bands (tile along U = around the pipe)
	for name, bg, fg, s in (("trim_pipe_o2", BLUE, WHITE, "КИСЛОРОД  ▶  "), ("trim_pipe_water", GREEN, WHITE, "ВОДА  ▶  "),
			("trim_pipe_n2", (90, 90, 96, 255), YELLOW, "АЗОТ  ▶  "), ("trim_pipe_cool", (40, 150, 170, 255), WHITE, "ОХЛАЖДЕНИЕ  ▶  ")):
		h = 48
		im, d = new(w, h, bg)
		f = T.font(T.FONT_SIGN, 36)
		l, t, r, b = f.getbbox(s)
		tw = r - l
		reps = max(1, round(w / tw))
		step = w / reps
		for k in range(reps):
			d.text((k * step - l, h / 2 - (b - t) / 2 - t), s, font=f, fill=fg)
		trims[name] = wear(im, 1010 + len(trims), 0.15)


# --------------------------------------------------------------------------- packing
def pack() -> None:
	atlas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
	meta: dict[str, dict] = {}
	y = 0
	pad = 8
	for name, im in trims.items():
		atlas.paste(im, (0, y))
		meta[name] = {"uv": [0.0, (y + 2) / SIZE, 1.0, (y + im.height - 2) / SIZE], "px": [SIZE, im.height], "trim": True}
		y += im.height + pad
	# skyline bottom-left packing, largest area first
	items = sorted(regions.items(), key=lambda kv: (-kv[1].height * kv[1].width, kv[0]))
	sky = [[0, y, SIZE]]  # segments [x, y, width]
	used = y
	for name, im in items:
		w, h = im.size
		W = w + pad
		H = h + pad
		best = None
		for i in range(len(sky)):
			x0 = sky[i][0]
			if x0 + W > SIZE + pad:
				break
			# max y over the segments spanned
			top = 0
			span = 0
			j = i
			while span < W and j < len(sky):
				top = max(top, sky[j][1])
				span += sky[j][2]
				j += 1
			if span < W:
				continue
			if top + H > SIZE + pad:
				continue
			if best is None or top < best[1] or (top == best[1] and x0 < best[0]):
				best = (x0, top, i)
		if best is None:
			raise RuntimeError("atlas overflow at %s" % name)
		x, ty, i = best
		atlas.paste(im, (x, ty))
		meta[name] = {"uv": [(x + 1.5) / SIZE, (ty + 1.5) / SIZE, (x + w - 1.5) / SIZE, (ty + h - 1.5) / SIZE], "px": [w, h]}
		used = max(used, ty + h)
		# update skyline
		new_seg = [x, ty + H, W]
		out = []
		for seg in sky:
			sx, sy, sw = seg
			ex = sx + sw
			if ex <= x or sx >= x + W:
				out.append(seg)
				continue
			if sx < x:
				out.append([sx, sy, x - sx])
			if ex > x + W:
				out.append([x + W, sy, ex - (x + W)])
		out.append(new_seg)
		out.sort(key=lambda s: s[0])
		merged = []
		for seg in out:
			if merged and merged[-1][1] == seg[1] and merged[-1][0] + merged[-1][2] == seg[0]:
				merged[-1][2] += seg[2]
			else:
				merged.append(seg)
		sky = merged
	print("signs atlas used height: %d / %d" % (used, SIZE))
	# Transparent-texel colour bleeding is handled by Godot (process/fix_alpha_border).
	out = os.path.join(OUT, "signs_atlas.png")
	T.save_image(out, atlas)
	T.write_import(out, high_quality=True)
	with open(os.path.join(OUT, "signs_atlas.json"), "w", encoding="utf-8") as f:
		json.dump({"size": SIZE, "regions": meta}, f, ensure_ascii=False, indent=1, sort_keys=True)


def run() -> None:
	build_trims()
	build_room_signs()
	build_dir_signs()
	build_warnings()
	build_labels()
	build_crate_labels()
	build_stencils()
	build_gauges()
	build_keyboard()
	build_posters()
	pack()


if __name__ == "__main__":
	run()
