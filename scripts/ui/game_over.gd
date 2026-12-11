class_name UIGameOver
extends CanvasLayer
## Death screen (layer 60, always processing). Shows itself on
## Events.game_over(reason): blurred red backdrop, «ВЫ ПОГИБЛИ», the reason,
## run stats and «ПОВТОРИТЬ» (from the checkpoint) / «ГЛАВНОЕ МЕНЮ».

const B := preload("res://scripts/ui/menu_builder.gd")
const BACKDROP_SHADER := preload("res://ui/shaders/pause_backdrop.gdshader")
const TITLE_SHADER := preload("res://ui/shaders/title_holo.gdshader")
const GLOW_SHADER := preload("res://ui/shaders/msdf_glow.gdshader")

const REASONS := {
	&"suffocation": ["Кислород закончился. Вы задохнулись.", &"oxygen"],
	&"keys": ["Ключи добрались до вас.", &"key"],
	&"starvation": ["Вы умерли от голода.", &"hunger"],
}
const DEFAULT_REASON := ["Миссия провалена.", &"skull"]

var is_shown: bool = false

var _root: Control
var _backdrop_mat: ShaderMaterial
var _icon: TextureRect
var _title: Control
var _reason: Label
var _stats_row: HBoxContainer
var _buttons_row: HBoxContainer
var _buttons: Array[UIJuicyButton] = []
var _leaving: bool = false


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	Events.game_over.connect(_on_game_over)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_shown:
		_on_main_menu()


## Shows the screen immediately (also usable from tests).
func show_game_over(reason: StringName) -> void:
	if is_shown:
		return
	is_shown = true
	var r: Array = REASONS.get(reason, DEFAULT_REASON)
	_reason.text = String(r[0])
	_icon.texture = UIIcons.get_icon(r[1], 60.0)
	_fill_stats()
	if GameState.phase != GameState.Phase.GAME_OVER:
		GameState.set_phase(GameState.Phase.GAME_OVER)
	InputHub.set_mouse_captured(false)
	Events.hud_visibility_requested.emit(false)
	Events.touch_controls_visibility_requested.emit(false)
	AudioManager.stop_music(2.5)
	get_tree().paused = true
	_root.visible = true
	_animate_in()


func _on_game_over(reason: StringName) -> void:
	if is_shown:
		return
	# Let the death land (camera fall, sound) before the screen takes over.
	await get_tree().create_timer(0.7, true, false, true).timeout
	show_game_over(reason)


# ============================================================================ build

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = load(UIPalette.THEME_PATH) as Theme
	add_child(_root)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop_mat = ShaderMaterial.new()
	_backdrop_mat.shader = BACKDROP_SHADER
	_backdrop_mat.set_shader_parameter(&"tint", Color(0.16, 0.0, 0.015))
	_backdrop_mat.set_shader_parameter(&"darken", 0.62)
	_backdrop_mat.set_shader_parameter(&"desaturate", 0.75)
	_backdrop_mat.set_shader_parameter(&"blur_lod", 3.0)
	backdrop.material = _backdrop_mat
	_root.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 14)
	center.add_child(col)

	_icon = TextureRect.new()
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_icon.modulate = UIPalette.RED
	_icon.custom_minimum_size = Vector2(60, 60)
	col.add_child(_icon)
	_title = _make_title("ВЫ ПОГИБЛИ", 92)
	col.add_child(_title)
	_reason = B.label("", &"BodyLabel", 26)
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reason.add_theme_color_override("font_color", Color(1.0, 0.86, 0.84))
	col.add_child(_reason)

	var spacer := Control.new()
	spacer.custom_minimum_size.y = 10.0
	col.add_child(spacer)
	_stats_row = HBoxContainer.new()
	_stats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_stats_row.add_theme_constant_override("separation", 14)
	col.add_child(_stats_row)
	var spacer2 := Control.new()
	spacer2.custom_minimum_size.y = 16.0
	col.add_child(spacer2)

	_buttons_row = HBoxContainer.new()
	_buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons_row.add_theme_constant_override("separation", 18)
	col.add_child(_buttons_row)
	_add_button("ПОВТОРИТЬ", &"restart", &"BigMenuButtonPrimary", _on_retry)
	_add_button("ГЛАВНОЕ МЕНЮ", &"home", &"BigMenuButton", _on_main_menu)


