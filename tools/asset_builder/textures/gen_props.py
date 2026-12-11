"""Props atlas (2048x1024): food packaging prints, food contents, blaster decals.

Outputs props_atlas_albedo.png (RGBA, alpha used by decals), props_atlas_orm.png
(AO, roughness, metallic: foil/aluminium = metallic) and props_atlas_normal.png
(crinkled foil, food surfaces, knurled grip). Rects -> props_atlas.json.
"""
from __future__ import annotations

import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import texlib as T

OUT = os.path.join(T.ROOT, "assets", "textures", "props")
AW, AH = 2048, 1024
SS = 2

RED = (196, 30, 34, 255)
DRED = (130, 18, 22, 255)
WHITE = (246, 244, 238, 255)
NAVY = (22, 34, 72, 255)
GOLD = (232, 178, 60, 255)
GREEN = (40, 140, 60, 255)
BLACK = (24, 24, 24, 255)


class Region:
	"""Albedo (RGBA) + roughness + metallic + height layers for one atlas rect."""

	def __init__(self, w: int, h: int, base=(200, 200, 200, 255), rough: float = 0.5, metal: float = 0.0) -> None:
		self.w, self.h = w, h
		self.img = Image.new("RGBA", (w * SS, h * SS), base)
		self.d = ImageDraw.Draw(self.img)
		self.rough = np.full((h, w), rough, np.float32)
		self.metal = np.full((h, w), metal, np.float32)
		self.height = np.full((h, w), 0.5, np.float32)
		# ink mask drawn at SS (ink = non metallic print)
		self.ink = Image.new("L", (w * SS, h * SS), 0)
		self.di = ImageDraw.Draw(self.ink)

	def rect(self, box, fill, ink: bool = True, radius: int = 0) -> None:
		b = [v * SS for v in box]
		if radius:
			self.d.rounded_rectangle(b, radius=radius * SS, fill=fill)
			if ink:
				self.di.rounded_rectangle(b, radius=radius * SS, fill=255)
		else:
			self.d.rectangle(b, fill=fill)
			if ink:
				self.di.rectangle(b, fill=255)

	def ellipse(self, box, fill, ink: bool = True) -> None:
		b = [v * SS for v in box]
		self.d.ellipse(b, fill=fill)
		if ink:
			self.di.ellipse(b, fill=255)

	def polygon(self, pts, fill, ink: bool = True) -> None:
		p = [(x * SS, y * SS) for (x, y) in pts]
		self.d.polygon(p, fill=fill)
		if ink:
			self.di.polygon(p, fill=255)

	def text(self, xy, s: str, size: int, fnt=T.FONT_SIGN, fill=BLACK, anchor="la", ink: bool = True) -> None:
		f = T.font(fnt, int(size * SS))
		self.d.text((xy[0] * SS, xy[1] * SS), s, font=f, fill=fill, anchor=anchor)
		if ink:
			self.di.text((xy[0] * SS, xy[1] * SS), s, font=f, fill=255, anchor=anchor)

	def fit_text(self, box, s: str, fnt=T.FONT_SIGN, fill=BLACK, max_h: float = 0.8, ink: bool = True) -> None:
		x0, y0, x1, y1 = box
		f = T.fit_font(fnt, s, int((x1 - x0) * SS), int((y1 - y0) * max_h * SS), 300)
		self.d.text(((x0 + x1) / 2 * SS, (y0 + y1) / 2 * SS), s, font=f, fill=fill, anchor="mm")
		if ink:
			self.di.text(((x0 + x1) / 2 * SS, (y0 + y1) / 2 * SS), s, font=f, fill=255, anchor="mm")

	def finish(self, ink_rough: float, ink_metal: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
		img = self.img.resize((self.w, self.h), Image.LANCZOS)
		ink = np.asarray(self.ink.resize((self.w, self.h), Image.LANCZOS), np.float32) / 255.0
		self.rough = self.rough * (1 - ink) + ink_rough * ink
		self.metal = self.metal * (1 - ink) + ink_metal * ink
		alb = np.asarray(img, np.float32) / 255.0
		orm = np.stack([T.cavity_from_height(self.height, 2.0, 6.0), np.clip(self.rough, 0.04, 1), np.clip(self.metal, 0, 1)], -1)
		return alb, orm


regions: dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]] = {}


