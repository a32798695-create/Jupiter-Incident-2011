class_name UIHud
extends CanvasLayer
## ============================================================================
##  In-game HUD (res://scenes/ui/hud.tscn). Driven ONLY by Events (+ read-only
##  GameState / Settings / InputHub), works without a player in the scene.
##  Layout adapts to touch mode (room for touch buttons) and the display safe
##  area; looks right from 16:9 to 20:9 (canvas_items/expand stretch).
## ============================================================================

const STATS: Array[StringName] = [&"health", &"hunger", &"oxygen", &"energy"]
const PAD := 18.0
## Minimum damage-feedback strength of a key hit (keys only cost 4 HP).
const KEY_HIT_IMPACT := 0.75

var _root: Control
var _safe: Control
var _fx: ColorRect
var _fx_mat: ShaderMaterial
var _nav: UINavIndicator
var _damage: UIDamageIndicator
var _crosshair: UICrosshair
var _stats_box: VBoxContainer
var _bars: Dictionary = {}
var _missions: UIMissionPanel
var _wave: UIWaveIndicator
var _banner: UIBannerQueue
var _notes: UINotificationStack
var _subs: UISubtitles
var _prompt: UIInteractionPrompt
var _ammo: UIAmmoCounter
var _room: Label
var _fps: Label
var _gain: Label

var _visible_requested: bool = true
var _in_cutscene: bool = false
## The breaker mini-task (CanvasLayer 25) has its own O2 meter; the HUD steps aside.
var _in_minigame: bool = false
var _game_over: bool = false
var _eating: bool = false
var _weapon: bool = false
var _last_room: StringName = &""

var _damage_amt: float = 0.0
var _oxygen_amt: float = 0.0
var _oxygen_target: float = 0.0
var _alarm_amt: float = 0.0
var _alarm_target: float = 0.0
var _heart_amt: float = 0.0
var _heart_target: float = 0.0
var _shake: float = 0.0
var _safe_base: Vector2 = Vector2.ZERO
var _fps_timer: float = 0.0


func _ready() -> void:
	layer = 10
	_build()
	_connect_events()
	_apply_touch_layout()
	_apply_settings()
	_update_safe_area()
	get_viewport().size_changed.connect(_update_safe_area)
	if InputHub.has_signal(&"touch_mode_changed"):
		InputHub.touch_mode_changed.connect(func(_on: bool) -> void: _apply_touch_layout())
	Settings.changed.connect(_apply_settings)


