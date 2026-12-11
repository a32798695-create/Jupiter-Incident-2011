class_name UIMainMenu
extends Node
## Main menu — the project's main scene.
## Cinematic 3D backdrop (shared space sky, Jupiter lit by a low sun, slow
## camera drift, an occasional distant rocket flyby, faint space dust), a
## holographic animated title and big juicy buttons. Settings / About open as
## panels on top. Android «Назад»: closes the open panel, otherwise press twice
## to quit.

const B := preload("res://scripts/ui/menu_builder.gd")
const TITLE_SHADER := preload("res://ui/shaders/title_holo.gdshader")
const GLOW_SHADER := preload("res://ui/shaders/msdf_glow.gdshader")
const TRAIL_SHADER := preload("res://ui/shaders/axial_trail.gdshader")

const SETTINGS_SCENE := "res://scenes/main/settings_menu.tscn"
const ABOUT_SCENE := "res://scenes/main/about_panel.tscn"
const SKY_MATERIAL := "res://resources/sky/space_sky_material.tres"

const JUPITER_FIT_SIZE := 1750.0
const JUPITER_POSITION := Vector3(470.0, -110.0, -1000.0)
## Direction the sunlight travels (sun to the upper left, slightly behind).
const SUN_DIRECTION := Vector3(0.9, -0.25, 0.35)
const CAMERA_FOV := 45.0
const ROCKET_LENGTH := 40.0
const FLYBY_DURATION := 18.0
const FLYBY_FIRST_DELAY := 9.0
const FLYBY_INTERVAL := Vector2(24.0, 38.0)

const TITLE_FONT_SIZE := 84
const TITLE_LINE_STEP := 76.0
const BUTTON_SIZE := Vector2(410.0, 72.0)
const BUTTON_GAP := 12.0
const MARGIN := Vector4(64.0, 34.0, 44.0, 22.0) # left, top, right, bottom
const BACK_TO_QUIT_WINDOW := 2.2

var _time: float = 0.0
var _env: Environment
var _world: Node3D
var _camera: Camera3D
var _jupiter_spin: Node3D

var _rocket: Node3D
var _rocket_state: int = 0 # 0 idle, 1 loading, 2 ready, 3 failed
var _flyby_wait: float = FLYBY_FIRST_DELAY
var _flyby_t: float = -1.0
var _flyby_from: Vector3
var _flyby_to: Vector3
var _flyby_roll: float = 0.0

var _ui: Control
var _safe: Control
var _title_block: Control
var _title_holders: Array[Control] = []
var _title_mats: Array[ShaderMaterial] = []
var _glow_mats: Array[ShaderMaterial] = []
var _title_labels: Array[Label] = []
var _kicker: Control
var _year_line: ColorRect
var _column: Control
var _buttons: Array[UIJuicyButton] = []
var _footer: Control
var _toast: PanelContainer
var _toast_label: Label
var _toast_tween: Tween
var _panel: Control
var _panel_opener: Control
var _starting: bool = false
var _back_armed_until: float = -1.0

var _glitch_wait: float = 4.5
var _glitch_left: float = 0.0
var _sweep_wait: float = 2.4
var _sweep_t: float = -1.0


func _ready() -> void:
	get_tree().paused = false
	GameState.set_phase(GameState.Phase.MENU)
	InputHub.set_mouse_captured(false)
	_build_world()
	_build_ui()
	_layout()
	_ui.resized.connect(_layout)
	_play_intro()
	AudioManager.play_music(&"music_menu")
	get_tree().create_timer(3.0).timeout.connect(_preload_next_scene)


func _process(delta: float) -> void:
	_time += delta
	_update_camera()
	if _jupiter_spin != null:
		_jupiter_spin.rotate_object_local(Vector3.UP, delta * 0.011)
	_update_flyby(delta)
	_update_title_fx(delta)


func _exit_tree() -> void:
	# Never leave a threaded request dangling (it would leak at exit).
	if _rocket_state == 1:
		ResourceLoader.load_threaded_get(ModelUtil.ROCKET)
		_rocket_state = 3


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and _panel == null:
		get_viewport().set_input_as_handled()


# ============================================================================ 3D world

