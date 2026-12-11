"""Screen content atlas (2048x1024) for animated emissive screens.

Each 512x320 slot is drawn as three monochrome masks packed into RGB:
  R = primary text / lines, G = dim grid / frames, B = accent graphics.
The screen shaders colourise the channels and add the dynamic parts (radar
sweep, progress bars, live numbers via the digit strip, scanlines, flicker).
Slot rects + word rows + digit strip are written to screens_atlas.json.
"""
from __future__ import annotations

import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw

import texlib as T

OUT = os.path.join(T.ROOT, "assets", "textures", "props")
W, H = 2048, 1024
SW, SH = 512, 320
SS = 2  # supersampling

SLOTS = ["nav", "scanner", "airlock", "data1",
	"data2", "schematic", "power", "comms",
	"words_a", "words_b", "life", "boot"]
WORDS = ["ОЖИДАНИЕ", "АКТИВНО", "ВЫПОЛНЯЕТСЯ", "ГОТОВО", "АВАРИЯ",
	"ОШИБКА", "СБОЙ ПИТАНИЯ", "КАЛИБРОВКА", "ПРОВЕРКА", "НОРМА"]
DIGITS = "0123456789.-:% +"


class Slot:
	def __init__(self) -> None:
		self.w = SW * SS
		self.h = SH * SS
		self.ch = [Image.new("L", (self.w, self.h), 0) for _ in range(3)]
		self.d = [ImageDraw.Draw(c) for c in self.ch]

	def text(self, c: int, xy, s: str, size: int, fnt=T.FONT_MONO, fill=255, anchor="la") -> None:
		f = T.font(fnt, size * SS)
		self.d[c].text((xy[0] * SS, xy[1] * SS), s, font=f, fill=fill, anchor=anchor)

	def line(self, c: int, pts, width: float = 1.0, fill=255) -> None:
		self.d[c].line([(x * SS, y * SS) for (x, y) in pts], fill=fill, width=max(1, int(width * SS)))

	def rect(self, c: int, box, outline=255, width: float = 1.0, fill=None) -> None:
		x0, y0, x1, y1 = box
		self.d[c].rectangle([x0 * SS, y0 * SS, x1 * SS, y1 * SS], outline=outline, width=max(1, int(width * SS)), fill=fill)

	def ellipse(self, c: int, box, outline=255, width: float = 1.0, fill=None) -> None:
		x0, y0, x1, y1 = box
		self.d[c].ellipse([x0 * SS, y0 * SS, x1 * SS, y1 * SS], outline=outline, width=max(1, int(width * SS)), fill=fill)

	def arc(self, c: int, box, a0, a1, width=1.0, fill=255) -> None:
		x0, y0, x1, y1 = box
		self.d[c].arc([x0 * SS, y0 * SS, x1 * SS, y1 * SS], a0, a1, fill=fill, width=max(1, int(width * SS)))

	def grid(self, c: int, box, step: int, fill=90) -> None:
		x0, y0, x1, y1 = box
		x = x0
		while x <= x1:
			self.line(c, [(x, y0), (x, y1)], 1, fill)
			x += step
		y = y0
		while y <= y1:
			self.line(c, [(x0, y), (x1, y)], 1, fill)
			y += step

	def frame(self, title: str) -> None:
		self.rect(1, (3, 3, SW - 4, SH - 4), 160, 2)
		self.rect(0, (3, 3, SW - 4, 30), None, 1, fill=255)
		f = T.font(T.FONT_SIGN, 17 * SS)
		self.d[0].text((12 * SS, 16 * SS), title, font=f, fill=0, anchor="lm")
		self.text(0, (SW - 12, 16), "ГАЛИЛЕЙ", 12, T.FONT_NARROW, 0, "rm")

	def image(self) -> Image.Image:
		im = Image.merge("RGB", [c.resize((SW, SH), Image.LANCZOS) for c in self.ch])
		return im