def add(name: str, r: Region, ink_rough: float, ink_metal: float = 0.0, normal_strength: float = 6.0) -> None:
	alb, orm = r.finish(ink_rough, ink_metal)
	nrm = T.height_to_normal(r.height, normal_strength, wrap=False)
	regions[name] = (alb, orm, nrm)


def crinkle(w: int, h: int, seed: int, amount: float = 1.0) -> np.ndarray:
	"""Crumpled foil height: sharp creases from abs() of noise."""
	a = T.fbm((h, w), seed, beta=2.2)
	b = T.fbm((h, w), seed + 1, beta=1.8)
	c = 1.0 - np.abs(a - 0.5) * 2.0
	d = 1.0 - np.abs(b - 0.5) * 2.0
	return (0.5 + amount * 0.25 * (c ** 3 + 0.6 * d ** 4 - 0.5)).astype(np.float32)


# --------------------------------------------------------------------------- food prints
def tube_label() -> None:
	w, h = 512, 256
	r = Region(w, h, (196, 198, 200, 255), rough=0.32, metal=1.0)
	r.height = 0.5 + 0.06 * (T.fbm((h, w), 2001, beta=2.6) - 0.5) + 0.02 * crinkle(w, h, 2002, 0.6)
	r.rect((0, 0, w, 26), RED)
	r.rect((0, h - 34, w, h - 20), RED)
	for k in range(6):
		r.text((40 + k * 90, 13), "ПИЩА КОСМОНАВТОВ", 10, T.FONT_NARROW, WHITE, "mm")
	# front panel centred at u = 0.5
	r.rect((128, 34, 384, 214), WHITE, radius=6)
	r.rect((128, 34, 384, 60), DRED, radius=6)
	r.text((256, 47), "НИИ ПИТАНИЯ · ГОСТ 2011", 11, T.FONT_NARROW, WHITE, "mm")
	r.fit_text((140, 62, 372, 118), "БОРЩ", T.FONT_SIGN, RED, 0.95)
	r.text((256, 126), "С МЯСОМ И СМЕТАНОЙ", 13, T.FONT_NARROW, BLACK, "mm")
	# bowl illustration
	r.ellipse((206, 138, 306, 176), (235, 235, 230, 255))
	r.ellipse((214, 142, 298, 166), (170, 28, 40, 255))
	r.ellipse((240, 146, 262, 156), (245, 245, 240, 255))
	r.polygon([(206, 157), (306, 157), (290, 186), (222, 186)], (235, 235, 230, 255))
	r.text((256, 200), "МАССА НЕТТО 165 г", 12, T.FONT_NARROW, BLACK, "mm")
	# back: composition
	comp = ["СОСТАВ: СВЁКЛА, КАПУСТА,", "КАРТОФЕЛЬ, МОРКОВЬ, ГОВЯДИНА,", "ЛУК, ТОМАТНАЯ ПАСТА, СМЕТАНА,", "СОЛЬ, ЛАВРОВЫЙ ЛИСТ.",
		"ГОДЕН ДО: 05.2012", "ХРАНИТЬ ПРИ t ДО +25 °C"]
	for i, s in enumerate(comp):
		r.text((404, 44 + i * 18), s, 9.5, T.FONT_NARROW, BLACK)
		r.text((8, 44 + i * 18), s, 9.5, T.FONT_NARROW, BLACK)
	add("tube_label", r, 0.42, 0.0, 5.0)


def ration_lid() -> None:
	w, h = 512, 384
	r = Region(w, h, (214, 216, 220, 255), rough=0.28, metal=0.85)
	r.height = 0.5 + 0.04 * (T.fbm((h, w), 2101, beta=2.4) - 0.5)
	r.rect((16, 16, w - 16, h - 16), WHITE, radius=10)
	r.rect((16, 16, w - 16, 92), NAVY, radius=10)
	r.fit_text((30, 20, w - 30, 74), "РАЦИОН №3", T.FONT_SIGN, WHITE, 0.95)
	r.text((w / 2, 82), "ОБЕД  ·  ДЕНЬ ПОЛЁТА 214", 13, T.FONT_NARROW, GOLD, "mm")
	items = ["1.  КАША ГРЕЧНЕВАЯ С ГОВЯДИНОЙ", "2.  КОТЛЕТА ПАРОВАЯ", "3.  ХЛЕБ РЖАНОЙ"]
	for i, s in enumerate(items):
		r.text((40, 112 + i * 30), s, 17, T.FONT_NARROW, BLACK)
	r.rect((40, 212, w - 40, 214), (150, 150, 150, 255))
	r.text((40, 226), "ЭНЕРГЕТИЧЕСКАЯ ЦЕННОСТЬ: 780 ККАЛ", 14, T.FONT_NARROW, BLACK)
	r.text((40, 250), "БЕЛКИ 42 г · ЖИРЫ 28 г · УГЛЕВОДЫ 88 г", 13, T.FONT_NARROW, (60, 60, 60, 255))
	r.text((40, 278), "ГОДЕН ДО: 12.2012", 14, T.FONT_NARROW, RED)
	r.rect((w - 170, 270, w - 32, 346), (240, 186, 24, 255), radius=6)
	r.text((w - 101, 296), "ВСКРЫВАТЬ", 15, T.FONT_SIGN, BLACK, "mm")
	r.text((w - 101, 322), "ЗДЕСЬ ▶", 15, T.FONT_SIGN, BLACK, "mm")
	r.ellipse((40, 296, 92, 348), NAVY)
	r.text((66, 322), "№3", 16, T.FONT_SIGN, WHITE, "mm")
	add("ration_lid", r, 0.45, 0.0, 3.0)


