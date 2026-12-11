class_name UISettingsMenu
extends Control
## ============================================================================
##  Settings overlay (res://scenes/main/settings_menu.tscn), reusable from the
##  main menu and the pause menu (works while the tree is paused).
##  Tabs Графика / Управление / Звук; every change is applied immediately and
##  saved (Settings.set_value). Emits `closed` and frees itself on close().
## ============================================================================

signal closed

const B := preload("res://scripts/ui/menu_builder.gd")

var _controls: Dictionary = {}     # key -> control (for refresh)
var _value_labels: Dictionary = {}
var _quality_group: ButtonGroup
var _fps_group: ButtonGroup
var _panel: PanelContainer
var _closing: bool = false
var _refreshing: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if theme == null:
		theme = load(UIPalette.THEME_PATH) as Theme
	_build()
	_refresh()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)
	B.animate_in(_panel)
	UIPalette.sfx(&"ui_open")


func close() -> void:
	if _closing:
		return
	_closing = true
	Settings.save_settings()
	UIPalette.sfx(&"ui_back")
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func() -> void:
		closed.emit()
		queue_free())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


# ============================================================================ build

func _build() -> void:
	add_child(B.backdrop(0.66))
	var vs := get_viewport_rect().size
	_panel = B.dialog(Vector2(minf(1060.0, vs.x - 60.0), minf(620.0, vs.y - 40.0)))
	add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	_panel.add_child(col)

	var head := B.header("НАСТРОЙКИ", &"gear")
	var close_btn := B.button("", &"close", &"FlatButton", 48.0, 22.0)
	close_btn.custom_minimum_size = Vector2(52, 48)
	close_btn.sound_press = &""
	close_btn.pressed.connect(close)
	head.add_child(close_btn)
	col.add_child(head)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.tab_alignment = TabBar.ALIGNMENT_LEFT
	col.add_child(tabs)
	tabs.tab_changed.connect(func(_t: int) -> void: UIPalette.sfx(&"ui_toggle"))

	var gfx := _tab(tabs, "ГРАФИКА", &"display")
	_quality_group = ButtonGroup.new()
	var q_row := HBoxContainer.new()
	q_row.add_theme_constant_override("separation", 8)
	for i in Settings.QUALITY_NAMES.size():
		var sb := _segment(Settings.QUALITY_NAMES[i], _quality_group)
		sb.pressed.connect(_on_quality.bind(i))
		q_row.add_child(sb)
		_controls["quality_%d" % i] = sb
	_row(gfx, "Качество графики", "Разрешение, сглаживание, тени и эффекты", q_row)
	_fps_group = ButtonGroup.new()
	var f_row := HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 8)
	for v in Settings.FPS_LIMIT_OPTIONS:
		var sb := _segment("БЕЗ ОГР." if v == 0 else str(v), _fps_group)
		sb.pressed.connect(_on_fps.bind(v))
		f_row.add_child(sb)
		_controls["fps_%d" % v] = sb
	_row(gfx, "Ограничение кадров", "30 кадров/с экономит заряд батареи", f_row)
	_row(gfx, "Показывать FPS", "Счётчик кадров в верхней части экрана", _check(&"show_fps"))

	var ctl := _tab(tabs, "УПРАВЛЕНИЕ", &"touch" if InputHub.touch_enabled else &"gamepad")
	_row(ctl, "Чувствительность обзора", "Скорость поворота камеры", _slider(&"look_sensitivity", 0.2, 3.0, 0.05, "%.2f×"))
	_row(ctl, "Инвертировать ось Y", "Вверх-вниз наоборот", _check(&"invert_y"))
	_row(ctl, "Помощь в прицеливании", "Лёгкое притяжение прицела к ключам", _check(&"aim_assist"))
	_row(ctl, "Вибрация", "Отдача при выстрелах и попаданиях", _check(&"haptics_enabled"))
	_row(ctl, "Прозрачность кнопок", "Сенсорное управление", _slider(&"touch_opacity", 0.2, 1.0, 0.05, "pct"))
	_row(ctl, "Размер кнопок", "Сенсорное управление", _slider(&"touch_scale", 0.7, 1.4, 0.05, "pct"))

	var snd := _tab(tabs, "ЗВУК", &"volume")
	_row(snd, "Общая громкость", "", _slider(&"master_volume", 0.0, 1.0, 0.01, "pct"))
	_row(snd, "Музыка", "", _slider(&"music_volume", 0.0, 1.0, 0.01, "pct"))
	_row(snd, "Эффекты", "Выстрелы, шаги, интерфейс, окружение", _slider(&"sfx_volume", 0.0, 1.0, 0.01, "pct"))
	_row(snd, "Голос", "Бортовой компьютер и отсчёт", _slider(&"voice_volume", 0.0, 1.0, 0.01, "pct"))

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	col.add_child(foot)
	var reset := B.button("СБРОСИТЬ ПО УМОЛЧАНИЮ", &"restart", &"FlatButton", 52.0, 22.0)
	reset.pressed.connect(_on_reset)
	foot.add_child(reset)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	var done := B.button("ГОТОВО", &"check", &"PrimaryButton", 56.0, 22.0)
	done.custom_minimum_size.x = 220.0
	done.sound_press = &""
	done.pressed.connect(close)
	foot.add_child(done)
	done.call_deferred(&"grab_focus")


