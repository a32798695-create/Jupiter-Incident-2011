"""Regenerates every procedural texture of the interior domain.

Usage (from the project root or anywhere):
    python3 tools/asset_builder/textures/build_textures.py
Then let Godot import them:  godot --headless --path . --import
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import gen_props  # noqa: E402
import gen_screens  # noqa: E402
import gen_signs  # noqa: E402
import gen_surfaces  # noqa: E402
import gen_vfx  # noqa: E402

if __name__ == "__main__":
	for mod in (gen_surfaces, gen_signs, gen_screens, gen_props, gen_vfx):
		t = time.time()
		mod.run()
		print("%-14s %.1fs" % (mod.__name__, time.time() - t))
