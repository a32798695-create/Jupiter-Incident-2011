class_name UITouchControls
extends CanvasLayer
## ============================================================================
##  Mobile touch controls (res://scenes/ui/touch_controls.tscn).
##  Real multi-touch (InputEventScreenTouch/ScreenDrag by index, never the
##  emulated mouse). Visible only when InputHub.touch_enabled.
##   * Floating joystick in the left 40% (appears under the thumb, knob clamp,
##     follows the finger, smooth return) -> InputHub.set_touch_move().
##   * Right-side look-drag zone -> InputHub.add_touch_look_drag().
##   * FIRE (hold; dragging it also aims), RELOAD, JUMP, SPRINT (toggle),
##     FLASHLIGHT, PAUSE, MISSIONS, context INTERACT (press/hold).
##   * A touch that starts on a button never starts a look-drag / joystick.
## ============================================================================

enum Role { NONE, JOYSTICK, LOOK, BUTTON }

const JOY_ZONE_X := 0.4
const JOY_ZONE_TOP := 0.22
const JOY_RADIUS := 80.0
const KNOB_RADIUS := 34.0
const JOY_DEADZONE := 0.1
const FIRE_AIM_FACTOR := 0.85

## Button layout: anchor corner ("br", "tr", "bl"), offset from that corner
## at touch_scale 1.0, radius, icon, action and behaviour.
const BUTTONS := [
	{"id": &"fire", "corner": "br", "offset": Vector2(-176, -168), "radius": 70.0, "icon": &"fire", "action": &"fire", "mode": "hold", "accent": Color(1.0, 0.42, 0.25)},
	{"id": &"reload", "corner": "br", "offset": Vector2(-318, -104), "radius": 40.0, "icon": &"reload", "action": &"reload", "mode": "tap"},
	{"id": &"jump", "corner": "br", "offset": Vector2(-88, -304), "radius": 42.0, "icon": &"jump", "action": &"jump", "mode": "tap"},
	{"id": &"interact", "corner": "br", "offset": Vector2(-322, -268), "radius": 50.0, "icon": &"use", "action": &"interact", "mode": "hold", "accent": Color(1.0, 0.68, 0.2)},
	{"id": &"sprint", "corner": "bl", "offset": Vector2(92, -318), "radius": 38.0, "icon": &"sprint", "action": &"sprint", "mode": "toggle"},
	{"id": &"pause", "corner": "tr", "offset": Vector2(-46, 44), "radius": 28.0, "icon": &"pause", "action": &"pause", "mode": "tap"},
	{"id": &"missions", "corner": "tr", "offset": Vector2(-114, 44), "radius": 28.0, "icon": &"missions", "action": &"toggle_missions", "mode": "tap"},
	{"id": &"flashlight", "corner": "tr", "offset": Vector2(-182, 44), "radius": 28.0, "icon": &"flashlight", "action": &"flashlight", "mode": "tap"},
]

var _canvas: Control
var _buttons: Array[Dictionary] = []
var _by_id: Dictionary = {}
var _touches: Dictionary = {}     # index -> {"role": Role, "button": id}
var _joy_index: int = -1
var _look_index: int = -1
var _joy_base: Vector2 = Vector2.ZERO
var _joy_knob: Vector2 = Vector2.ZERO
var _joy_alpha: float = 0.0
var _margins := Rect2()

var _hidden_requested: bool = false
var _in_cutscene: bool = false
var _game_over: bool = false
var _paused: bool = false
var _weapon: bool = false
var _interact_available: bool = false
var _interact_progress: float = -1.0
var _sprint_on: bool = false
var _anim_active: bool = false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas = Control.new()
	_canvas.name = "Canvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_canvas.draw.connect(_draw_controls)
	add_child(_canvas)
	for spec: Dictionary in BUTTONS:
		var b := spec.duplicate()
		b["pressed"] = false
		b["anim"] = 0.0
		b["center"] = Vector2.ZERO
		b["r"] = float(spec["radius"])
		_buttons.append(b)
		_by_id[spec["id"]] = b
	Events.touch_controls_visibility_requested.connect(_on_visibility_requested)
	Events.cutscene_started.connect(_on_cutscene_started)
	Events.cutscene_finished.connect(_on_cutscene_finished)
	Events.game_over.connect(_on_game_over)
	Events.game_won.connect(_on_game_won)
	Events.game_paused.connect(_on_game_paused)
	Events.weapon_equipped.connect(_on_weapon_equipped)
	Events.interaction_available.connect(_on_interaction_available)
	Events.interaction_unavailable.connect(_on_interaction_unavailable)
	Events.interaction_progress.connect(_on_interaction_progress)
	InputHub.touch_mode_changed.connect(func(_on: bool) -> void: _update_visibility())
	Settings.changed.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	_layout()
	_update_visibility()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		release_all()