func _build_world() -> void:
	_world = Node3D.new()
	_world.name = "World"
	add_child(_world)

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var sky_mat := load(SKY_MATERIAL) as Material
	if sky_mat != null:
		sky.sky_material = sky_mat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.36, 0.45, 0.62)
	_env.ambient_light_energy = 0.06
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.05
	_env.glow_enabled = true
	_env.glow_intensity = 0.7
	_env.glow_bloom = 0.06
	_env.glow_hdr_threshold = 0.85
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.06
	_env.adjustment_saturation = 1.08
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = _env
	we.add_to_group(Settings.GROUP_ENVIRONMENT)
	_world.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(SUN_DIRECTION.normalized(), Vector3.UP)
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.shadow_enabled = false
	_world.add_child(sun)

	var jupiter := Node3D.new()
	jupiter.name = "Jupiter"
	jupiter.position = JUPITER_POSITION
	jupiter.rotation_degrees = Vector3(6.0, 0.0, -4.0)
	_world.add_child(jupiter)
	if ResourceLoader.exists(ModelUtil.JUPITER):
		_jupiter_spin = ModelUtil.instance_model(ModelUtil.JUPITER, JUPITER_FIT_SIZE)
		_jupiter_spin.rotation_degrees.y = -35.0
		ModelUtil.set_cast_shadows_recursive(_jupiter_spin, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		jupiter.add_child(_jupiter_spin)

	_camera = Camera3D.new()
	_camera.name = "Camera"
	_camera.fov = CAMERA_FOV
	_camera.near = 1.0
	_camera.far = 6000.0
	_world.add_child(_camera)
	_camera.make_current()
	_update_camera()

	_build_dust()


func _build_dust() -> void:
	var p := GPUParticles3D.new()
	p.name = "SpaceDust"
	p.amount = 90
	p.lifetime = 34.0
	p.preprocess = 34.0
	p.position = Vector3(0.0, 0.0, -230.0)
	p.visibility_aabb = AABB(Vector3(-420.0, -220.0, -320.0), Vector3(840.0, 440.0, 640.0))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(300.0, 140.0, 210.0)
	pm.direction = Vector3(1.0, 0.15, 0.35)
	pm.spread = 35.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 2.6
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	pm.color_ramp = ramp_tex
	pm.color = Color(0.7, 0.86, 1.0, 0.55)
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _radial_texture()
	quad.material = m
	p.draw_pass_1 = quad
	p.add_to_group(Settings.GROUP_PARTICLES)
	_world.add_child(p)


func _update_camera() -> void:
	if _camera == null:
		return
	var intro := ease(clampf(_time / 8.0, 0.0, 1.0), 0.3)
	var drift := Vector3(sin(_time * 0.043) * 16.0, sin(_time * 0.061 + 1.3) * 8.0, sin(_time * 0.029) * 22.0)
	var pos := Vector3(-30.0 * (1.0 - intro), 10.0 * (1.0 - intro), 170.0 * (1.0 - intro)) + drift
	var look := Vector3(70.0 + sin(_time * 0.05) * 12.0, -24.0 + sin(_time * 0.037) * 7.0, -1000.0)
	_camera.look_at_from_position(pos, look, Vector3.UP)
	_camera.rotate_object_local(Vector3.FORWARD, sin(_time * 0.041) * 0.012)


# ---------------------------------------------------------------- rocket flyby

func _update_flyby(delta: float) -> void:
	if _flyby_t >= 0.0:
		_flyby_t += delta / FLYBY_DURATION
		if _flyby_t >= 1.0:
			_flyby_t = -1.0
			_rocket.visible = false
			_flyby_wait = randf_range(FLYBY_INTERVAL.x, FLYBY_INTERVAL.y)
			return
		var dir := (_flyby_to - _flyby_from).normalized()
		_flyby_roll += delta * 0.22
		var b := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, _flyby_roll)
		_rocket.transform = Transform3D(b, _flyby_from.lerp(_flyby_to, _flyby_t))
		return
	_flyby_wait -= delta
	match _rocket_state:
		0:
			if _flyby_wait < 6.0:
				_request_rocket()
		1:
			_poll_rocket()
		2:
			if _flyby_wait <= 0.0:
				_start_flyby()


