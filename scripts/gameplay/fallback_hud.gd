class_name GPFallbackHud
extends CanvasLayer
## Minimal debug HUD used ONLY when the UI domain's res://scenes/ui/hud.tscn /
## game_over.tscn are missing (standalone Gameplay tests). Listens to Events
## only: crosshair, stats, current mission, interaction prompt + hold ring,
## subtitles, notifications, ammo, nav target distance, death screen with
## «ПОВТОРИТЬ» (retry from checkpoint).

var show_stats_and_missions: bool = true
var show_game_over: bool = true

var _canvas: _HudCanvas
var _stats: Dictionary = {&"health": 1.0, &"hunger": 1.0, &"oxygen": 1.0, &"energy": 1.0}
var _mission_title := ""
var _mission_desc := ""
var _active_mission: StringName = &""
var _prompt := ""
var _progress := -1.0
var _subtitle := ""
var _subtitle_t := 0.0
var _notify := ""
var _notify_kind: StringName = &"info"
var _notify_t := 0.0
var _room := ""
var _room_t := 0.0
var _ammo := ""
var _nav_target: Node3D
var _nav_label := ""
var _dead_reason: StringName = &""
var _dead_t := -1.0
var _visible := true
var _hit_t := 0.0
var _damage_t := 0.0


class _HudCanvas:
	extends Control
	var hud: GPFallbackHud

	func _draw() -> void:
		hud._draw_hud(self)


func _ready() -> void:
	layer = 10
	_canvas = _HudCanvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	Events.stat_changed.connect(func(s: StringName, v: float, m: float) -> void: _stats[s] = v / maxf(m, 0.001))
	Events.mission_activated.connect(_on_mission_activated)
	Events.mission_text_changed.connect(_on_mission_text)
	Events.mission_completed.connect(_on_mission_completed)
	Events.interaction_available.connect(func(p: String, _i: StringName) -> void: _prompt = p)
	Events.interaction_unavailable.connect(func() -> void: _prompt = "")
	Events.interaction_progress.connect(func(p: float) -> void: _progress = p)
	Events.ship_announcement.connect(func(t: String, _v: StringName) -> void:
		_subtitle = t
		_subtitle_t = 4.5)
	Events.notify.connect(func(t: String, k: StringName) -> void:
		_notify = t
		_notify_kind = k
		_notify_t = 3.5)
	Events.player_room_changed.connect(func(_id: StringName, n: String) -> void:
		_room = n
		_room_t = 2.5)
	Events.weapon_ammo_changed.connect(func(a: int, m: int, _r: int) -> void: _ammo = "%d / %d" % [a, m])
	Events.weapon_hit.connect(func(_t: Node, _k: bool) -> void: _hit_t = 0.15)
	Events.player_damaged.connect(func(_a: float, _p: Vector3, _k: StringName) -> void: _damage_t = 0.5)
	Events.nav_target_changed.connect(func(t: Node3D, l: String) -> void:
		_nav_target = t
		_nav_label = l)
	Events.game_over.connect(func(r: StringName) -> void:
		_dead_reason = r
		_dead_t = 0.0)
	Events.hud_visibility_requested.connect(func(v: bool) -> void: _visible = v)


func _on_mission_activated(id: StringName, title: String) -> void:
	_active_mission = id
	_mission_title = title
	_mission_desc = ""
	AudioManager.play_ui(&"mission_new")


func _on_mission_text(id: StringName, title: String, desc: String) -> void:
	if id == _active_mission or _active_mission == &"":
		_mission_title = title
		_mission_desc = desc


func _on_mission_completed(id: StringName, _title: String) -> void:
	AudioManager.play_ui(&"mission_complete")
	if id == _active_mission:
		_mission_desc = "✔ Выполнено"


func _process(delta: float) -> void:
	_subtitle_t -= delta
	_notify_t -= delta
	_room_t -= delta
	_hit_t -= delta
	_damage_t -= delta
	if _dead_t >= 0.0:
		_dead_t += delta
		if show_game_over and _dead_t > 0.8 and (Input.is_action_just_pressed(&"interact") or Input.is_action_just_pressed(&"fire") or Input.is_action_just_pressed(&"jump")):
			_retry()
	_canvas.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if _dead_t > 0.8 and show_game_over:
		if (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed) or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed):
			_retry()


func _retry() -> void:
	_dead_t = -1.0
	GameState.start_phase_override = GameState.checkpoint_phase
	SceneLoader.change_scene(SceneLoader.GAME)