def slot_nav() -> Slot:
	s = Slot()
	s.frame("НАВИГАЦИЯ · КУРС: ЮПИТЕР")
	# orbit schematic
	cx, cy = 150, 180
	s.grid(1, (14, 40, 300, 300), 24, 50)
	s.ellipse(2, (cx - 8, cy - 8, cx + 8, cy + 8), fill=255)  # sun
	for r, lab in ((34, "З"), (52, "М"), (122, "Ю")):
		s.ellipse(1, (cx - r, cy - r, cx + r, cy + r), 140, 1)
	# planet markers
	s.ellipse(0, (cx + 24 - 4, cy - 24 - 4, cx + 24 + 4, cy - 24 + 4), fill=255)
	s.text(0, (cx + 30, cy - 36), "ЗЕМЛЯ", 11, T.FONT_NARROW)
	jx, jy = cx - 86, cy - 86
	s.ellipse(0, (jx - 9, jy - 9, jx + 9, jy + 9), fill=255)
	s.text(0, (jx + 12, jy - 22), "ЮПИТЕР", 12, T.FONT_NARROW)
	# transfer trajectory (dashed, accent channel)
	pts = []
	for k in range(41):
		t = k / 40
		a = math.radians(-45 - 180 * t)
		r = 34 + (122 - 34) * (0.5 - 0.5 * math.cos(math.pi * t))
		pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
	for k in range(0, 40, 2):
		s.line(2, [pts[k], pts[k + 1]], 2, 255)
	# data column
	rows = [("ДИСТАНЦИЯ", "млн км"), ("СКОРОСТЬ", "км/с"), ("ДО ПРИБЫТИЯ", "сут"), ("ТЯГА", "%"), ("ТОПЛИВО", "%")]
	for i, (lab, unit) in enumerate(rows):
		y = 50 + i * 48
		s.text(0, (318, y), lab, 13, T.FONT_NARROW)
		s.rect(1, (316, y + 18, 500, y + 42), 120, 1)
		s.text(1, (496, y + 30), unit, 11, T.FONT_NARROW, 200, "rm")
	s.text(1, (14, 300), "АВТОПИЛОТ: ВКЛ   ОРИЕНТАЦИЯ: НОРМА   СВЯЗЬ С ЦУП: УСТОЙЧИВАЯ", 11, T.FONT_NARROW, 220)
	return s


def slot_scanner() -> Slot:
	s = Slot()
	s.frame("СКАНЕР ДАЛЬНЕГО ОБНАРУЖЕНИЯ")
	cx, cy, R = 170, 178, 128
	for k in (1, 2, 3, 4):
		r = R * k / 4
		s.ellipse(1, (cx - r, cy - r, cx + r, cy + r), 150, 1)
	s.line(1, [(cx - R, cy), (cx + R, cy)], 1, 120)
	s.line(1, [(cx, cy - R), (cx, cy + R)], 1, 120)
	for k in range(36):
		a = math.radians(k * 10)
		r0 = R
		r1 = R - (10 if k % 3 == 0 else 5)
		s.line(0, [(cx + math.cos(a) * r0, cy + math.sin(a) * r0), (cx + math.cos(a) * r1, cy + math.sin(a) * r1)], 1.5, 255)
	s.text(0, (cx + 4, cy - R + 4), "0°", 10, T.FONT_NARROW)
	s.text(0, (cx + R - 18, cy + 4), "90°", 10, T.FONT_NARROW)
	# side panel
	labels = ["ДИАПАЗОН", "УСИЛЕНИЕ", "ЧАСТОТА", "ФИЛЬТР", "ДОПЛЕР"]
	for i, lab in enumerate(labels):
		y = 46 + i * 34
		s.text(0, (320, y), lab, 12, T.FONT_NARROW)
		s.rect(1, (320, y + 16, 500, y + 26), 130, 1)
	s.text(0, (320, 222), "КАЛИБРОВКА", 14, T.FONT_SIGN)
	s.rect(0, (320, 244, 500, 264), 255, 1.5)
	s.text(1, (320, 280), "ЦЕЛЬ: ЮПИТЕР · МАГНИТОСФЕРА", 11, T.FONT_NARROW, 220)
	return s


def slot_airlock() -> Slot:
	s = Slot()
	s.frame("ШЛЮЗ №1 · ДАВЛЕНИЕ")
	cx, cy, R = 150, 182, 110
	s.arc(1, (cx - R, cy - R, cx + R, cy + R), 135, 405, 10, 120)
	for k in range(21):
		a = math.radians(135 + 270 * k / 20)
		r0, r1 = R + 10, R + (22 if k % 5 == 0 else 16)
		s.line(0, [(cx + math.cos(a) * r0, cy + math.sin(a) * r0), (cx + math.cos(a) * r1, cy + math.sin(a) * r1)], 2 if k % 5 == 0 else 1, 255)
		if k % 5 == 0:
			v = int(120 * k / 20)
			s.text(0, (cx + math.cos(a) * (R + 36), cy + math.sin(a) * (R + 36)), str(v), 11, T.FONT_NARROW, 255, "mm")
	s.text(0, (cx, cy + 58), "кПа", 16, T.FONT_SIGN, 255, "mm")
	rows = ["ВНУТРЕННИЙ ЛЮК", "ВНЕШНИЙ ЛЮК", "ГЕРМЕТИЧНОСТЬ", "ТЕМПЕРАТУРА", "СОСТАВ ВОЗДУХА"]
	for i, lab in enumerate(rows):
		y = 52 + i * 44
		s.text(0, (300, y), lab, 13, T.FONT_NARROW)
		s.rect(1, (300, y + 18, 500, y + 36), 120, 1)
	return s


