class_name UIPauseMenu
extends CanvasLayer
## In-game pause menu (layer 50, always processing). Opens on the `pause`
## action, Android «Назад», app pause / focus loss. Never opens during
## cutscenes, overlays, loading, game over or outside the playable phases
## (CRUISE / ORBIT / BLACKOUT / INVASION). Shows the current objective and run
## stats; settings open on top.

signal opened
signal closed

const B := preload("res://scripts/ui/menu_builder.gd")
const SETTINGS_SCENE := "res://scenes/main/settings_menu.tscn"
const BACKDROP_SHADER := preload("res://ui/shaders/pause_backdrop.gdshader")

var is_open: bool = false

var _root: Control
var _backdrop: ColorRect
var _backdrop_mat: ShaderMaterial
var _dialog: PanelContainer
var _buttons: Array[UIJuicyButton] = []
var _obj_title: Label
var _obj_desc: Label
var _stats: Label
var _settings: Control
var _tween: Tween
var _missions: Dictionary = {} # id -> {title, description}
var _active_id: StringName = &""
var _game_over: bool = false
var _in_cutscene: bool = false
var _leaving: bool = false


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	Events.missions_initialized.connect(_on_missions_initialized)
	Events.mission_activated.connect(_on_mission_activated)
	Events.mission_text_changed.connect(_on_mission_text_changed)
	Events.game_over.connect(_on_game_over)
	Events.game_won.connect(_on_game_won)
	Events.cutscene_started.connect(_on_cutscene_started)
	Events.cutscene_finished.connect(_on_cutscene_finished)


func _unhandled_input(event: InputEvent) -> void:
	if _leaving:
		return
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		if is_open:
			resume()
		else:
			open()
	elif is_open and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		resume()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if is_open:
				resume()
			else:
				open()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			open()


## True when the pause menu may open right now.
func can_open() -> bool:
	if is_open or _leaving or _game_over or _in_cutscene:
		return false
	if SceneLoader.is_overlay_active or SceneLoader.is_loading or get_tree().paused:
		return false
	return GameState.phase in [GameState.Phase.CRUISE, GameState.Phase.ORBIT, GameState.Phase.BLACKOUT, GameState.Phase.INVASION]


func open() -> void:
	if not can_open():
		return
	is_open = true
	_refresh_info()
	get_tree().paused = true
	InputHub.set_mouse_captured(false)
	Events.game_paused.emit(true)
	UIPalette.sfx(&"ui_open")
	_root.visible = true
	_dialog.visible = true
	_animate(true)
	if not InputHub.touch_enabled:
		_buttons[0].grab_focus.call_deferred()
	opened.emit()


func resume() -> void:
	if not is_open or _leaving:
		return
	if _settings != null:
		_settings.call(&"close")
		return
	is_open = false
	UIPalette.sfx(&"ui_back")
	_animate(false)
	get_tree().paused = false
	InputHub.set_mouse_captured(true)
	Events.game_paused.emit(false)
	closed.emit()


# ============================================================================ build

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = load(UIPalette.THEME_PATH) as Theme
	add_child(_root)
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop_mat = ShaderMaterial.new()
	_backdrop_mat.shader = BACKDROP_SHADER
	_backdrop.material = _backdrop_mat
	_root.add_child(_backdrop)

	var vs := Vector2(1280, 720)
	_dialog = B.dialog(Vector2(minf(900.0, vs.x - 40.0), 470.0))
	_root.add_child(_dialog)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	_dialog.add_child(col)
	col.add_child(B.header("ПАУЗА", &"pause"))
	var sep := HSeparator.new()
	col.add_child(sep)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(row)
	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	btns.custom_minimum_size.x = 400.0
	row.add_child(btns)
	_add_button(btns, "ПРОДОЛЖИТЬ", &"play", &"PrimaryButton", resume)
	_add_button(btns, "НАСТРОЙКИ", &"gear", &"", _on_settings)
	_add_button(btns, "С КОНТРОЛЬНОЙ ТОЧКИ", &"restart", &"", _on_checkpoint)
	_add_button(btns, "ГЛАВНОЕ МЕНЮ", &"home", &"DangerButton", _on_main_menu)

	var card := PanelContainer.new()
	card.theme_type_variation = &"CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(card)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 8)
	card.add_child(info)
	var k := B.label("ТЕКУЩЕЕ ЗАДАНИЕ", &"SmallLabel", 15)
	k.add_theme_color_override("font_color", UIPalette.CYAN)
	info.add_child(k)
	_obj_title = B.label("", &"SubHeaderLabel", 24)
	_obj_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_obj_title)
	_obj_desc = B.label("", &"BodyLabel", 18)
	_obj_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_obj_desc.add_theme_color_override("font_color", UIPalette.TEXT_DIM)
	_obj_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.add_child(_obj_desc)
	info.add_child(HSeparator.new())
	_stats = B.label("", &"SmallLabel", 16)
	info.add_child(_stats)