func _tab(tabs: TabContainer, title: String, icon: StringName) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	tabs.add_child(scroll)
	tabs.set_tab_icon(tabs.get_tab_count() - 1, UIIcons.get_icon(icon, 22.0))
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	scroll.add_child(box)
	return box


func _row(parent: VBoxContainer, title: String, desc: String, control: Control) -> void:
	if parent.get_child_count() > 0:
		var sep := HSeparator.new()
		sep.modulate.a = 0.35
		parent.add_child(sep)
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 62)
	row.add_theme_constant_override("separation", 24)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override("separation", 0)
	texts.add_child(B.label(title, &"BodyLabel", 21))
	if not desc.is_empty():
		texts.add_child(B.label(desc, &"SmallLabel", 15))
	row.add_child(texts)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	parent.add_child(row)


func _segment(text: String, group: ButtonGroup) -> UIJuicyButton:
	var b := B.button(text, &"", &"SegmentButton", 48.0)
	b.toggle_mode = true
	b.button_group = group
	b.custom_minimum_size.x = 132.0
	b.sound_press = &"ui_toggle"
	return b


func _check(key: StringName) -> CheckButton:
	var c := CheckButton.new()
	c.custom_minimum_size = Vector2(96, 48)
	c.toggled.connect(func(on: bool) -> void:
		if _refreshing:
			return
		UIPalette.sfx(&"ui_toggle")
		Settings.set_value(key, on))
	_controls[key] = c
	return c


func _slider(key: StringName, min_v: float, max_v: float, step: float, fmt: String) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.custom_minimum_size = Vector2(330, 44)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(s)
	var v := B.label("", &"SubHeaderLabel", 19)
	v.custom_minimum_size = Vector2(76, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_color_override("font_color", UIPalette.CYAN)
	box.add_child(v)
	s.value_changed.connect(func(val: float) -> void:
		v.text = _fmt(val, fmt)
		if not _refreshing:
			Settings.set_value(key, val))
	s.drag_ended.connect(func(_changed: bool) -> void: UIPalette.sfx(&"ui_toggle"))
	_controls[key] = s
	_value_labels[key] = [v, fmt]
	return box


func _fmt(val: float, fmt: String) -> String:
	if fmt == "pct":
		return "%d%%" % roundi(val * 100.0)
	return fmt % val


# ============================================================================ state

func _refresh() -> void:
	_refreshing = true
	for i in Settings.QUALITY_NAMES.size():
		(_controls["quality_%d" % i] as Button).button_pressed = i == Settings.quality
	for v in Settings.FPS_LIMIT_OPTIONS:
		(_controls["fps_%d" % v] as Button).button_pressed = v == Settings.fps_limit
	for key in [&"show_fps", &"invert_y", &"aim_assist", &"haptics_enabled"]:
		(_controls[key] as CheckButton).button_pressed = bool(Settings.get(key))
	for key in [&"look_sensitivity", &"touch_opacity", &"touch_scale", &"master_volume", &"music_volume", &"sfx_volume", &"voice_volume"]:
		var s := _controls[key] as HSlider
		s.value = float(Settings.get(key))
		var lv: Array = _value_labels[key]
		(lv[0] as Label).text = _fmt(s.value, String(lv[1]))
	_refreshing = false


func _on_quality(level: int) -> void:
	if not _refreshing:
		Settings.set_quality(level)


func _on_fps(v: int) -> void:
	if not _refreshing:
		Settings.set_value(&"fps_limit", v)


func _on_reset() -> void:
	Settings.reset_to_defaults()
	_refresh()
	UIPalette.sfx(&"ui_toggle")