def slot_data1() -> Slot:
	s = Slot()
	s.frame("СИСТЕМЫ КОРАБЛЯ")
	rows = ["РЕАКТОР", "ЖИЗНЕОБЕСПЕЧЕНИЕ", "ТЕРМОРЕГУЛЯЦИЯ", "СВЯЗЬ", "ДВИГАТЕЛЬ", "ГИРОСКОПЫ", "ВОДА", "ВОЗДУХ"]
	for i, lab in enumerate(rows):
		y = 42 + i * 33
		s.text(0, (14, y + 4), lab, 13, T.FONT_NARROW)
		s.rect(1, (180, y + 4, 420, y + 24), 120, 1)
		s.text(0, (500, y + 14), "НОРМА", 12, T.FONT_NARROW, 255, "rm")
	return s


def slot_data2() -> Slot:
	s = Slot()
	s.frame("ТЕЛЕМЕТРИЯ")
	for k in range(3):
		y0 = 42 + k * 92
		s.grid(1, (14, y0, 498, y0 + 80), 20, 60)
		s.rect(1, (14, y0, 498, y0 + 80), 150, 1)
		s.text(0, (18, y0 + 2), ["ТОК РЕАКТОРА", "ВИБРАЦИЯ", "МАГНИТНОЕ ПОЛЕ"][k], 11, T.FONT_NARROW)
	return s


def slot_schematic() -> Slot:
	s = Slot()
	s.frame("СХЕМА КОРАБЛЯ «ГАЛИЛЕЙ»")
	# side outline of ship
	pts = [(30, 175), (70, 130), (150, 120), (420, 120), (470, 140), (490, 175), (470, 210), (420, 230), (150, 230), (70, 220)]
	s.line(0, pts + [pts[0]], 2, 255)
	comps = [("МОСТИК", 70, 150), ("ЖИЛОЙ", 150, 230), ("СКЛАД", 230, 300), ("ЭЛЕКТР.", 300, 360), ("ОРУЖ.", 360, 420), ("ШЛЮЗ", 420, 470)]
	for i, (lab, x0, x1) in enumerate(comps):
		s.rect(1, (x0 + 3, 128, x1 - 3, 222), 140, 1)
		s.text(0, ((x0 + x1) / 2, 245 + (i % 2) * 16), lab, 11, T.FONT_NARROW, 255, "mm")
	s.text(1, (14, 290), "ГЕРМЕТИЧНОСТЬ ОТСЕКОВ: 6/6   ДАВЛЕНИЕ: 101,3 кПа", 11, T.FONT_NARROW, 220)
	return s


def slot_power() -> Slot:
	s = Slot()
	s.frame("ЭНЕРГОСИСТЕМА · ЩР-1")
	for i in range(8):
		x = 30 + i * 58
		s.rect(1, (x, 60, x + 34, 240), 130, 1)
		s.text(0, (x + 17, 256), "Л%d" % (i + 1), 13, T.FONT_NARROW, 255, "mm")
	s.text(0, (14, 284), "НАГРУЗКА", 12, T.FONT_NARROW)
	s.rect(1, (100, 276, 498, 296), 120, 1)
	return s


def slot_comms() -> Slot:
	s = Slot()
	s.frame("СВЯЗЬ · ЖУРНАЛ")
	lines = ["07:02  ЦУП: ДОБРОЕ УТРО, «ГАЛИЛЕЙ»", "07:15  ТЕЛЕМЕТРИЯ ПЕРЕДАНА", "08:40  КОРРЕКЦИЯ КУРСА 0,02°",
		"09:12  ОТЧЁТ О СОСТОЯНИИ: НОРМА", "11:30  ПРИЁМ ДАННЫХ С ЗОНДА", "12:05  ЗАДЕРЖКА СИГНАЛА 41 МИН",
		"13:47  ПОМЕХИ В ДИАПАЗОНЕ С", "14:20  ЦУП: ПОДТВЕРЖДАЕМ", "15:58  МАГНИТОСФЕРА ЮПИТЕРА",
		"16:31  РОСТ РАДИАЦИОННОГО ФОНА", "17:03  ???????????????"]
	for i, l in enumerate(lines):
		s.text(0 if i % 3 else 2, (14, 40 + i * 24), l, 13, T.FONT_MONO)
	return s