def bar_front() -> None:
	w, h = 512, 192
	r = Region(w, h, (190, 192, 196, 255), rough=0.25, metal=1.0)
	r.height = crinkle(w, h, 2201, 1.0)
	r.rect((40, 0, w - 40, h), NAVY)
	for k in range(30):
		rr = T.rng(2202 + k)
		x, y = rr.uniform(50, w - 50), rr.uniform(8, h - 8)
		s = rr.uniform(1, 2.5)
		r.ellipse((x - s, y - s, x + s, y + s), (240, 230, 200, 255))
	r.polygon([(40, h), (40, 120), (w - 40, 60), (w - 40, h)], (34, 52, 110, 255))
	r.fit_text((60, 14, w - 60, 88), "КОСМОС", T.FONT_SIGN, GOLD, 0.95)
	r.text((w / 2, 104), "ЭНЕРГЕТИЧЕСКИЙ БАТОНЧИК", 17, T.FONT_NARROW, WHITE, "mm")
	r.rect((150, 120, w - 150, 150), (120, 60, 30, 255), radius=4)
	r.text((w / 2, 135), "ШОКОЛАДНЫЙ С ОРЕХАМИ", 14, T.FONT_NARROW, (250, 230, 200, 255), "mm")
	r.text((w / 2, 170), "50 г · 260 ККАЛ", 13, T.FONT_NARROW, (200, 200, 220, 255), "mm")
	# rocket icon
	r.polygon([(90, 150), (100, 120), (110, 150)], RED)
	r.rect((96, 150, 104, 160), (250, 160, 40, 255))
	add("bar_front", r, 0.4, 0.15, 7.0)


def bar_back() -> None:
	w, h = 512, 192
	r = Region(w, h, (190, 192, 196, 255), rough=0.25, metal=1.0)
	r.height = crinkle(w, h, 2301, 1.0)
	r.rect((40, 0, w - 40, h), (236, 234, 226, 255))
	r.text((60, 14), "ПИЩЕВАЯ ЦЕННОСТЬ НА 100 г:", 14, T.FONT_NARROW, BLACK)
	rows = ["БЕЛКИ ........ 9 г", "ЖИРЫ ........ 22 г", "УГЛЕВОДЫ .... 58 г", "ККАЛ ........ 520"]
	for i, s in enumerate(rows):
		r.text((60, 40 + i * 22), s, 13, T.FONT_MONO, BLACK)
	r.text((300, 40), "ИЗГОТОВИТЕЛЬ:", 12, T.FONT_NARROW, BLACK)
	r.text((300, 58), "КОНДИТЕРСКАЯ ФАБРИКА", 12, T.FONT_NARROW, BLACK)
	r.text((300, 76), "«КРАСНЫЙ ОКТЯБРЬ»", 12, T.FONT_NARROW, BLACK)
	r.text((300, 108), "ГОДЕН ДО 03.2013", 13, T.FONT_NARROW, RED)
	rr = T.rng(2302)
	x = 300
	while x < 440:
		bw = int(rr.integers(1, 4))
		r.rect((x, 130, x + bw, 168), BLACK)
		x += bw + int(rr.integers(1, 4))
	add("bar_back", r, 0.45, 0.0, 7.0)