func _draw_hud(c: Control) -> void:
	var font := c.get_theme_default_font()
	var sz := c.size
	var center := sz * 0.5
	if _damage_t > 0.0:
		c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.7, 0.0, 0.0, 0.25 * _damage_t))
	if _dead_t >= 0.0 and show_game_over:
		var a := clampf(_dead_t / 0.8, 0.0, 1.0)
		c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.08, 0.0, 0.0, 0.75 * a))
		var reasons := {&"keys": "Вас настигли аномальные ключи", &"suffocation": "Вы задохнулись", &"starvation": "Вы умерли от голода"}
		c.draw_string(font, Vector2(0, center.y - 30), "ВЫ ПОГИБЛИ", HORIZONTAL_ALIGNMENT_CENTER, sz.x, 56, Color(1, 0.3, 0.25, a))
		c.draw_string(font, Vector2(0, center.y + 20), String(reasons.get(_dead_reason, "Миссия провалена")), HORIZONTAL_ALIGNMENT_CENTER, sz.x, 24, Color(0.9, 0.9, 0.9, a))
		if _dead_t > 0.8:
			c.draw_string(font, Vector2(0, center.y + 80), "ПОВТОРИТЬ — нажмите E / коснитесь экрана", HORIZONTAL_ALIGNMENT_CENTER, sz.x, 22, Color(0.5, 0.9, 1.0, a))
		return
	if not _visible or not show_stats_and_missions:
		return
	# Crosshair + hit marker
	c.draw_circle(center, 2.5, Color(1, 1, 1, 0.9))
	c.draw_arc(center, 11.0, 0.0, TAU, 24, Color(1, 1, 1, 0.35), 1.5)
	if _hit_t > 0.0:
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dv: Vector2 = d
			c.draw_line(center + dv * 7.0, center + dv * 15.0, Color(1, 0.4, 0.3), 2.5)
	# Stats
	var names := [[&"health", "ЗДОРОВЬЕ", Color(0.95, 0.3, 0.3)], [&"hunger", "СЫТОСТЬ", Color(1.0, 0.65, 0.2)], [&"oxygen", "КИСЛОРОД", Color(0.35, 0.85, 1.0)], [&"energy", "ЭНЕРГИЯ", Color(1.0, 0.9, 0.3)]]
	for i in names.size():
		var e: Array = names[i]
		var y := sz.y - 130.0 + i * 28.0
		var v := float(_stats.get(e[0], 1.0))
		c.draw_string(font, Vector2(24, y + 14), String(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.9, 0.95, 0.85))
		c.draw_rect(Rect2(130, y + 2, 200, 12), Color(0, 0, 0, 0.5))
		var col: Color = e[2]
		if v < 0.25 and fmod(Time.get_ticks_msec() / 250.0, 2.0) < 1.0:
			col = Color(1, 0.15, 0.1)
		c.draw_rect(Rect2(130, y + 2, 200 * v, 12), col)
		c.draw_string(font, Vector2(338, y + 14), "%d" % roundi(v * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.8))
	# Mission
	if _mission_title != "":
		c.draw_rect(Rect2(16, 16, 470, 66), Color(0, 0.05, 0.08, 0.55))
		c.draw_string(font, Vector2(28, 42), "◆ " + _mission_title, HORIZONTAL_ALIGNMENT_LEFT, 450, 19, Color(0.4, 0.9, 1.0))
		c.draw_string(font, Vector2(28, 68), _mission_desc, HORIZONTAL_ALIGNMENT_LEFT, 450, 16, Color(0.85, 0.88, 0.9))
	# Nav
	if _nav_target and is_instance_valid(_nav_target) and GameState.player:
		var d := _nav_target.global_position.distance_to(GameState.player.global_position)
		c.draw_string(font, Vector2(0, 112), "➤ %s — %d м" % [_nav_label, roundi(d)], HORIZONTAL_ALIGNMENT_CENTER, sz.x, 18, Color(0.5, 1.0, 0.7))
	# Prompt + hold progress
	if _prompt != "":
		var py := center.y + 90.0
		c.draw_rect(Rect2(center.x - 260, py - 26, 520, 38), Color(0, 0, 0, 0.5))
		c.draw_string(font, Vector2(center.x - 260, py), "[E]  " + _prompt, HORIZONTAL_ALIGNMENT_CENTER, 520, 20, Color(1, 1, 1))
		if _progress >= 0.0:
			c.draw_rect(Rect2(center.x - 250, py + 6, 500 * _progress, 4), Color(0.4, 0.9, 1.0))
	# Ammo
	if _ammo != "":
		c.draw_string(font, Vector2(sz.x - 220, sz.y - 40), "⚡ " + _ammo, HORIZONTAL_ALIGNMENT_RIGHT, 190, 28, Color(0.5, 0.9, 1.0))
	# Subtitles, notifications, room
	if _subtitle_t > 0.0:
		c.draw_rect(Rect2(center.x - 380, sz.y - 200, 760, 36), Color(0, 0, 0, 0.55))
		c.draw_string(font, Vector2(center.x - 380, sz.y - 175), "БОРТОВОЙ КОМПЬЮТЕР: " + _subtitle, HORIZONTAL_ALIGNMENT_CENTER, 760, 18, Color(0.75, 0.95, 1.0))
	if _notify_t > 0.0:
		var nc := Color(0.9, 0.9, 0.9)
		match _notify_kind:
			&"success":
				nc = Color(0.4, 1.0, 0.55)
			&"warning":
				nc = Color(1.0, 0.75, 0.25)
			&"danger":
				nc = Color(1.0, 0.35, 0.3)
		c.draw_string(font, Vector2(0, 150), _notify, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 22, Color(nc, clampf(_notify_t, 0.0, 1.0)))
	if _room_t > 0.0:
		c.draw_string(font, Vector2(sz.x - 330, 40), _room, HORIZONTAL_ALIGNMENT_RIGHT, 300, 20, Color(0.8, 0.85, 0.9, clampf(_room_t, 0.0, 1.0)))