def slot_words(words: list[str]) -> Slot:
	s = Slot()
	for i, w in enumerate(words):
		y = i * 64 + 32
		f = T.fit_font(T.FONT_SIGN, w, 480 * SS, 44 * SS, 60 * SS)
		s.d[0].text((SW / 2 * SS, y * SS), w, font=f, fill=255, anchor="mm")
	return s


def slot_life() -> Slot:
	s = Slot()
	s.frame("ЖИЗНЕОБЕСПЕЧЕНИЕ")
	rows = [("O2", "КИСЛОРОД"), ("CO2", "УГЛЕКИСЛЫЙ ГАЗ"), ("H2O", "ВЛАЖНОСТЬ"), ("T", "ТЕМПЕРАТУРА")]
	for i, (sym, lab) in enumerate(rows):
		y = 48 + i * 62
		s.text(2, (16, y + 4), sym, 22, T.FONT_SIGN)
		s.text(0, (90, y), lab, 13, T.FONT_NARROW)
		s.rect(1, (90, y + 22, 498, y + 44), 130, 1)
	return s


def slot_boot() -> Slot:
	s = Slot()
	s.ellipse(2, (206, 50, 306, 150), 255, 3)
	s.arc(0, (170, 80, 342, 120), 190, 350, 2)
	s.text(0, (256, 190), "ГАЛИЛЕЙ", 40, T.FONT_SIGN, 255, "mm")
	s.text(1, (256, 230), "БОРТОВАЯ ВЫЧИСЛИТЕЛЬНАЯ СИСТЕМА БВС-11", 14, T.FONT_NARROW, 255, "mm")
	s.rect(1, (130, 262, 382, 280), 200, 1)
	return s


def digits_strip() -> Image.Image:
	gw, gh = 32, 64
	im = Image.new("L", (gw * len(DIGITS) * SS, gh * SS), 0)
	d = ImageDraw.Draw(im)
	f = T.font(T.FONT_MONO, 50 * SS)
	for i, ch in enumerate(DIGITS):
		d.text(((i + 0.5) * gw * SS, gh * 0.5 * SS), ch, font=f, fill=255, anchor="mm")
	im = im.resize((gw * len(DIGITS), gh), Image.LANCZOS)
	return Image.merge("RGB", [im, im, im])


def run() -> None:
	atlas = Image.new("RGB", (W, H), (0, 0, 0))
	builders = {
		"nav": slot_nav, "scanner": slot_scanner, "airlock": slot_airlock, "data1": slot_data1,
		"data2": slot_data2, "schematic": slot_schematic, "power": slot_power, "comms": slot_comms,
		"words_a": lambda: slot_words(WORDS[:5]), "words_b": lambda: slot_words(WORDS[5:]),
		"life": slot_life, "boot": slot_boot,
	}
	meta = {"size": [W, H], "slots": {}, "words": {}, "digits": {}}
	for i, name in enumerate(SLOTS):
		x = (i % 4) * SW
		y = (i // 4) * SH
		atlas.paste(builders[name]().image(), (x, y))
		meta["slots"][name] = [x / W, y / H, (x + SW) / W, (y + SH) / H]
	for i, w in enumerate(WORDS):
		slot = "words_a" if i < 5 else "words_b"
		sx, sy = (SLOTS.index(slot) % 4) * SW, (SLOTS.index(slot) // 4) * SH
		y = sy + (i % 5) * 64
		meta["words"][w] = [sx / W, y / H, (sx + SW) / W, (y + 64) / H]
	ds = digits_strip()
	atlas.paste(ds, (0, 3 * SH))
	meta["digits"] = {"chars": DIGITS, "rect": [0.0, 3 * SH / H, ds.width / W, (3 * SH + ds.height) / H]}
	out = os.path.join(OUT, "screens_atlas.png")
	T.save_image(out, atlas)
	T.write_import(out, high_quality=True)
	with open(os.path.join(OUT, "screens_atlas.json"), "w", encoding="utf-8") as f:
		json.dump(meta, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
	run()
