#!/usr/bin/env python3
"""Builds the UI body fonts (Exo 2 static weights) used by the theme.

Why: the upstream Exo 2 font is a *variable* font whose glyphs keep
overlapping contours. Godot's MSDF rasterizer renders overlapping contours
with visible artifacts (dark specks inside «е», broken «∞»), so we instance
static weights with the overlaps merged. The resulting TTFs are imported with
MSDF enabled (see ui/fonts/*.ttf.import) for crisp text at any scale.

Source: Google Fonts, SIL Open Font License 1.1 (ui/fonts/OFL-Exo2.txt).
The variable source is kept in ui/fonts/source/ (ignored by Godot via .gdignore).

Usage (from the project root):
    pip install fonttools skia-pathops
    python3 tools/ui/build_fonts.py
"""
from __future__ import annotations

import pathlib
import sys
import urllib.request

from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC_DIR = ROOT / "ui" / "fonts" / "source"
SRC = SRC_DIR / "Exo2-Variable.ttf"
SRC_URL = "https://raw.githubusercontent.com/google/fonts/main/ofl/exo2/Exo2%5Bwght%5D.ttf"
OUT_DIR = ROOT / "ui" / "fonts"

WEIGHTS = {
    "Regular": 400,
    "Medium": 500,
    "SemiBold": 600,
    "Bold": 700,
}


def ensure_source() -> None:
    SRC_DIR.mkdir(parents=True, exist_ok=True)
    (SRC_DIR / ".gdignore").touch()
    if not SRC.exists():
        print(f"downloading {SRC_URL}")
        urllib.request.urlretrieve(SRC_URL, SRC)


def build() -> None:
    ensure_source()
    for style, wght in WEIGHTS.items():
        font = TTFont(SRC)
        static = instancer.instantiateVariableFont(
            font,
            {"wght": wght},
            inplace=False,
            overlap=instancer.OverlapMode.REMOVE,
            updateFontNames=False,
        )
        # Give each instance a distinct, honest name ("Exo 2 <Style>").
        name = static["name"]
        for rec in list(name.names):
            if rec.nameID in (1, 16):
                rec.string = "Exo 2"
            elif rec.nameID in (2, 17):
                rec.string = style
            elif rec.nameID == 4:
                rec.string = f"Exo 2 {style}"
            elif rec.nameID == 6:
                rec.string = f"Exo2-{style}"
        static["OS/2"].usWeightClass = wght
        out = OUT_DIR / f"Exo2-{style}.ttf"
        static.save(out)
        print(f"wrote {out.relative_to(ROOT)}")


if __name__ == "__main__":
    try:
        build()
    except Exception as exc:  # pragma: no cover - tool script
        print(f"error: {exc}", file=sys.stderr)
        sys.exit(1)