# ============================================================================ public

## Releases every held action / joystick (pause, focus loss, hide).
func release_all() -> void:
	for b in _buttons:
		if b["pressed"]:
			_release_button(b)
	_touches.clear()
	_joy_index = -1
	_look_index = -1
	InputHub.set_touch_move(Vector2.ZERO)
	_start_anim()


func is_active() -> bool:
	return visible


# ============================================================================ layout / visibility

func _layout() -> void:
	_margins = UIFx.safe_margins(get_viewport())
	var vs := get_viewport().get_visible_rect().size
	var s := Settings.touch_scale
	for b in _buttons:
		var off: Vector2 = b["offset"] * s
		var corner: String = b["corner"]
		var origin := Vector2.ZERO
		match corner:
			"br":
				origin = Vector2(vs.x - _margins.size.x, vs.y - _margins.size.y)
			"tr":
				origin = Vector2(vs.x - _margins.size.x, _margins.position.y)
			"bl":
				origin = Vector2(_margins.position.x, vs.y - _margins.size.y)
			_:
				origin = _margins.position
		b["center"] = origin + off
		b["r"] = float(b["radius"]) * s
		b["tex"] = UIIcons.get_icon(b["icon"], float(b["radius"]) * s * 0.95)
	_canvas.modulate.a = Settings.touch_opacity
	_joy_base = _default_joy_center()
	_joy_knob = _joy_base
	_canvas.queue_redraw()


func _default_joy_center() -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var s := Settings.touch_scale
	return Vector2(_margins.position.x + 170.0 * s, vs.y - _margins.size.y - 160.0 * s)


func _update_visibility() -> void:
	var want: bool = InputHub.touch_enabled and not _hidden_requested and not _in_cutscene and not _game_over and not _paused
	if not want:
		release_all()
	visible = want
	set_process_input(want)


func _button_visible(b: Dictionary) -> bool:
	match b["id"]:
		&"fire", &"reload":
			return _weapon
		&"interact":
			return _interact_available or b["pressed"]
	return true


# ============================================================================ input

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _on_press(st.index, st.position):
				get_viewport().set_input_as_handled()
		else:
			if _on_release(st.index):
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _on_drag(sd.index, sd.position, sd.relative):
			get_viewport().set_input_as_handled()


func _on_press(index: int, pos: Vector2) -> bool:
	if _touches.has(index):
		_on_release(index)
	# 1) Buttons (generous circular hit boxes), topmost first.
	var best: Dictionary = {}
	var best_d := INF
	for b in _buttons:
		if not _button_visible(b):
			continue
		var d := pos.distance_to(b["center"])
		if d <= float(b["r"]) * 1.18 and d < best_d:
			best = b
			best_d = d
	if not best.is_empty():
		_touches[index] = {"role": Role.BUTTON, "button": best["id"]}
		_press_button(best)
		return true
	var vs := get_viewport().get_visible_rect().size
	# 2) Floating joystick zone (left 40%).
	if pos.x < vs.x * JOY_ZONE_X:
		if pos.y >= vs.y * JOY_ZONE_TOP and _joy_index < 0:
			_joy_index = index
			_touches[index] = {"role": Role.JOYSTICK}
			var r := JOY_RADIUS * Settings.touch_scale
			_joy_base = Vector2(clampf(pos.x, _margins.position.x + r, vs.x * JOY_ZONE_X), clampf(pos.y, r, vs.y - _margins.size.y - r))
			_joy_knob = pos
			_update_joystick()
			return true
		return false
	# 3) Look zone (right side).
	if _look_index < 0:
		_look_index = index
		_touches[index] = {"role": Role.LOOK}
		return true
	return false


func _on_drag(index: int, pos: Vector2, relative: Vector2) -> bool:
	if not _touches.has(index):
		return false
	var t: Dictionary = _touches[index]
	match t["role"]:
		Role.JOYSTICK:
			_joy_knob = pos
			var r := JOY_RADIUS * Settings.touch_scale
			var off := _joy_knob - _joy_base
			if off.length() > r * 1.5:
				_joy_base = _joy_knob - off.normalized() * r * 1.5
			_update_joystick()
		Role.LOOK:
			InputHub.add_touch_look_drag(relative)
		Role.BUTTON:
			if t["button"] == &"fire":
				InputHub.add_touch_look_drag(relative * FIRE_AIM_FACTOR)
	return true


