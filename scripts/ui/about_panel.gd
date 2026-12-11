class_name UIAboutPanel
extends Control
## «ОБ ИГРЕ»: description, controls, credits (CC BY 4.0 models, OFL fonts,
## Godot MIT licence). Emits `closed` and frees itself on close().

signal closed

const B := preload("res://scripts/ui/menu_builder.gd")

const ABOUT_BBCODE := """[font_size=22][color=#e8f4ff]2011 год. Экспедиционный корабль стартует с Земли к Юпитеру. Автопилот ведёт судно по курсу, а вы следите за системами корабля… пока на орбите газового гиганта не случается то, чего не ожидал никто.[/color][/font_size]

Выживайте: следите за [color=#ff4f64]здоровьем[/color], [color=#ffad33]голодом[/color], [color=#39d7ff]кислородом[/color] и [color=#ffe14d]энергией[/color], выполняйте задания бортового журнала и отбейте нашествие аномальных ключей.

[color=#39d7ff][b]УПРАВЛЕНИЕ[/b][/color]
[color=#8fa8c0]Сенсорный экран:[/color] левый джойстик — движение, правая половина экрана — обзор, кнопки справа — огонь (можно вести прицел, не отпуская), перезарядка, прыжок, действие.
[color=#8fa8c0]Клавиатура и мышь:[/color] WASD — движение, мышь — обзор, ЛКМ — огонь, E — действие, R — перезарядка, Shift — бег, Пробел — прыжок, L — фонарик, Tab — задания, Esc — пауза.

[color=#39d7ff][b]АВТОРЫ И БЛАГОДАРНОСТИ[/b][/color]
[color=#ffad33]3D-модели[/color] (Sketchfab, лицензия Creative Commons Attribution 4.0 — creativecommons.org/licenses/by/4.0):
 • «ROCKET» — автор Ret.ouchs
 • «Jupiter» — автор SebastianSosnowski
 • «Earth» — автор AirStudios
 • «Key model 2011 Jupiter incident» — автор Mango99990
[color=#8fa8c0]Модели адаптированы для игры: масштаб, центрирование, уровни детализации, сжатие текстур.[/color]

[color=#ffad33]Шрифты[/color] (SIL Open Font License 1.1):
 • Russo One © Jovanny Lemonad
 • Exo 2 © The Exo 2 Project Authors

[color=#ffad33]Голос обратного отсчёта[/color]: синтезирован ElevenLabs.

[color=#ffad33]Движок[/color]: Godot Engine — godotengine.org (лицензия MIT).
"""

var _panel: PanelContainer
var _closing: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if theme == null:
		theme = load(UIPalette.THEME_PATH) as Theme
	add_child(B.backdrop(0.66))
	var vs := get_viewport_rect().size
	_panel = B.dialog(Vector2(minf(980.0, vs.x - 60.0), minf(630.0, vs.y - 40.0)))
	add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	_panel.add_child(col)
	var head := B.header("ОБ ИГРЕ", &"info")
	var ver := B.label("JUPITER INCIDENT 2011  ·  v" + str(ProjectSettings.get_setting("application/config/version", "1.0")), &"SmallLabel", 15)
	head.add_child(ver)
	var close_btn := B.button("", &"close", &"FlatButton", 48.0, 22.0)
	close_btn.custom_minimum_size = Vector2(52, 48)
	close_btn.sound_press = &""
	close_btn.pressed.connect(close)
	head.add_child(close_btn)
	col.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	scroll.add_child(body)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.selection_enabled = false
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.mouse_filter = Control.MOUSE_FILTER_PASS
	rt.text = ABOUT_BBCODE
	body.add_child(rt)

	var lic_btn := B.button("ЛИЦЕНЗИЯ GODOT ENGINE", &"chevron_right", &"FlatButton", 48.0, 18.0)
	lic_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	body.add_child(lic_btn)
	var lic := Label.new()
	lic.theme_type_variation = &"SmallLabel"
	lic.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lic.text = "Godot Engine\n" + Engine.get_license_text()
	lic.visible = false
	body.add_child(lic)
	lic_btn.pressed.connect(func() -> void: lic.visible = not lic.visible)

	var foot := HBoxContainer.new()
	col.add_child(foot)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	var back := B.button("НАЗАД", &"back", &"", 56.0, 22.0)
	back.custom_minimum_size.x = 220.0
	back.sound_press = &""
	back.pressed.connect(close)
	foot.add_child(back)
	back.call_deferred(&"grab_focus")
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)
	B.animate_in(_panel)
	UIPalette.sfx(&"ui_open")


func close() -> void:
	if _closing:
		return
	_closing = true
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
