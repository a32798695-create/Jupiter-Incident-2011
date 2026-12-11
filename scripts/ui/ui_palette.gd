class_name UIPalette
extends RefCounted
## Shared UI colours, fonts and sound helpers (mirrors tools/ui/build_theme.gd).

const CYAN := Color("#39d7ff")
const CYAN_DIM := Color(0.224, 0.843, 1.0, 0.45)
const ORANGE := Color("#ffad33")
const RED := Color("#ff3b3b")
const GREEN := Color("#53f2a0")
const YELLOW := Color("#ffe14d")
const TEXT := Color("#e8f4ff")
const TEXT_DIM := Color("#8fa8c0")
const TEXT_DISABLED := Color("#4f6274")
const INK := Color("#04121c")
const PANEL_BG := Color(0.016, 0.047, 0.086, 0.86)
const HUD_BG := Color(0.01, 0.035, 0.065, 0.55)
const OUTLINE := Color(0.0, 0.02, 0.05, 0.75)

## Survival stat colours.
const STAT_COLORS := {
	&"health": Color("#ff4f64"),
	&"hunger": Color("#ffad33"),
	&"oxygen": Color("#39d7ff"),
	&"energy": Color("#ffe14d"),
}
const STAT_NAMES := {
	&"health": "ЗДОРОВЬЕ",
	&"hunger": "ГОЛОД",
	&"oxygen": "КИСЛОРОД",
	&"energy": "ЭНЕРГИЯ",
}
const STAT_ICONS := {
	&"health": &"health",
	&"hunger": &"hunger",
	&"oxygen": &"oxygen",
	&"energy": &"energy",
}

## Events.notify kinds.
const KIND_COLORS := {
	&"info": Color("#39d7ff"),
	&"success": Color("#53f2a0"),
	&"warning": Color("#ffad33"),
	&"danger": Color("#ff3b3b"),
}
const KIND_ICONS := {
	&"info": &"info",
	&"success": &"success",
	&"warning": &"warning",
	&"danger": &"danger",
}

const THEME_PATH := "res://ui/theme/main_theme.tres"
const FONT_TITLE := "res://ui/fonts/russo_one.tres"
const FONT_TITLE_WIDE := "res://ui/fonts/russo_one_wide.tres"
const FONT_REGULAR := "res://ui/fonts/exo2_regular.tres"
const FONT_MEDIUM := "res://ui/fonts/exo2_medium.tres"
const FONT_SEMIBOLD := "res://ui/fonts/exo2_semibold.tres"
const FONT_BOLD := "res://ui/fonts/exo2_bold.tres"


static func with_alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


static func font(path: String) -> Font:
	return load(path) as Font


static func stat_color(stat: StringName) -> Color:
	return STAT_COLORS.get(stat, CYAN)


static func kind_color(kind: StringName) -> Color:
	return KIND_COLORS.get(kind, CYAN)


## Plays a UI sound through the AudioManager autoload (safe if missing).
static func sfx(id: StringName) -> void:
	var am := Engine.get_main_loop() as SceneTree
	if am == null:
		return
	var node := am.root.get_node_or_null(^"AudioManager")
	if node != null and node.has_method(&"play_ui"):
		node.call(&"play_ui", id)


## Formats seconds as MM:SS (or H:MM:SS).
static func format_time(seconds: float) -> String:
	var s := maxi(int(seconds), 0)
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
	return "%02d:%02d" % [s / 60, s % 60]