# ============================================================================ build

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = load(UIPalette.THEME_PATH) as Theme
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_root)

	_fx = ColorRect.new()
	_fx.name = "ScreenFx"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = load("res://ui/shaders/hud_screen_fx.gdshader") as Shader
	_fx.material = _fx_mat
	_fx.visible = false
	_root.add_child(_fx)

	_nav = UINavIndicator.new()
	_nav.name = "NavIndicator"
	_root.add_child(_nav)
	_damage = UIDamageIndicator.new()
	_damage.name = "DamageIndicator"
	_root.add_child(_damage)
	_crosshair = UICrosshair.new()
	_crosshair.name = "Crosshair"
	_root.add_child(_crosshair)

	_safe = Control.new()
	_safe.name = "Safe"
	_safe.set_anchors_preset(Control.PRESET_FULL_RECT)
	_safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_safe)

	_stats_box = VBoxContainer.new()
	_stats_box.name = "Stats"
	_stats_box.add_theme_constant_override("separation", 2)
	_stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchor(_stats_box, Vector4(0, 0, 0, 0), Vector4(PAD, 12, PAD + 250, 12))
	_safe.add_child(_stats_box)
	for s in STATS:
		var bar := UIStatBar.new()
		bar.name = String(s).capitalize()
		bar.setup(s)
		_stats_box.add_child(bar)
		_bars[s] = bar

	_gain = Label.new()
	_gain.theme_type_variation = &"HudValue"
	_gain.add_theme_font_size_override("font_size", 18)
	_gain.visible = false
	_safe.add_child(_gain)

	_missions = UIMissionPanel.new()
	_missions.name = "Missions"
	_safe.add_child(_missions)

	_fps = Label.new()
	_fps.name = "Fps"
	_fps.theme_type_variation = &"HudLabel"
	_fps.add_theme_font_size_override("font_size", 13)
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(_fps, Vector4(0.5, 0, 0.5, 0), Vector4(-60, 2, 60, 20))
	_safe.add_child(_fps)

	_wave = UIWaveIndicator.new()
	_wave.name = "Wave"
	_anchor(_wave, Vector4(0.5, 0, 0.5, 0), Vector4(-200, 20, 200, 20))
	_wave.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_safe.add_child(_wave)

	_room = Label.new()
	_room.name = "RoomPopup"
	_room.theme_type_variation = &"HudTitle"
	_room.add_theme_font_size_override("font_size", 24)
	_room.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(_room, Vector4(0.5, 0, 0.5, 0), Vector4(-300, 72, 300, 104))
	_room.visible = false
	_safe.add_child(_room)

	_banner = UIBannerQueue.new()
	_banner.name = "Banners"
	_safe.add_child(_banner)
	_safe.resized.connect(_layout_banner)
	_layout_banner()

	_notes = UINotificationStack.new()
	_notes.name = "Notifications"
	_anchor(_notes, Vector4(0, 0, 0, 0), Vector4(PAD, 186, PAD + UINotificationStack.WIDTH, 186))
	_safe.add_child(_notes)

	_prompt = UIInteractionPrompt.new()
	_prompt.name = "InteractionPrompt"
	_anchor(_prompt, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-260, 46, 260, 110))
	_safe.add_child(_prompt)

	_subs = UISubtitles.new()
	_subs.name = "Subtitles"
	_safe.add_child(_subs)

	_ammo = UIAmmoCounter.new()
	_ammo.name = "Ammo"
	_ammo.visible = false
	_safe.add_child(_ammo)


func _anchor(c: Control, anchors: Vector4, offsets: Vector4) -> void:
	c.anchor_left = anchors.x
	c.anchor_top = anchors.y
	c.anchor_right = anchors.z
	c.anchor_bottom = anchors.w
	c.offset_left = offsets.x
	c.offset_top = offsets.y
	c.offset_right = offsets.z
	c.offset_bottom = offsets.w


func _apply_touch_layout() -> void:
	var touch: bool = InputHub.touch_enabled
	var top := 82.0 if touch else 12.0
	_anchor(_missions, Vector4(1, 0, 1, 0), Vector4(-PAD - UIMissionPanel.WIDTH, top, -PAD, top))
	_missions.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	if touch:
		# Bottom-right corner, under the FIRE button (its bottom edge sits at
		# 98 px * touch_scale above the safe bottom), clear of the reload button.
		var ts: float = Settings.touch_scale
		_anchor(_ammo, Vector4(1, 1, 1, 1), Vector4(-PAD - 250, -(98.0 * ts - 4.0), -PAD, -4))
		_anchor(_subs, Vector4(0.5, 1, 0.5, 1), Vector4(-330, -152, 330, -150))
	else:
		_anchor(_ammo, Vector4(1, 1, 1, 1), Vector4(-PAD - 250, -110, -PAD, -18))
		_anchor(_subs, Vector4(0.5, 1, 0.5, 1), Vector4(-330, -120, 330, -118))
	_subs.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_subs.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.show_key = not touch
	_nav.edge_max_y_ratio = 0.46 if touch else 1.0
	_ammo.show_key_hint = not touch
	_layout_banner()


## Centred banner band that never reaches the mission panel (top-right) at any
## aspect ratio: half-width = distance from the centre to the panel's left edge.
func _layout_banner() -> void:
	if _banner == null:
		return
	var w := _safe.size.x
	var right_limit := w - PAD - UIMissionPanel.WIDTH - 20.0
	var half := clampf(right_limit - w * 0.5, 170.0, w * 0.36)
	_anchor(_banner, Vector4(0.5, 0, 0.5, 0), Vector4(-half, 118, half, 238))


func _apply_settings() -> void:
	_fps.visible = Settings.show_fps
	_apply_touch_layout()
	set_process(true)