func _on_release(index: int) -> bool:
	if not _touches.has(index):
		return false
	var t: Dictionary = _touches[index]
	_touches.erase(index)
	match t["role"]:
		Role.JOYSTICK:
			_joy_index = -1
			InputHub.set_touch_move(Vector2.ZERO)
			_start_anim()
		Role.LOOK:
			_look_index = -1
		Role.BUTTON:
			var b: Dictionary = _by_id.get(t["button"], {})
			if not b.is_empty():
				_release_button(b)
	return true


func _update_joystick() -> void:
	var r := JOY_RADIUS * Settings.touch_scale
	var off := (_joy_knob - _joy_base).limit_length(r)
	var v := off / r
	if v.length() < JOY_DEADZONE:
		v = Vector2.ZERO
	else:
		v = v.normalized() * inverse_lerp(JOY_DEADZONE, 1.0, v.length())
	InputHub.set_touch_move(v)
	_joy_alpha = 1.0
	_canvas.queue_redraw()


# ============================================================================ actions

func _press_button(b: Dictionary) -> void:
	var action: StringName = b["action"]
	match b["mode"]:
		"hold":
			b["pressed"] = true
			Input.action_press(action)
		"toggle":
			b["pressed"] = true
			_sprint_on = not _sprint_on
			if _sprint_on:
				Input.action_press(action)
			else:
				Input.action_release(action)
			UIPalette.sfx(&"ui_toggle")
		_:
			b["pressed"] = true
			_send_action(action, true)
	InputHub.vibrate(12, 0.35)
	_start_anim()


func _release_button(b: Dictionary) -> void:
	var action: StringName = b["action"]
	b["pressed"] = false
	match b["mode"]:
		"hold":
			Input.action_release(action)
		"toggle":
			pass
		_:
			_send_action(action, false)
	_start_anim()