def juice_front() -> None:
	w, h = 384, 448
	r = Region(w, h, (200, 202, 206, 255), rough=0.3, metal=0.9)
	r.height = 0.5 + 0.1 * (crinkle(w, h, 2401, 0.6) - 0.5)
	r.rect((14, 40, w - 14, h - 20), WHITE)
	r.rect((14, h - 150, w - 14, h - 20), GREEN)
	r.polygon([(14, h - 150), (w - 14, h - 190), (w - 14, h - 150)], GREEN)
	# apple
	cx, cy = w / 2, 250
	r.ellipse((cx - 70, cy - 60, cx + 4, cy + 62), (200, 30, 30, 255))
	r.ellipse((cx - 8, cy - 60, cx + 66, cy + 62), (214, 40, 36, 255))
	r.ellipse((cx - 40, cy - 40, cx - 14, cy - 10), (250, 150, 150, 255))
	r.rect((cx - 3, cy - 86, cx + 4, cy - 52), (90, 60, 30, 255))
	r.polygon([(cx + 4, cy - 76), (cx + 46, cy - 98), (cx + 30, cy - 66)], (60, 160, 50, 255))
	r.fit_text((30, 56, w - 30, 120), "СОК", T.FONT_SIGN, GREEN, 0.95)
	r.fit_text((30, 116, w - 30, 160), "ЯБЛОЧНЫЙ", T.FONT_SIGN, RED, 0.95)
	r.text((w / 2, h - 96), "ОСВЕТЛЁННЫЙ · С ВИТАМИНОМ С", 13, T.FONT_NARROW, WHITE, "mm")
	r.fit_text((40, h - 80, w - 40, h - 30), "0,33 л", T.FONT_SIGN, WHITE, 0.9)
	r.text((w / 2, 22), "ДЛЯ ПИТАНИЯ В НЕВЕСОМОСТИ", 11, T.FONT_NARROW, (60, 60, 60, 255), "mm")
	add("juice_front", r, 0.4, 0.0, 4.0)


def juice_back() -> None:
	w, h = 384, 448
	r = Region(w, h, (200, 202, 206, 255), rough=0.3, metal=0.9)
	r.height = 0.5 + 0.1 * (crinkle(w, h, 2501, 0.6) - 0.5)
	r.rect((14, 40, w - 14, h - 20), WHITE)
	r.rect((14, h - 60, w - 14, h - 20), GREEN)
	lines = ["СОСТАВ: СОК ЯБЛОЧНЫЙ", "ВОССТАНОВЛЕННЫЙ, САХАР,", "ВИТАМИН С.", "",
		"ПИЩЕВАЯ ЦЕННОСТЬ НА 100 мл:", "УГЛЕВОДЫ — 11 г", "ЭНЕРГ. ЦЕННОСТЬ — 46 ККАЛ", "",
		"ВСТАВИТЬ ТРУБОЧКУ В КЛАПАН,", "ПИТЬ МЕДЛЕННО.", "", "ГОДЕН ДО: 08.2012"]
	for i, s in enumerate(lines):
		r.text((30, 60 + i * 24), s, 14, T.FONT_NARROW, RED if "ГОДЕН" in s else BLACK)
	add("juice_back", r, 0.4, 0.0, 4.0)