func _update_safe_area() -> void:
	var m := UIFx.safe_margins(get_viewport())
	_safe.offset_left = m.position.x
	_safe.offset_top = m.position.y
	_safe.offset_right = -m.size.x
	_safe.offset_bottom = -m.size.y
	_safe_base = _safe.position
	_nav.margins = m
	var vs := get_viewport().get_visible_rect().size
	if vs.y > 0.0:
		_fx_mat.set_shader_parameter(&"aspect", vs.x / vs.y)


# ============================================================================ events

func _connect_events() -> void:
	Events.stat_changed.connect(_on_stat_changed)
	Events.stat_critical.connect(_on_stat_critical)
	Events.player_damaged.connect(_on_player_damaged)
	Events.player_healed.connect(_on_player_healed)
	Events.player_room_changed.connect(_on_room_changed)
	Events.interaction_available.connect(func(p: String, icon: StringName) -> void: _prompt.show_prompt(p, icon))
	Events.interaction_unavailable.connect(_prompt.hide_prompt)
	Events.interaction_progress.connect(_prompt.set_progress)
	Events.eating_started.connect(func(_id: StringName) -> void: _set_eating(true))
	Events.eating_finished.connect(func(_id: StringName) -> void: _set_eating(false))
	Events.food_eaten.connect(_on_food_eaten)
	Events.missions_initialized.connect(_missions.set_missions)
	Events.mission_state_changed.connect(_missions.set_state)
	Events.mission_activated.connect(_on_mission_activated)
	Events.mission_completed.connect(_on_mission_completed)
	Events.mission_text_changed.connect(_missions.set_text)
	Events.mission_pending.connect(_missions.set_pending)
	Events.all_missions_completed.connect(func() -> void: _banner.enqueue("ЖУРНАЛ ЗАДАНИЙ", "ВСЕ ЗАДАНИЯ ВЫПОЛНЕНЫ", "", UIPalette.GREEN, &"success"))
	Events.nav_target_changed.connect(_nav.set_target)
	Events.lighting_mode_changed.connect(_on_lighting_mode_changed)
	Events.alarm_changed.connect(_on_alarm_changed)
	Events.weapon_equipped.connect(_on_weapon_equipped)
	Events.weapon_fired.connect(func(_id: StringName) -> void: _crosshair.kick())
	Events.weapon_ammo_changed.connect(_on_ammo_changed)
	Events.weapon_reload_started.connect(_ammo.start_reload)
	Events.weapon_reload_finished.connect(_ammo.finish_reload)
	Events.weapon_hit.connect(func(_t: Node, killed: bool) -> void: _crosshair.show_hit(killed))
	Events.wave_started.connect(_on_wave_started)
	Events.enemy_count_changed.connect(_wave.set_counts)
	Events.all_waves_spawned.connect(func() -> void: _notes.push("Все волны вторжения на борту. Добейте оставшиеся ключи!", &"warning"))
	Events.all_enemies_defeated.connect(_on_all_enemies_defeated)
	Events.notify.connect(_notes.push)
	Events.ship_announcement.connect(func(text: String, _voice: StringName) -> void: _subs.say(text))
	Events.hud_visibility_requested.connect(_on_visibility_requested)
	Events.cutscene_started.connect(_on_cutscene_started)
	Events.cutscene_finished.connect(_on_cutscene_finished)
	Events.breaker_minigame_opened.connect(func() -> void:
		_in_minigame = true
		_update_visibility())
	Events.breaker_minigame_closed.connect(func(_ok: bool) -> void:
		_in_minigame = false
		_update_visibility())
	Events.game_over.connect(_on_game_over)
	Events.game_won.connect(_on_game_won)


func _on_alarm_changed(active: bool) -> void:
	_alarm_target = 1.0 if active else 0.0
	set_process(true)


func _on_visibility_requested(v: bool) -> void:
	_visible_requested = v
	_update_visibility()


func _on_cutscene_started(_id: StringName) -> void:
	_in_cutscene = true
	_update_visibility()


func _on_cutscene_finished(_id: StringName) -> void:
	_in_cutscene = false
	_update_visibility()


func _on_game_won() -> void:
	_in_cutscene = true
	_update_visibility()