## One-shot buttons go through parse_input_event so both polling
## (Input.is_action_just_pressed) and event-driven (_unhandled_input) code see them.
func _send_action(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


# ============================================================================ events

func _on_visibility_requested(v: bool) -> void:
	_hidden_requested = not v
	_update_visibility()


func _on_cutscene_started(_id: StringName) -> void:
	_in_cutscene = true
	_update_visibility()


func _on_cutscene_finished(_id: StringName) -> void:
	_in_cutscene = false
	_update_visibility()


func _on_game_over(_reason: StringName) -> void:
	_game_over = true
	_update_visibility()


func _on_game_won() -> void:
	_game_over = true
	_update_visibility()


func _on_game_paused(p: bool) -> void:
	_paused = p
	_update_visibility()


func _on_weapon_equipped(_weapon_id: StringName) -> void:
	_weapon = true
	_start_anim()


func _on_interaction_available(_prompt: String, icon: StringName) -> void:
	_interact_available = true
	var b: Dictionary = _by_id[&"interact"]
	var icon_id := icon if UIIcons.has_icon(icon) else &"use"
	b["tex"] = UIIcons.get_icon(icon_id, float(b["r"]) * 0.95)
	_start_anim()


func _on_interaction_unavailable() -> void:
	_interact_available = false
	_interact_progress = -1.0
	_start_anim()


func _on_interaction_progress(p: float) -> void:
	_interact_progress = p
	_canvas.queue_redraw()


# ============================================================================ drawing

func _start_anim() -> void:
	_anim_active = true
	set_process(true)


func _process(delta: float) -> void:
	var busy := false
	for b in _buttons:
		var target := 1.0 if b["pressed"] else 0.0
		var vis_target := 1.0 if _button_visible(b) else 0.0
		b["anim"] = move_toward(float(b["anim"]), target, delta * 12.0)
		b["show"] = move_toward(float(b.get("show", vis_target)), vis_target, delta * 6.0)
		if b["anim"] != target or b["show"] != vis_target:
			busy = true
	if _joy_index < 0:
		var home := _default_joy_center()
		_joy_knob = _joy_knob.lerp(_joy_base, 1.0 - exp(-18.0 * delta))
		_joy_base = _joy_base.lerp(home, 1.0 - exp(-6.0 * delta))
		_joy_alpha = move_toward(_joy_alpha, 0.0, delta * 3.0)
		if _joy_knob.distance_to(_joy_base) > 0.5 or _joy_base.distance_to(home) > 0.5 or _joy_alpha > 0.0:
			busy = true
	_canvas.queue_redraw()
	if not busy and not _interact_available:
		set_process(false)


func _draw_controls() -> void:
	_draw_joystick()
	for b in _buttons:
		var show := float(b.get("show", 1.0 if _button_visible(b) else 0.0))
		if show <= 0.01:
			continue
		_draw_button(b, show)


func _draw_joystick() -> void:
	var s := Settings.touch_scale
	var r := JOY_RADIUS * s
	var a := 0.45 + 0.55 * _joy_alpha
	var base := _joy_base
	draw_circle_safe(base, r, Color(0.01, 0.04, 0.08, 0.35 * a))
	_canvas.draw_arc(base, r, 0.0, TAU, 64, UIPalette.with_alpha(UIPalette.CYAN, 0.45 * a), 2.0, true)
	_canvas.draw_arc(base, r * 0.62, 0.0, TAU, 48, UIPalette.with_alpha(UIPalette.CYAN, 0.12 * a), 1.0, true)
	for i in 4:
		var ang := i * PI * 0.5 - PI * 0.5
		var dir := Vector2(cos(ang), sin(ang))
		var tip := base + dir * (r - 8.0 * s)
		var side := Vector2(-dir.y, dir.x) * 6.0 * s
		_canvas.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 9.0 * s + side, tip - dir * 9.0 * s - side]), UIPalette.with_alpha(UIPalette.CYAN, 0.5 * a))
	var knob := base + (_joy_knob - base).limit_length(r)
	var kr := KNOB_RADIUS * s
	draw_circle_safe(knob, kr + 6.0 * s, UIPalette.with_alpha(UIPalette.CYAN, 0.12 * _joy_alpha))
	draw_circle_safe(knob, kr, Color(0.06, 0.2, 0.3, 0.75 * a))
	_canvas.draw_arc(knob, kr, 0.0, TAU, 48, UIPalette.with_alpha(UIPalette.CYAN.lightened(0.3), 0.9 * a), 2.5, true)
	draw_circle_safe(knob, kr * 0.35, UIPalette.with_alpha(UIPalette.CYAN, 0.55 * a))


func _draw_button(b: Dictionary, show: float) -> void:
	var c: Vector2 = b["center"]
	var press := float(b["anim"])
	var r := float(b["r"]) * (1.0 - 0.08 * press) * (0.7 + 0.3 * show)
	var accent: Color = b.get("accent", UIPalette.CYAN)
	var toggled: bool = b["mode"] == "toggle" and _sprint_on
	var fill := Color(0.015, 0.05, 0.09, 0.55).lerp(UIPalette.with_alpha(accent, 0.5), maxf(press, 0.6 if toggled else 0.0))
	fill.a *= show
	draw_circle_safe(c, r, fill)
	if b["id"] == &"fire":
		_canvas.draw_arc(c, r - 7.0, 0.0, TAU, 64, UIPalette.with_alpha(accent, 0.25 * show), 6.0, true)
	var ring := accent.lerp(Color.WHITE, press)
	_canvas.draw_arc(c, r, 0.0, TAU, 64, UIPalette.with_alpha(ring, (0.75 + 0.25 * press) * show), 2.5 + press, true)
	if toggled:
		_canvas.draw_arc(c, r + 5.0, 0.0, TAU, 64, UIPalette.with_alpha(accent, 0.5 * show), 2.0, true)
	var tex: Texture2D = b.get("tex")
	if tex != null:
		var isz := tex.get_size() * (1.0 - 0.08 * press)
		var icol := Color(1, 1, 1, show).lerp(Color(1, 1, 1, show), press)
		_canvas.draw_texture_rect(tex, Rect2(c - isz * 0.5, isz), false, icol)
	if b["id"] == &"interact" and _interact_progress >= 0.0:
		UIDraw.progress_ring(_canvas, c, r + 7.0, 5.0, _interact_progress, UIPalette.with_alpha(UIPalette.ORANGE, show), Color(0, 0, 0, 0.4 * show))


func draw_circle_safe(center: Vector2, radius: float, color: Color) -> void:
	if radius > 0.5 and color.a > 0.0:
		_canvas.draw_circle(center, radius, color, true, -1.0, true)