func _make_title(text: String, font_size: int) -> Control:
	# MarginContainer stacks the glow copy under the real label and reports
	# their shaped size to the parent VBox.
	var holder := MarginContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := UIPalette.font(UIPalette.FONT_TITLE_WIDE)
	var glow := _plain_label(text, font, font_size)
	var gm := ShaderMaterial.new()
	gm.shader = GLOW_SHADER
	gm.set_shader_parameter(&"glow_color", UIPalette.RED)
	gm.set_shader_parameter(&"intensity", 1.0)
	glow.material = gm
	holder.add_child(glow)
	var main := _plain_label(text, font, font_size)
	var tm := ShaderMaterial.new()
	tm.shader = TITLE_SHADER
	tm.set_shader_parameter(&"color_top", Color(1.0, 0.93, 0.9))
	tm.set_shader_parameter(&"color_bottom", Color(1.0, 0.3, 0.27))
	main.material = tm
	holder.add_child(main)
	main.resized.connect(func() -> void: tm.set_shader_parameter(&"text_height", main.size.y))
	return holder


static func _plain_label(text: String, font: Font, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_constant_override("outline_size", 0)
	l.add_theme_constant_override("shadow_outline_size", 0)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return l


func _add_button(text: String, icon: StringName, variation: StringName, cb: Callable) -> void:
	var b := B.button(text, icon, variation, 68.0, 28.0)
	b.custom_minimum_size.x = 330.0
	b.pressed.connect(cb)
	_buttons_row.add_child(b)
	_buttons.append(b)


func _fill_stats() -> void:
	for c in _stats_row.get_children():
		c.queue_free()
	var st: Dictionary = GameState.run_stats
	_add_stat("ВРЕМЯ", UIPalette.format_time(float(st.get("time_sec", 0.0))), &"clock")
	_add_stat("КЛЮЧЕЙ УНИЧТОЖЕНО", str(int(st.get("keys_killed", 0))), &"key")
	_add_stat("СЪЕДЕНО", str(int(st.get("food_eaten", 0))), &"eat")
	var fired := int(st.get("shots_fired", 0))
	if fired > 0:
		_add_stat("ТОЧНОСТЬ", "%d%%" % roundi(100.0 * float(st.get("shots_hit", 0)) / float(fired)), &"fire")


func _add_stat(caption: String, value: String, icon: StringName) -> void:
	var card := PanelContainer.new()
	card.theme_type_variation = &"CardPanel"
	card.custom_minimum_size = Vector2(170, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	v.add_child(top)
	var ic := TextureRect.new()
	ic.texture = UIIcons.get_icon(icon, 16.0)
	ic.modulate = UIPalette.TEXT_DIM
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	top.add_child(ic)
	top.add_child(B.label(caption, &"SmallLabel", 13))
	var val := B.label(value, &"HudValue", 30)
	v.add_child(val)
	_stats_row.add_child(card)


func _animate_in() -> void:
	var parts: Array[Control] = [_icon, _title, _reason, _stats_row, _buttons_row]
	for p in parts:
		p.modulate.a = 0.0
	_backdrop_mat.set_shader_parameter(&"amount", 0.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(v: float) -> void: _backdrop_mat.set_shader_parameter(&"amount", v), 0.0, 1.0, 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_icon, "modulate:a", 1.0, 0.4).set_delay(0.2)
	_title.pivot_offset = _title.size * 0.5
	_title.scale = Vector2(1.35, 1.35)
	tw.tween_property(_title, "modulate:a", 1.0, 0.35).set_delay(0.3)
	tw.tween_property(_title, "scale", Vector2.ONE, 0.7).set_delay(0.3).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(_reason, "modulate:a", 1.0, 0.5).set_delay(0.9)
	tw.tween_property(_stats_row, "modulate:a", 1.0, 0.5).set_delay(1.3)
	tw.tween_property(_buttons_row, "modulate:a", 1.0, 0.4).set_delay(1.8)
	tw.chain().tween_callback(_on_intro_done)


func _on_intro_done() -> void:
	UIPalette.sfx(&"ui_open")
	if not InputHub.touch_enabled and not _buttons.is_empty():
		_buttons[0].grab_focus()


# ============================================================================ actions

func _on_retry() -> void:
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
