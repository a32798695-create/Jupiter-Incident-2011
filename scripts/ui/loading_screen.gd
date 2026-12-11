class_name UILoadingScreen
extends Control
## Loading screen shown by SceneLoader during threaded scene loads:
## space backdrop + procedural gas giant, logo, rotating Russian tips,
## animated progress bar and spinner. Driven by SceneLoader:
##   show_screen(target_path) / set_progress(0..1) / hide_screen() (awaitable).

const TIPS: PackedStringArray = [
	"Следите за кислородом: во время аварии его хватит меньше чем на полторы минуты.",
	"Еда восстанавливает сытость. Ищите тюбики и рационы в жилом отсеке и на складе.",
	"Удерживайте кнопку действия, чтобы работать с консолями корабля.",
	"Аномальному ключу хватает двух попаданий из бластера.",
	"Светящаяся дорожка на полу всегда ведёт к следующей цели.",
	"В темноте фонарик включается сам, но он расходует энергию.",
	"Не стойте на месте: ключи атакуют с разгона и отлетают после удара.",
	"Перезаряжайтесь заранее — в разгар волны на это не будет времени.",
	"Список заданий сворачивается кнопкой в углу экрана.",
	"Волны прибывают по времени, а не по числу уничтоженных ключей.",
	"Чувствительность обзора и размер сенсорных кнопок меняются в настройках.",
]

const SUBTITLES := {
	"res://scenes/main/main_menu.tscn": "Главное меню",
	"res://scenes/cutscenes/cutscene_launch.tscn": "Космодром. Подготовка к старту",
	"res://scenes/game/game.tscn": "Борт корабля. Курс — Юпитер",
	"res://scenes/cutscenes/cutscene_finale.tscn": "Курс — Земля",
}

const TIP_INTERVAL := 4.5

var _bar: UIProgressBarFx
var _percent: Label
var _status: Label
var _tip: Label
var _tip_box: Control
var _spinner: Control
var _planet: ColorRect
var _backdrop: TextureRect
var _tip_index: int = -1
var _tip_time: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = load(UIPalette.THEME_PATH) as Theme
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.004, 0.008, 0.018)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	_backdrop = TextureRect.new()
	_backdrop.texture = load("res://assets/textures/sky/nebula_panorama.png") as Texture2D
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.modulate = Color(0.75, 0.8, 0.95, 0.9)
	add_child(_backdrop)

	_planet = ColorRect.new()
	_planet.set_anchors_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ui/shaders/gas_giant_limb.gdshader") as Shader
	_planet.material = mat
	add_child(_planet)

	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0.82))
	grad.set_color(1, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0.5)
	gt.fill_to = Vector2(0.75, 0.5)
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 72)
	margin.add_theme_constant_override("margin_top", 64)
	margin.add_theme_constant_override("margin_bottom", 48)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	var logo := Label.new()
	logo.text = "JUPITER INCIDENT"
	logo.theme_type_variation = &"TitleLabel"
	logo.add_theme_font_size_override("font_size", 52)
	col.add_child(logo)
	var year := Label.new()
	year.text = "2 0 1 1"
	year.theme_type_variation = &"HeaderLabel"
	year.add_theme_color_override("font_color", UIPalette.ORANGE)
	year.add_theme_color_override("font_shadow_color", UIPalette.with_alpha(UIPalette.ORANGE, 0.35))
	year.add_theme_font_size_override("font_size", 28)
	col.add_child(year)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_tip_box = VBoxContainer.new()
	_tip_box.custom_minimum_size = Vector2(0, 92)
	col.add_child(_tip_box)
	var tip_head := Label.new()
	tip_head.text = "СОВЕТ"
	tip_head.theme_type_variation = &"AccentLabel"
	tip_head.add_theme_font_size_override("font_size", 16)
	_tip_box.add_child(tip_head)
	_tip = Label.new()
	_tip.theme_type_variation = &"BodyLabel"
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.custom_minimum_size = Vector2(560, 0)
	_tip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_tip_box.add_child(_tip)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	_spinner = Control.new()
	_spinner.custom_minimum_size = Vector2(30, 30)
	_spinner.draw.connect(_draw_spinner)
	row.add_child(_spinner)
	_status = Label.new()
	_status.theme_type_variation = &"SubHeaderLabel"
	_status.text = "ЗАГРУЗКА"
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_status)
	_percent = Label.new()
	_percent.theme_type_variation = &"SubHeaderLabel"
	_percent.add_theme_color_override("font_color", UIPalette.CYAN)
	_percent.text = "0%"
	row.add_child(_percent)

	_bar = UIProgressBarFx.new()
	_bar.custom_minimum_size = Vector2(0, 18)
	col.add_child(_bar)


func show_screen(target_path: String) -> void:
	_status.text = "ЗАГРУЗКА  ·  " + String(SUBTITLES.get(target_path, "Подготовка")).to_upper()
	_bar.value = 0.0
	_bar.snap()
	_percent.text = "0%"
	_next_tip()
	_layout_planet()
	modulate.a = 0.0
	visible = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.3)


func hide_screen() -> void:
	if not visible:
		return
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.3)
	await tw.finished
	visible = false


func set_progress(p: float) -> void:
	_bar.value = clampf(p, 0.0, 1.0)


func get_displayed_progress() -> float:
	return _bar.displayed


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	_tip_time += delta
	if _tip_time >= TIP_INTERVAL:
		_next_tip()
	_percent.text = "%d%%" % roundi(_bar.displayed * 100.0)
	_spinner.queue_redraw()
	_backdrop.position.x = -18.0 + sin(_time * 0.05) * 18.0


func _next_tip() -> void:
	_tip_time = 0.0
	var idx := randi() % TIPS.size()
	if idx == _tip_index:
		idx = (idx + 1) % TIPS.size()
	_tip_index = idx
	_tip.text = TIPS[idx]
	_tip_box.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_tip_box, "modulate:a", 1.0, 0.45)


func _layout_planet() -> void:
	var s := get_viewport_rect().size
	var mat := _planet.material as ShaderMaterial
	if s.y > 0.0:
		mat.set_shader_parameter(&"aspect", s.x / s.y)
		mat.set_shader_parameter(&"center", Vector2(s.x / s.y - 0.25, 1.42))


func _draw_spinner() -> void:
	var c := _spinner.size * 0.5
	var r := minf(c.x, c.y) - 3.0
	var a := _time * 4.2
	_spinner.draw_arc(c, r, a, a + PI * 0.9, 24, UIPalette.CYAN, 3.0, true)
	_spinner.draw_arc(c, r, a + PI, a + PI * 1.35, 12, UIPalette.with_alpha(UIPalette.ORANGE, 0.9), 3.0, true)
	_spinner.draw_arc(c, r * 0.5, -a * 1.6, -a * 1.6 + PI * 1.2, 16, UIPalette.with_alpha(UIPalette.CYAN, 0.6), 2.0, true)