func _request_rocket() -> void:
	if not ResourceLoader.exists(ModelUtil.ROCKET):
		_rocket_state = 3
		return
	var err := ResourceLoader.load_threaded_request(ModelUtil.ROCKET)
	_rocket_state = 1 if err == OK else 3


func _poll_rocket() -> void:
	var st := ResourceLoader.load_threaded_get_status(ModelUtil.ROCKET)
	if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	if st != ResourceLoader.THREAD_LOAD_LOADED:
		_rocket_state = 3
		return
	var keep := ResourceLoader.load_threaded_get(ModelUtil.ROCKET) # held while instancing
	_build_rocket()
	keep = null
	_rocket_state = 2


func _build_rocket() -> void:
	_rocket = Node3D.new()
	_rocket.name = "FlybyRocket"
	_rocket.visible = false
	_world.add_child(_rocket)
	var model := ModelUtil.instance_model(ModelUtil.ROCKET, ROCKET_LENGTH)
	ModelUtil.set_cast_shadows_recursive(model, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_rocket.add_child(model)
	# Nose is +Y: the plume and the nozzle glow sit at -Y.
	var plume := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(5.5, 52.0)
	plume.mesh = q
	var pmat := ShaderMaterial.new()
	pmat.shader = TRAIL_SHADER
	plume.material_override = pmat
	plume.position = Vector3(0.0, -ROCKET_LENGTH * 0.5 - 25.0, 0.0)
	plume.extra_cull_margin = 16.0
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket.add_child(plume)
	var glow := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(18.0, 18.0)
	glow.mesh = gq
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gm.albedo_texture = _radial_texture()
	gm.albedo_color = Color(1.0, 0.78, 0.5)
	glow.material_override = gm
	glow.position = Vector3(0.0, -ROCKET_LENGTH * 0.5 + 1.0, 0.0)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket.add_child(glow)


func _start_flyby() -> void:
	var depth_a := randf_range(380.0, 470.0)
	var depth_b := depth_a + randf_range(40.0, 160.0)
	_flyby_from = Vector3(-560.0, randf_range(-190.0, -120.0), -depth_a)
	_flyby_to = Vector3(620.0, randf_range(30.0, 110.0), -depth_b)
	_flyby_roll = randf() * TAU
	_flyby_t = 0.0
	_rocket.visible = true
	_update_flyby(0.0)


static func _radial_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 0.5, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t


# ============================================================================ UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UI"
	layer.layer = 5
	add_child(layer)
	_ui = Control.new()
	_ui.name = "Root"
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.theme = load(UIPalette.THEME_PATH) as Theme
	layer.add_child(_ui)
	_ui.add_child(_make_scrim())
	_ui.add_child(_make_vignette())

	_safe = Control.new()
	_safe.name = "Safe"
	_safe.set_anchors_preset(Control.PRESET_FULL_RECT)
	_safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_safe)

	_title_block = _build_title()
	_safe.add_child(_title_block)

	_column = Control.new()
	_column.name = "Buttons"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.add_child(_column)
	_add_button("ИГРАТЬ", &"play", &"BigMenuButtonPrimary", _on_play)
	_add_button("НАСТРОЙКИ", &"gear", &"BigMenuButton", _on_settings)
	_add_button("ОБ ИГРЕ", &"info", &"BigMenuButton", _on_about)
	if _can_quit():
		_add_button("ВЫХОД", &"power", &"BigMenuButton", _on_quit)

	_footer = Control.new()
	_footer.name = "Footer"
	_footer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.add_child(_footer)
	var ver := B.label("ВЕРСИЯ " + str(ProjectSettings.get_setting("application/config/version", "1.0")), &"SmallLabel", 14)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE)
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_footer.add_child(ver)
	var cred := B.label("3D-модели: Sketchfab, CC BY 4.0 — авторы в разделе «Об игре»", &"SmallLabel", 14)
	cred.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cred.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE)
	cred.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cred.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_footer.add_child(cred)
	for l: Label in [ver, cred]:
		l.add_theme_constant_override("outline_size", 4)
		l.add_theme_color_override("font_outline_color", Color(0.0, 0.01, 0.03, 0.85))


