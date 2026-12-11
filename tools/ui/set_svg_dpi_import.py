#!/usr/bin/env python3
"""Marks every SVG under the given res:// folders to be imported as DPITexture.

DPITexture re-rasterizes the SVG for the viewport oversampling (the 1.5x / 2x
canvas_items stretch on phones), so icons stay razor sharp at any resolution.
Only SVGs without an existing .import file are touched (keeps UIDs stable).

Usage (from the project root):
    python3 tools/ui/set_svg_dpi_import.py ui/icons assets/textures/ui
    godot --headless --path . --import
"""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]

TEMPLATE = """[remap]

importer="svg"
type="DPITexture"

[deps]

source_file="res://{rel}"

[params]

base_scale=1.0
saturation=1.0
color_map={{}}
fix_alpha_border=false
premult_alpha=false
compress=true
"""


def main(folders: list[str]) -> None:
    count = 0
    for folder in folders:
        for svg in sorted((ROOT / folder).rglob("*.svg")):
            imp = svg.with_suffix(".svg.import")
            if imp.exists():
                continue
            rel = svg.relative_to(ROOT).as_posix()
            imp.write_text(TEMPLATE.format(rel=rel))
            count += 1
    print(f"created {count} import files")


if __name__ == "__main__":
    main(sys.argv[1:] or ["ui/icons"])