func _add_button(parent: Control, text: String, icon: StringName, variation: StringName, cb: Callable) -> void:
	var b := B.button(text, icon, variation, 64.0, 26.0)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pivot_x = 0.0
	if cb == resume:
		b.sound_press = &""
	b.pressed.connect(cb)
	parent.add_child(b)
	_buttons.append(b)


func _animate(show: bool) -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	if show:
		_root.modulate.a = 0.0
		_dialog.pivot_offset = _dialog.size * 0.5
		_dialog.scale = Vector2(0.95, 0.95)
		_backdrop_mat.set_shader_parameter(&"amount", 0.0)
		_tween.tween_property(_root, "modulate:a", 1.0, 0.16)
		_tween.tween_property(_dialog, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tween.tween_method(_set_amount, 0.0, 1.0, 0.25)
	else:
		_tween.tween_property(_root, "modulate:a", 0.0, 0.14)
		_tween.chain().tween_callback(func() -> void: _root.visible = is_open)


func _set_amount(v: float) -> void:
	_backdrop_mat.set_shader_parameter(&"amount", v)


func _refresh_info() -> void:
	var m: Dictionary = _missions.get(_active_id, {})
	_obj_title.text = String(m.get("title", "Нет активных заданий"))
	_obj_desc.text = String(m.get("description", ""))
	var st: Dictionary = GameState.run_stats
	var lines := PackedStringArray()
	lines.append("Время в игре:  %s" % UIPalette.format_time(float(st.get("time_sec", 0.0))))
	if int(st.get("keys_killed", 0)) > 0:
		lines.append("Уничтожено ключей:  %d" % int(st.get("keys_killed", 0)))
	var fired := int(st.get("shots_fired", 0))
	if fired > 0:
		lines.append("Точность:  %d%%" % roundi(100.0 * float(st.get("shots_hit", 0)) / float(fired)))
	_stats.text = "\n".join(lines)


# ============================================================================ actions

func _on_settings() -> void:
	if _settings != null:
		return
	var ps := load(SETTINGS_SCENE) as PackedScene
	if ps == null:
		return
	_settings = ps.instantiate() as Control
	_root.add_child(_settings)
	_settings.connect(&"closed", _on_settings_closed)
	_dialog.visible = false


func _on_settings_closed() -> void:
	_settings = null
	_dialog.visible = true
	B.animate_in(_dialog)
	if not InputHub.touch_enabled:
		_buttons[1].grab_focus()


func _on_checkpoint() -> void:
	if _leaving:
		return
	_leaving = true
	GameState.start_phase_override = GameState.checkpoint_phase
	SceneLoader.change_scene(SceneLoader.GAME)


func _on_main_menu() -> void:
	if _leaving:
		return
	_leaving = true
	SceneLoader.change_scene(SceneLoader.MAIN_MENU)


# ============================================================================ events

func _on_missions_initialized(missions: Array) -> void:
	_missions.clear()
	for m: Variant in missions:
		if m is Dictionary:
			var d: Dictionary = m
			_missions[StringName(str(d.get("id", "")))] = {"title": str(d.get("title", "")), "description": str(d.get("description", ""))}
			if int(d.get("state", 0)) == 1:
				_active_id = StringName(str(d.get("id", "")))


func _on_mission_activated(mission_id: StringName, title: String) -> void:
	_active_id = mission_id
	var d: Dictionary = _missions.get(mission_id, {"title": title, "description": ""})
	d["title"] = title
	_missions[mission_id] = d


func _on_mission_text_changed(mission_id: StringName, title: String, description: String) -> void:
	_missions[mission_id] = {"title": title, "description": description}


func _on_game_over(_reason: StringName) -> void:
	_game_over = true
	_force_close()


func _on_game_won() -> void:
	_game_over = true
	_force_close()


func _on_cutscene_started(_id: StringName) -> void:
	_in_cutscene = true
	_force_close()


func _on_cutscene_finished(_id: StringName) -> void:
	_in_cutscene = false


func _force_close() -> void:
	if not is_open:
		return
	if _settings != null:
		_settings.queue_free()
		_settings = null
	is_open = false
	_root.visible = false
	get_tree().paused = false
	Events.game_paused.emit(false)
	closed.emit()