func _make_scrim() -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([Color(0.0, 0.012, 0.03, 0.86), Color(0.0, 0.012, 0.03, 0.5), Color(0.0, 0.012, 0.03, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 4
	var r := TextureRect.new()
	r.name = "Scrim"
	r.texture = t
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.anchor_bottom = 1.0
	r.anchor_right = 0.62
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _make_vignette() -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0.0, 0.005, 0.015, 0.0), Color(0.0, 0.005, 0.015, 0.6)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.08, 1.08)
	t.width = 128
	t.height = 128
	var r := TextureRect.new()
	r.name = "Vignette"
	r.texture = t
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _build_title() -> Control:
	var block := Control.new()
	block.name = "Title"
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var kicker := HBoxContainer.new()
	kicker.add_theme_constant_override("separation", 12)
	kicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := ColorRect.new()
	bar.color = UIPalette.CYAN
	bar.custom_minimum_size = Vector2(38.0, 2.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kicker.add_child(bar)
	var k := B.label("ИНЦИДЕНТ НА ОРБИТЕ ЮПИТЕРА", &"SmallLabel", 16)
	k.add_theme_font_override("font", UIPalette.font(UIPalette.FONT_TITLE_WIDE))
	k.add_theme_color_override("font_color", UIPalette.with_alpha(UIPalette.CYAN, 0.9))
	kicker.add_child(k)
	kicker.position = Vector2(2.0, 0.0)
	block.add_child(kicker)
	_kicker = kicker

	var l1 := _make_title_line("JUPITER", TITLE_FONT_SIZE, UIPalette.FONT_TITLE_WIDE, Color(1, 1, 1), Color(0.55, 0.9, 1.0), UIPalette.CYAN)
	l1.position = Vector2(-3.0, 18.0)
	block.add_child(l1)
	var l2 := _make_title_line("INCIDENT", TITLE_FONT_SIZE, UIPalette.FONT_TITLE_WIDE, Color(1, 1, 1), Color(0.55, 0.9, 1.0), UIPalette.CYAN)
	l2.position = Vector2(-3.0, 18.0 + TITLE_LINE_STEP)
	block.add_child(l2)
	var yr := _make_title_line("2011", 46, UIPalette.FONT_TITLE_WIDE, Color(1.0, 0.86, 0.55), Color(1.0, 0.6, 0.12), UIPalette.ORANGE)
	yr.position = Vector2(0.0, 18.0 + TITLE_LINE_STEP * 2.0 + 22.0)
	block.add_child(yr)
	_year_line = ColorRect.new()
	_year_line.color = UIPalette.with_alpha(UIPalette.ORANGE, 0.85)
	_year_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_year_line.position = Vector2(yr.custom_minimum_size.x + 18.0, yr.position.y + yr.custom_minimum_size.y * 0.5)
	_year_line.size = Vector2(250.0, 2.0)
	block.add_child(_year_line)
	block.custom_minimum_size = Vector2(560.0, yr.position.y + yr.custom_minimum_size.y)
	block.size = block.custom_minimum_size
	return block


func _make_title_line(text: String, font_size: int, font_path: String, top: Color, bottom: Color, glow: Color) -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := UIPalette.font(font_path)
	var glow_label := _plain_label(text, font, font_size)
	var gm := ShaderMaterial.new()
	gm.shader = GLOW_SHADER
	gm.set_shader_parameter(&"glow_color", glow)
	glow_label.material = gm
	holder.add_child(glow_label)
	var main := _plain_label(text, font, font_size)
	var tm := ShaderMaterial.new()
	tm.shader = TITLE_SHADER
	tm.set_shader_parameter(&"color_top", top)
	tm.set_shader_parameter(&"color_bottom", bottom)
	main.material = tm
	holder.add_child(main)
	var sz := main.get_combined_minimum_size()
	tm.set_shader_parameter(&"text_height", sz.y)
	holder.custom_minimum_size = sz
	holder.size = sz
	_title_holders.append(holder)
	_title_mats.append(tm)
	_glow_mats.append(gm)
	_title_labels.append(main)
	_title_labels.append(glow_label)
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
	var b := B.button(text, icon, variation, BUTTON_SIZE.y, 30.0)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pivot_x = 0.0
	b.size = BUTTON_SIZE
	b.pressed.connect(cb)
	_column.add_child(b)
	_buttons.append(b)


func _layout() -> void:
	if _ui == null:
		return
	var m := UIFx.safe_margins(get_viewport())
	_safe.offset_left = m.position.x + MARGIN.x
	_safe.offset_top = m.position.y + MARGIN.y
	_safe.offset_right = -(m.size.x + MARGIN.z)
	_safe.offset_bottom = -(m.size.y + MARGIN.w)
	var avail_h := _ui.size.y - _safe.offset_top + _safe.offset_bottom
	var title_h := _title_block.custom_minimum_size.y
	var buttons_h := _buttons.size() * BUTTON_SIZE.y + (_buttons.size() - 1) * BUTTON_GAP
	# Centre the whole stack vertically when there is spare room (tablets).
	var usable := avail_h - 40.0 # footer row
	var gap := clampf(usable - title_h - buttons_h, 24.0, 110.0)
	var top := maxf(0.0, (usable - title_h - gap - buttons_h) * 0.5)
	_title_block.position = Vector2(0.0, top)
	_column.position = Vector2(0.0, top + title_h + gap)
	for i in _buttons.size():
		var b := _buttons[i]
		b.position = Vector2(b.position.x, i * (BUTTON_SIZE.y + BUTTON_GAP))
		b.size = BUTTON_SIZE


# ---------------------------------------------------------------- animation

func _play_intro() -> void:
	_kicker.modulate.a = 0.0
	for h in _title_holders:
		h.modulate.a = 0.0
	for l in _title_labels:
		l.visible_ratio = 0.0
	_year_line.scale.x = 0.0
	_footer.modulate.a = 0.0
	for b in _buttons:
		b.modulate.a = 0.0
		b.position.x = -48.0

	var tw := create_tween()
	tw.tween_interval(0.25)
	tw.tween_property(_kicker, "modulate:a", 1.0, 0.4)
	for i in 3:
		var holder := _title_holders[i]
		var labels: Array[Label] = [_title_labels[i * 2], _title_labels[i * 2 + 1]]
		var reveal := func(v: float) -> void:
			for l in labels:
				l.visible_ratio = v
		tw.tween_callback(func() -> void:
			holder.modulate.a = 1.0
			_glitch_left = 0.32)
		tw.tween_method(reveal, 0.0, 1.0, 0.42 if i < 2 else 0.3)
	tw.tween_property(_year_line, "scale:x", 1.0, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	for i in _buttons.size():
		var b := _buttons[i]
		var d := 1.25 + i * 0.09
		var bt := create_tween().set_parallel(true)
		bt.tween_property(b, "modulate:a", 1.0, 0.3).set_delay(d)
		bt.tween_property(b, "position:x", 0.0, 0.45).set_delay(d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var ft := create_tween()
	ft.tween_interval(1.9)
	ft.tween_property(_footer, "modulate:a", 1.0, 0.6)
	ft.tween_callback(_focus_default)


func _focus_default() -> void:
	if _panel == null and not InputHub.touch_enabled and not _buttons.is_empty():
		_buttons[0].grab_focus()


func _update_title_fx(delta: float) -> void:
	# Glow breathing.
	var breath := 0.78 + 0.14 * sin(_time * 1.35)
	for gm in _glow_mats:
		gm.set_shader_parameter(&"intensity", breath)
	# Highlight sweep across the title every few seconds.
	if _sweep_t >= 0.0:
		_sweep_t += delta / 1.3
		for i in _title_mats.size():
			var w := _title_holders[i].size.x
			var t := clampf(_sweep_t * 1.25 - i * 0.12, 0.0, 1.0)
			_title_mats[i].set_shader_parameter(&"sweep_pos", lerpf(-140.0, w + 140.0, t) if t > 0.0 and t < 1.0 else -10000.0)
		if _sweep_t >= 1.0:
			_sweep_t = -1.0
			_sweep_wait = randf_range(5.5, 8.5)
	else:
		_sweep_wait -= delta
		if _sweep_wait <= 0.0:
			_sweep_t = 0.0
	# Occasional holographic glitch: flicker + tiny horizontal jitter.
	if _glitch_left > 0.0:
		_glitch_left -= delta
		var on := _glitch_left > 0.0
		for i in _title_mats.size():
			_title_mats[i].set_shader_parameter(&"flicker", randf_range(0.0, 0.65) if on and randf() < 0.55 else 0.0)
			var base_x := -3.0 if i < 2 else 0.0
			_title_holders[i].position.x = base_x + (randf_range(-3.0, 3.0) if on and randf() < 0.3 else 0.0)
	else:
		_glitch_wait -= delta
		if _glitch_wait <= 0.0:
			_glitch_left = randf_range(0.12, 0.3)
			_glitch_wait = randf_range(4.0, 9.0)


# ---------------------------------------------------------------- actions

func _on_play() -> void:
	if _starting or _panel != null:
		return
	_starting = true
	_set_buttons_enabled(false)
	GameState.reset_run()
	GameState.set_phase(GameState.Phase.CUTSCENE_LAUNCH)
	SceneLoader.change_scene(SceneLoader.CUTSCENE_LAUNCH)
	# If no target scene exists SceneLoader stays here: re-enable the menu.
	get_tree().create_timer(1.5).timeout.connect(_check_start_failed)


func _check_start_failed() -> void:
	if SceneLoader.is_busy():
		return
	_starting = false
	_set_buttons_enabled(true)
	GameState.set_phase(GameState.Phase.MENU)
	_show_toast("Сцена игры пока недоступна")


func _on_settings() -> void:
	_open_panel(SETTINGS_SCENE, _buttons[1])


func _on_about() -> void:
	_open_panel(ABOUT_SCENE, _buttons[2])


func _on_quit() -> void:
	if _starting:
		return
	_starting = true
	_set_buttons_enabled(false)
	await SceneLoader.fade_out(0.35)
	get_tree().quit()


func _open_panel(path: String, opener: Control) -> void:
	if _panel != null or _starting:
		return
	var ps := load(path) as PackedScene
	if ps == null:
		return
	_panel = ps.instantiate() as Control
	_panel_opener = opener
	_ui.add_child(_panel)
	if _panel.has_signal(&"closed"):
		_panel.connect(&"closed", _on_panel_closed)
	var ct := create_tween()
	ct.tween_property(_column, "modulate:a", 0.0, 0.2)


func _on_panel_closed() -> void:
	_panel = null
	var ct := create_tween()
	ct.tween_property(_column, "modulate:a", 1.0, 0.25)
	if _panel_opener != null and not InputHub.touch_enabled:
		_panel_opener.grab_focus()


func _set_buttons_enabled(on: bool) -> void:
	for b in _buttons:
		b.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE


func _handle_back() -> void:
	if _panel != null:
		if _panel.has_method(&"close"):
			_panel.call(&"close")
		return
	if _starting:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _back_armed_until:
		_on_quit()
		return
	_back_armed_until = now + BACK_TO_QUIT_WINDOW
	_show_toast("Нажмите «Назад» ещё раз, чтобы выйти")


func _show_toast(text: String) -> void:
	if _toast == null:
		_toast = PanelContainer.new()
		_toast.theme_type_variation = &"HudPanel"
		_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast_label = B.label("", &"BodyLabel", 19)
		_toast.add_child(_toast_label)
		_ui.add_child(_toast)
	_toast_label.text = text
	_toast.reset_size()
	var sz := _toast.get_combined_minimum_size()
	_toast.size = sz
	_toast.position = Vector2((_ui.size.x - sz.x) * 0.5, _ui.size.y - sz.y - 64.0)
	if _toast_tween != null:
		_toast_tween.kill()
	_toast.modulate.a = 0.0
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, "modulate:a", 1.0, 0.15)
	_toast_tween.tween_interval(BACK_TO_QUIT_WINDOW - 0.4)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.25)


func _preload_next_scene() -> void:
	if not _starting:
		SceneLoader.preload_scene(SceneLoader.CUTSCENE_LAUNCH)


static func _can_quit() -> bool:
	return not (OS.has_feature("ios") or OS.has_feature("web"))
