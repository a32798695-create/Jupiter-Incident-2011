class_name UIInteractionPrompt
extends Control
## Context prompt under the crosshair: icon disc with a hold-progress ring,
## prompt text and (desktop) the key cap «E».

const DISC_RADIUS := 25.0

var prompt: String = ""
var icon_id: StringName = &"use"
var progress: float = -1.0
var show_key: bool = true

var _shown: bool = false
var _alpha: float = 0.0
var _pop: float = 0.0
var _display_progress: float = 0.0
var _icon: Texture2D
var _font: Font
var _font_key: Font
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(520, 64)
	_font = UIPalette.font(UIPalette.FONT_SEMIBOLD)
	_font_key = UIPalette.font(UIPalette.FONT_TITLE)
	set_process(false)


func show_prompt(text: String, icon: StringName) -> void:
	prompt = text
	if icon != icon_id or _icon == null:
		icon_id = icon
		_icon = UIIcons.get_icon(icon if UIIcons.has_icon(icon) else &"use", 26.0)
	if not _shown:
		_pop = 1.0
	_shown = true
	set_process(true)


func hide_prompt() -> void:
	_shown = false
	progress = -1.0
	set_process(true)


func set_progress(p: float) -> void:
	progress = p
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	_alpha = move_toward(_alpha, 1.0 if _shown else 0.0, delta * 7.0)
	_pop = maxf(_pop - delta * 4.0, 0.0)
	var target := clampf(progress, 0.0, 1.0)
	_display_progress = target if progress < 0.0 or target < _display_progress else lerpf(_display_progress, target, 1.0 - exp(-20.0 * delta))
	queue_redraw()
	if not _shown and _alpha <= 0.0:
		set_process(false)


func _draw() -> void:
	if _alpha <= 0.0:
		return
	var a := _alpha
	var font_size := 19
	var text_w := _font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var key_w := 30.0 if show_key else 0.0
	var total := DISC_RADIUS * 2.0 + 14.0 + text_w + (key_w + 12.0 if show_key else 0.0)
	var x0 := (size.x - total) * 0.5
	var cy := size.y * 0.5
	var scale_k := 1.0 + _pop * 0.12
	var dc := Vector2(x0 + DISC_RADIUS, cy)
	# Pill background behind the text.
	var pill := Rect2(dc.x, cy - 19.0, total - DISC_RADIUS, 38.0)
	draw_colored_polygon(UIDraw.chamfer_rect(pill, 10.0), Color(0.01, 0.035, 0.065, 0.62 * a))
	draw_polyline(UIDraw.closed(UIDraw.chamfer_rect(pill, 10.0)), UIPalette.with_alpha(UIPalette.CYAN, 0.25 * a), 1.0, true)
	# Disc + icon + hold ring.
	var r := DISC_RADIUS * scale_k
	draw_circle(dc, r, Color(0.02, 0.07, 0.12, 0.92 * a))
	draw_arc(dc, r, 0.0, TAU, 48, UIPalette.with_alpha(UIPalette.CYAN, 0.55 * a), 2.0, true)
	if _icon != null:
		var isz := Vector2(26, 26) * scale_k
		draw_texture_rect(_icon, Rect2(dc - isz * 0.5, isz), false, Color(1, 1, 1, a))
	if progress >= 0.0:
		UIDraw.progress_ring(self, dc, r + 5.0, 4.5, _display_progress, UIPalette.with_alpha(UIPalette.ORANGE, a), Color(0, 0, 0, 0.45 * a))
	# Text.
	var tx := dc.x + DISC_RADIUS + 14.0
	var base := cy + 7.0
	draw_string_outline(_font, Vector2(tx, base), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0, 0.02, 0.05, 0.75 * a))
	draw_string(_font, Vector2(tx, base), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1, 1, 1, a))
	if show_key:
		var kr := Rect2(tx + text_w + 12.0, cy - 14.0, key_w, 28.0)
		var pulse := 0.5 + 0.5 * sin(_time * 5.0)
		draw_colored_polygon(UIDraw.chamfer_rect(kr, 6.0), UIPalette.with_alpha(UIPalette.CYAN, (0.75 + 0.25 * pulse) * a))
		draw_string(_font_key, Vector2(kr.position.x, kr.position.y + 21.0), "E", HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 18, UIPalette.with_alpha(UIPalette.INK, a))