def food_surface(name: str, seed: int, kind: str) -> None:
	w = h = 256
	r = Region(w, h, (120, 80, 50, 255), rough=0.6, metal=0.0)
	alb = np.zeros((h, w, 3), np.float32)
	if kind == "choco":
		base = np.array([0.30, 0.17, 0.09], np.float32)
		hgt = 0.5 + 0.1 * (T.fbm(w, seed, beta=2.4) - 0.5)
		rr = T.rng(seed)
		for _ in range(60):
			x, y = rr.uniform(0, w), rr.uniform(0, h)
			s = rr.uniform(5, 12)
			T.stamp_wrap(hgt, T.dome(s, 0.8) * 0.35, x, y, "max")
		nut = T.smoothstep(0.55, 0.65, hgt)
		alb = base[None, None, :] * (0.85 + 0.3 * T.fbm(w, seed + 1, beta=1.5)[..., None])
		alb = alb * (1 - nut[..., None]) + np.array([0.62, 0.44, 0.26]) * nut[..., None] * (0.8 + 0.4 * T.fbm(w, seed + 2, beta=1.0)[..., None])
		rough = 0.45 + 0.25 * nut
	elif kind == "kasha":
		hgt = np.full((h, w), 0.3, np.float32)
		rr = T.rng(seed)
		col = np.zeros((h, w, 3), np.float32) + np.array([0.28, 0.17, 0.10])
		for _ in range(700):
			x, y = rr.uniform(0, w), rr.uniform(0, h)
			s = rr.uniform(4, 7)
			g = T.dome(s, 0.7)
			T.stamp_wrap(hgt, 0.3 + 0.7 * g, x, y, "max")
		alb = col * (0.7 + 0.6 * hgt[..., None]) * (0.85 + 0.3 * T.fbm(w, seed + 3, beta=1.2)[..., None])
		meat = T.smoothstep(0.62, 0.75, T.fbm(w, seed + 4, beta=2.6))
		alb = alb * (1 - meat[..., None]) + np.array([0.42, 0.24, 0.16]) * meat[..., None]
		rough = 0.55 - 0.2 * hgt
	elif kind == "cutlet":
		n = T.fbm(w, seed, beta=1.8)
		hgt = 0.5 + 0.25 * (n - 0.5) + 0.1 * (T.fbm(w, seed + 1, beta=0.9, low_cut=30) - 0.5)
		alb = np.array([0.36, 0.20, 0.11]) * (0.7 + 0.6 * n[..., None])
		crust = T.smoothstep(0.6, 0.8, T.fbm(w, seed + 2, beta=2.0))
		alb = alb * (1 - 0.4 * crust[..., None])
		rough = 0.5 + 0.2 * n
	else:  # bread
		cells, ids = T.voronoi_cells(w, 220, seed)
		holes = T.smoothstep(5.0, 1.0, cells) * 0.0 + T.smoothstep(1.5, 4.5, cells)
		hgt = 0.35 + 0.5 * holes + 0.05 * T.fbm(w, seed + 1, beta=1.0, low_cut=20)
		alb = np.array([0.38, 0.26, 0.17]) * (0.6 + 0.5 * hgt[..., None])
		rough = np.full((h, w), 0.85, np.float32)
	r.height = np.clip(hgt, 0, 1).astype(np.float32)
	r.rough = np.clip(rough, 0.05, 1).astype(np.float32)
	img = Image.fromarray(T.to_u8(np.concatenate([np.clip(alb, 0, 1), np.ones((h, w, 1))], -1)), "RGBA")
	r.img = img.resize((w * SS, h * SS), Image.NEAREST)
	r.d = ImageDraw.Draw(r.img)
	add(name, r, 0.5, 0.0, 6.0)


# --------------------------------------------------------------------------- blaster
def blaster_decals() -> None:
	"""Paint/stencil decals (alpha) for the blaster: rows of labels."""
	items = [
		("dec_model", "Б-11", (238, 236, 228, 255), T.FONT_SIGN, (192, 64)),
		("dec_serial", "№ 0427", (238, 236, 228, 255), T.FONT_MONO, (192, 48)),
		("dec_fire", "ОГОНЬ", (230, 60, 40, 255), T.FONT_SIGN, (160, 48)),
		("dec_safe", "ПРЕДОХР.", (238, 236, 228, 255), T.FONT_SIGN, (192, 48)),
		("dec_charge", "РАЗРЯД ▶", (250, 200, 40, 255), T.FONT_SIGN, (192, 48)),
		("dec_cell", "ЭЯ-7", (250, 200, 40, 255), T.FONT_SIGN, (128, 48)),
		("dec_maker", "КБ «ЗВЕЗДА» · 2011", (200, 200, 196, 255), T.FONT_NARROW, (256, 40)),
		("dec_galileo", "ГАЛИЛЕЙ", (238, 236, 228, 255), T.FONT_SIGN, (192, 48)),
	]
	for name, s, col, fnt, (w, h) in items:
		r = Region(w, h, (0, 0, 0, 0), rough=0.5, metal=0.0)
		r.fit_text((4, 2, w - 4, h - 2), s, fnt, col, 0.86)
		add(name, r, 0.5, 0.0, 1.0)
	# hazard triangle
	w = 96
	r = Region(w, w, (0, 0, 0, 0), rough=0.5)
	r.polygon([(w / 2, 6), (w - 6, w - 10), (6, w - 10)], (250, 200, 40, 255))
	r.polygon([(w / 2, 22), (w - 20, w - 18), (20, w - 18)], BLACK)
	r.polygon([(w / 2, 30), (w - 28, w - 22), (28, w - 22)], (250, 200, 40, 255))
	r.rect((w / 2 - 4, 44, w / 2 + 4, 66), BLACK)
	r.rect((w / 2 - 4, 70, w / 2 + 4, 78), BLACK)
	add("dec_warn", r, 0.5)
	# charge scale ticks
	w, h = 256, 48
	r = Region(w, h, (0, 0, 0, 0), rough=0.5)
	for k in range(10):
		r.rect((8 + k * 24, 8 if k % 5 == 0 else 18, 20 + k * 24, h - 8), (238, 236, 228, 255))
	add("dec_scale", r, 0.5)