func _on_stat_changed(stat: StringName, value: float, max_value: float) -> void:
	var bar: UIStatBar = _bars.get(stat)
	if bar != null:
		bar.set_value(value, max_value)


func _on_stat_critical(stat: StringName, is_critical: bool) -> void:
	var bar: UIStatBar = _bars.get(stat)
	if bar != null:
		bar.set_critical(is_critical)
	match stat:
		&"oxygen":
			_oxygen_target = 1.0 if is_critical else 0.0
		&"health":
			_heart_target = 1.0 if is_critical else 0.0
	set_process(true)


func _on_player_damaged(amount: float, source_position: Vector3, kind: StringName) -> void:
	# 1.0 = a 25 HP blow; key rams always read as a solid hit (same rule as GPPlayer.hit_impact).
	var impact := amount / 25.0
	if kind == &"key":
		impact = maxf(impact, KEY_HIT_IMPACT)
	_damage_amt = clampf(_damage_amt + 0.35 + impact * 0.5, 0.0, 1.0)
	if kind == &"suffocation":
		_fx_mat.set_shader_parameter(&"damage_color", Color(0.15, 0.35, 1.0))
	else:
		_fx_mat.set_shader_parameter(&"damage_color", Color(1.0, 0.08, 0.06))
	_damage.add_hit(source_position, impact * 25.0)
	_shake = maxf(_shake, clampf(impact, 0.3, 1.0) * 0.3)
	set_process(true)


func _on_player_healed(amount: float) -> void:
	if amount >= 1.0:
		_show_gain(&"health", "+%d" % roundi(amount), UIPalette.GREEN)


func _on_food_eaten(_food_id: StringName, hunger_restored: float) -> void:
	_show_gain(&"hunger", "+%d" % roundi(hunger_restored), UIPalette.ORANGE)


func _show_gain(stat: StringName, text: String, col: Color) -> void:
	var bar: UIStatBar = _bars.get(stat)
	if bar == null:
		return
	_gain.text = text
	_gain.add_theme_color_override("font_color", col)
	var start := bar.global_position - _safe.global_position + Vector2(bar.size.x + 10.0, 8.0)
	_gain.position = start
	_gain.visible = true
	_gain.modulate.a = 1.0
	var tw := _gain.create_tween().set_parallel(true)
	tw.tween_property(_gain, "position:y", start.y - 22.0, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_gain, "modulate:a", 0.0, 1.1).set_delay(0.4)


func _on_room_changed(room_id: StringName, room_name: String) -> void:
	if room_id == _last_room or room_name.is_empty():
		return
	_last_room = room_id
	_room.text = "—  " + room_name.to_upper() + "  —"
	_room.visible = true
	_room.modulate.a = 0.0
	var tw := _room.create_tween()
	tw.tween_property(_room, "modulate:a", 1.0, 0.35)
	tw.tween_interval(1.8)
	tw.tween_property(_room, "modulate:a", 0.0, 0.6)
	tw.tween_callback(_room.hide)


func _on_mission_activated(mission_id: StringName, title: String) -> void:
	_missions.set_state(mission_id, UIMissionPanel.STATE_ACTIVE)
	_missions.set_title(mission_id, title)
	_banner.enqueue("НОВОЕ ЗАДАНИЕ", title, "", UIPalette.ORANGE, &"diamond")
	UIPalette.sfx(&"mission_new")


func _on_mission_completed(mission_id: StringName, title: String) -> void:
	_missions.set_state(mission_id, UIMissionPanel.STATE_DONE)
	_banner.enqueue("ЗАДАНИЕ ВЫПОЛНЕНО", title, "", UIPalette.GREEN, &"check", 2.0)
	UIPalette.sfx(&"mission_complete")


func _on_lighting_mode_changed(mode: StringName) -> void:
	_alarm_target = 1.0 if mode == &"blackout" or mode == &"alarm" else 0.0
	set_process(true)


func _on_weapon_equipped(_weapon_id: StringName) -> void:
	_weapon = true
	_crosshair.set_weapon_mode(true)
	_ammo.visible = true
	_ammo.modulate.a = 0.0
	_ammo.create_tween().tween_property(_ammo, "modulate:a", 1.0, 0.4)


