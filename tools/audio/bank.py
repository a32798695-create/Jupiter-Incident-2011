"""Sound registry: every sound id of docs/ARCHITECTURE.md §5.1 is registered here by the
generator modules (sfx.py, voices.py, music.py) with its playback metadata.

The build script turns this registry into:
  * the audio files  res://assets/audio/<folder>/<id>[_NN].ogg
  * the runtime bank res://scripts/audio/ai_sound_bank.gd (used by AudioManager)
"""
from __future__ import annotations

REG: dict[str, dict] = {}

# Folder per category (also documents where every id lives).
FOLDERS = ("sfx", "amb", "music", "voice")


def sound(sid: str, *, folder: str = "sfx", bus: str = "SFX", variants: int = 1, loop: bool = False,
		target: float = -18.0, mode: str = "momentary", stereo: bool = False, vol_db: float = 0.0,
		pitch_var: float = 0.04, max_dist: float = 30.0, unit: float = 5.0, prio: int = 5, poly: int = 6,
		quality: float = 4.0, bitrate: int | None = None, kind: str = "sfx", file: str | None = None):
	"""Registers a generator function fn(r: np.random.Generator, variant: int) -> np.ndarray.

	target/mode: loudness normalisation (mode "momentary" = max 100 ms K-weighted window,
	"lufs" = integrated loudness).  vol_db/pitch_var/max_dist/unit/prio/poly are playback
	defaults exported to the runtime bank.  file: use an existing file instead of generating.
	"""
	assert folder in FOLDERS, folder

	def deco(fn):
		REG[sid] = dict(fn=fn, folder=folder, bus=bus, variants=variants, loop=loop, target=target, mode=mode,
			stereo=stereo, vol_db=vol_db, pitch_var=pitch_var, max_dist=max_dist, unit=unit, prio=prio,
			poly=poly, quality=quality, bitrate=bitrate, kind=kind, file=file)
		return fn
	return deco


def files_for(sid: str) -> list[str]:
	e = REG[sid]
	if e["file"]:
		return [e["file"]]
	if e["variants"] == 1:
		return [f"res://assets/audio/{e['folder']}/{sid}.ogg"]
	return [f"res://assets/audio/{e['folder']}/{sid}_{i + 1:02d}.ogg" for i in range(e["variants"])]


# The user's countdown voice (never modified, only referenced).
sound("countdown", folder="voice", bus="Voice", kind="voice", pitch_var=0.0, prio=10,
	file="res://assets/audio/voice/countdown_3_2_1_go.mp3")(lambda r, v: None)