def grip() -> None:
	"""Knurled rubber grip (diamond pattern)."""
	w = h = 256
	r = Region(w, h, (40, 40, 42, 255), rough=0.75, metal=0.0)
	yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
	p = 18.0
	u = np.abs(((xx + yy) / p) % 1.0 - 0.5) * 2
	v = np.abs(((xx - yy) / p) % 1.0 - 0.5) * 2
	hgt = np.minimum(u, v)
	hgt = T.smoothstep(0.1, 0.6, hgt)
	r.height = (0.3 + 0.5 * hgt + 0.04 * T.fbm(w, 2601, beta=1.0, low_cut=30)).astype(np.float32)
	g = (0.13 + 0.05 * hgt + 0.03 * T.fbm(w, 2602, beta=2.0))
	img = np.stack([g, g, g * 1.04, np.ones_like(g)], -1)
	r.img = Image.fromarray(T.to_u8(img), "RGBA").resize((w * SS, h * SS), Image.NEAREST)
	r.d = ImageDraw.Draw(r.img)
	r.rough = (0.8 - 0.2 * hgt).astype(np.float32)
	add("grip", r, 0.75, 0.0, 9.0)


def cell_label() -> None:
	w, h = 256, 96
	r = Region(w, h, (30, 30, 34, 255), rough=0.5, metal=0.0)
	r.rect((0, 0, w, 22), (250, 200, 40, 255))
	r.text((w / 2, 11), "ЭНЕРГОЯЧЕЙКА ЭЯ-7", 13, T.FONT_SIGN, BLACK, "mm")
	r.text((10, 40), "12 кДж · 24 ИМП.", 14, T.FONT_NARROW, (230, 230, 220, 255))
	r.text((10, 64), "НЕ ВСКРЫВАТЬ! НЕ НАГРЕВАТЬ!", 12, T.FONT_NARROW, (230, 80, 60, 255))
	add("cell_label", r, 0.5)


def run() -> None:
	tube_label()
	ration_lid()
	bar_front()
	bar_back()
	juice_front()
	juice_back()
	food_surface("food_choco", 2700, "choco")
	food_surface("food_kasha", 2710, "kasha")
	food_surface("food_cutlet", 2720, "cutlet")
	food_surface("food_bread", 2730, "bread")
	blaster_decals()
	grip()
	cell_label()
	sizes = {k: (v[0].shape[1], v[0].shape[0]) for k, v in regions.items()}
	pos = T.pack_skyline(sizes, AW, AH, pad=8)
	alb = np.zeros((AH, AW, 4), np.float32)
	orm = np.zeros((AH, AW, 3), np.float32)
	orm[..., 0] = 1.0
	orm[..., 1] = 0.5
	nrm = np.zeros((AH, AW, 3), np.float32)
	nrm[..., :] = (0.5, 0.5, 1.0)
	meta = {"size": [AW, AH], "regions": {}}
	for k, (a, o, n) in regions.items():
		x, y = pos[k]
		h, w = a.shape[:2]
		alb[y:y + h, x:x + w] = a
		orm[y:y + h, x:x + w] = o
		nrm[y:y + h, x:x + w] = n
		meta["regions"][k] = [(x + 0.5) / AW, (y + 0.5) / AH, (x + w - 0.5) / AW, (y + h - 0.5) / AH]
	pa = os.path.join(OUT, "props_atlas_albedo.png")
	po = os.path.join(OUT, "props_atlas_orm.png")
	pn = os.path.join(OUT, "props_atlas_normal.png")
	T.save_png(pa, alb)
	T.save_png(po, orm)
	T.save_png(pn, nrm)
	T.write_import(pa, high_quality=True)
	T.write_import(po)
	T.write_import(pn, normal=True)
	with open(os.path.join(OUT, "props_atlas.json"), "w", encoding="utf-8") as f:
		json.dump(meta, f, ensure_ascii=False, indent=1, sort_keys=True)


if __name__ == "__main__":
	run()