func _on_ammo_changed(in_mag: int, mag_size: int, reserve: int) -> void:
	_ammo.set_ammo(in_mag, mag_size, reserve)
	if not _ammo.visible and _weapon:
		_ammo.visible = true


func _on_wave_started(wave_index: int, wave_total: int, spawn_count: int) -> void:
	_wave.set_wave(wave_index, wave_total)
	var sub := "+%d %s" % [spawn_count, _keys_word(spawn_count)]
	var kicker := "ПОСЛЕДНЯЯ ВОЛНА" if wave_index >= wave_total else "ВТОРЖЕНИЕ"
	_banner.enqueue(kicker, "ВОЛНА %d/%d" % [wave_index, wave_total], sub, UIPalette.RED, &"key", 1.6)


func _on_all_enemies_defeated() -> void:
	_wave.set_cleared()
	_banner.enqueue("ТРЕВОГА СНЯТА", "УГРОЗА УСТРАНЕНА", "", UIPalette.GREEN, &"success", 2.6)


func _on_game_over(_reason: StringName) -> void:
	_game_over = true
	_prompt.hide_prompt()
	_update_visibility()


func _set_eating(on: bool) -> void:
	_eating = on
	_crosshair.visible = not on


func _update_visibility() -> void:
	var want := _visible_requested and not _in_cutscene and not _in_minigame and not _game_over
	if want == _root.visible and (_root.modulate.a >= 1.0 or not want):
		return
	var tw := _root.create_tween()
	if want:
		_root.visible = true
		tw.tween_property(_root, "modulate:a", 1.0, 0.3)
	else:
		tw.tween_property(_root, "modulate:a", 0.0, 0.25)
		tw.tween_callback(_root.hide)


static func _keys_word(n: int) -> String:
	var n10 := n % 10
	var n100 := n % 100
	if n10 == 1 and n100 != 11:
		return "ключ"
	if n10 >= 2 and n10 <= 4 and (n100 < 12 or n100 > 14):
		return "ключа"
	return "ключей"


# ============================================================================ per-frame (only while needed)

func _process(delta: float) -> void:
	var busy := false
	if Settings.show_fps:
		_fps_timer -= delta
		if _fps_timer <= 0.0:
			_fps_timer = 0.5
			_fps.text = "%d FPS" % roundi(Engine.get_frames_per_second())
		busy = true
	_damage_amt = maxf(_damage_amt - delta * 1.6, 0.0)
	_oxygen_amt = move_toward(_oxygen_amt, _oxygen_target, delta * 0.8)
	_alarm_amt = move_toward(_alarm_amt, _alarm_target, delta * 1.5)
	_heart_amt = move_toward(_heart_amt, _heart_target, delta * 1.5)
	var any_fx := _damage_amt > 0.0 or _oxygen_amt > 0.0 or _alarm_amt > 0.0 or _heart_amt > 0.0
	_fx.visible = any_fx
	if any_fx:
		_fx_mat.set_shader_parameter(&"damage", _damage_amt)
		_fx_mat.set_shader_parameter(&"oxygen", _oxygen_amt)
		_fx_mat.set_shader_parameter(&"alarm", _alarm_amt)
		_fx_mat.set_shader_parameter(&"heartbeat", _heart_amt)
		busy = true
	if _oxygen_target > 0.0 or _alarm_target > 0.0 or _heart_target > 0.0:
		busy = true
	if _shake > 0.0:
		_shake = maxf(_shake - delta, 0.0)
		var k := _shake * 26.0
		_safe.position = _safe_base + Vector2(randf_range(-k, k), randf_range(-k, k)) * 0.35
		if _shake <= 0.0:
			_safe.position = _safe_base
		busy = true
	if not busy:
		set_process(false)


# ============================================================================ test helpers

## Shows/hides the mission list (also bound to the `toggle_missions` action).
func toggle_missions() -> void:
	_missions.toggle()
	UIPalette.sfx(&"ui_toggle")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_missions"):
		toggle_missions()
		get_viewport().set_input_as_handled()
