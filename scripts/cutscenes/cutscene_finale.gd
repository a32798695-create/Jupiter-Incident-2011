extends AICutsceneBase
## Cutscene 3 (~14 s + end screen). The ship turns away from Jupiter with RCS,
## ignites and leaves; cut to the approach to a growing Earth; then the end
## screen: «ИГРА ПРОЙДЕНА» (glow, letter-spacing animation, light sweep),
## «Ключи уничтожены. Экипаж возвращается на Землю.», run stats from
## GameState.run_stats and «В ГЛАВНОЕ МЕНЮ» -> SceneLoader.MAIN_MENU.
## Sets GameState phase VICTORY + emits Events.game_won when the end screen
## appears. `finished` is emitted only when the menu button is pressed, so the
## scene is also safe as a SceneLoader overlay. «ПРОПУСТИТЬ ›» jumps to the end screen.

const T_TURN := 3.0
const T_IGNITE := 5.4
const T_CUT := 9.4
const T_SCREEN := 13.8
const SHIP_H := 40.0
const R_J := 1500.0
const RO := 2150.0
const OMEGA := deg_to_rad(4.2)
const THETA_S := deg_to_rad(70.0)
const R_E := 1150.0
const TITLE_SHADER := preload("res://shaders/cutscenes/title_sweep.gdshader")

var rig: AIRocketRig
var sun: DirectionalLight3D
var jupiter_set: Node3D
var earth_set: Node3D
var earth: Node3D
var _rcs: Array[MeshInstance3D] = []
var _rcs_t: float = -10.0
var _burn_loop: int = -1
var _in_earth: bool = false
var _screen_shown: bool = false
var _won: bool = false
var _leaving: bool = false
var _p_ig: Vector3
var _dep: Vector3
var _b0: Vector3
var _bdir: Vector3

var _screen: Control
var _vignette: TextureRect
var _title_font: FontVariation
var _title: Label
var _glows: Array[Label] = []
var _title_mat: ShaderMaterial
var _subline: Label
var _panel: PanelContainer
var _rows: Array[Control] = []
var _values: Array[Label] = []
var _menu_btn: Button
var _sweep_tw: Tween


func _setup() -> void:
	fade_in_time = 1.0
	_build_world()
	_build_screen_ui()
	at(0.0, func() -> void:
		AudioManager.play_music(&"music_victory", 1.2)
		loop(&"amb_orbit", -12.0))
	at(0.8, func() -> void:
		AudioManager.play_voice(&"vo_all_clear")
		show_subtitle("Угроза устранена. Курс — Земля.", 3.0))
	at(T_TURN, func() -> void:
		sfx(&"ship_thrusters", -4.0)
		_rcs_t = time)
	at(T_TURN + 1.3, func() -> void: _rcs_t = time)
	at(T_IGNITE, _ignite)
	at(8.25, func() -> void: sfx(&"sonic_whoosh", -2.0))
	at(T_CUT, _cut_to_earth)
	at(T_CUT + 2.4, func() -> void:
		stop_loop(_burn_loop, 1.2)
		_burn_loop = -1)
	at(T_SCREEN, _show_end_screen)
	cam_fov = 48.0
	_update(0.0)


# --- world --------------------------------------------------------------------

func _build_world() -> void:
	var we := WorldEnvironment.new()
	we.add_to_group(&"quality_environment")
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = load("res://resources/sky/space_sky_material.tres") as Material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.18, 0.19, 0.24)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 1.6
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, Vector3(-0.55, -0.18, -0.82), Vector3.UP)
	# Set A: Jupiter.
	jupiter_set = Node3D.new()
	add_child(jupiter_set)
	var jup := ModelUtil.instance_model(ModelUtil.JUPITER, R_J * 2.0 / 0.556)
	jupiter_set.add_child(jup)
	jup.rotation_degrees = Vector3(3.0, 60.0, 0.0)
	ModelUtil.set_cast_shadows_recursive(jup, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var ja := AICineUtil.atmosphere(jupiter_set, R_J * 1.035, Vector3.ZERO, Color(1.0, 0.78, 0.55), 2.4, 1.1)
	ja.material_override.set_shader_parameter(&"sun_dir", Vector3(0.55, 0.18, 0.82))
	AICineUtil.sphere(jupiter_set, 70.0, Vector3(-3300, 420, 2600), AICineUtil.mat(Color(0.86, 0.74, 0.38), 0.9), 32)
	# Set B: Earth (+ Moon).
	earth_set = Node3D.new()
	earth_set.visible = false
	add_child(earth_set)
	earth = ModelUtil.instance_model(ModelUtil.EARTH, R_E * 2.0 / 0.98)
	earth_set.add_child(earth)
	earth.rotation_degrees = Vector3(18.0, 200.0, 0.0)
	ModelUtil.set_cast_shadows_recursive(earth, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var ea := AICineUtil.atmosphere(earth_set, R_E * 1.03, Vector3.ZERO, Color(0.35, 0.62, 1.0), 2.6, 1.4)
	ea.material_override.set_shader_parameter(&"sun_dir", Vector3(-0.45, 0.35, 0.82))
	AICineUtil.sphere(earth_set, 300.0, Vector3(-5600, 2100, -3800), AICineUtil.mat(Color(0.62, 0.61, 0.6), 0.95), 48)
	# Ship.
	rig = AIRocketRig.new()
	rig.name = "Ship"
	add_child(rig)
	rig.build(SHIP_H, 60.0, false)
	rig.set_vacuum(true)
	rig.plume_scale = 1.5
	ModelUtil.set_cast_shadows_recursive(rig.model, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	for i in 4:
		var a := TAU * i / 4.0
		_rcs.append(AICineUtil.flare(rig, Vector3(cos(a) * 2.2, SHIP_H * 0.86, sin(a) * 2.2), 7.0, Color(0.85, 0.92, 1.0), 0.0))
	_p_ig = _orbit_pos(THETA_S + OMEGA * T_IGNITE)
	_dep = (_p_ig.normalized() + _orbit_tangent(THETA_S + OMEGA * T_IGNITE) * 0.35).normalized()
	_b0 = Vector3(380.0, 260.0, 9800.0)
	_bdir = (Vector3(-260.0, 420.0, 0.0) - _b0).normalized()


func _orbit_pos(theta: float) -> Vector3:
	return (Vector3(sin(theta), 0.0, cos(theta)) * RO).rotated(Vector3.RIGHT, deg_to_rad(8.0))


func _orbit_tangent(theta: float) -> Vector3:
	return Vector3(cos(theta), 0.0, -sin(theta)).rotated(Vector3.RIGHT, deg_to_rad(8.0)).normalized()


func _ignite() -> void:
	_burn_loop = loop(&"ship_engine_burn", -2.0)
	sfx(&"rocket_rumble", -9.0, 1.15)
	shake(0.4, 2.5)


func _cut_to_earth() -> void:
	if _in_earth:
		return
	_in_earth = true
	jupiter_set.visible = false
	earth_set.visible = true
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.45, -0.35, -0.82), Vector3.UP)


# --- per frame ----------------------------------------------------------------

func _update(_delta: float) -> void:
	var t := time
	var rk := clampf(1.0 - (t - _rcs_t) / 0.7, 0.0, 1.0)
	for i in _rcs.size():
		AICineUtil.set_flare(_rcs[i], rk * (1.6 if (i + int(t * 20.0)) % 2 == 0 else 0.8))
	if t < T_CUT and not _in_earth:
		_update_jupiter(t)
	else:
		if not _in_earth:
			_cut_to_earth()
		_update_earth(t)


func _update_jupiter(t: float) -> void:
	var th := THETA_S + OMEGA * minf(t, T_IGNITE)
	var p := _orbit_pos(th)
	var tang := _orbit_tangent(th)
	var inward := -p.normalized()
	# Facing Jupiter -> RCS turn 180 deg -> facing away, then burn outward.
	var k := AICineUtil.smoother(AICineUtil.seg(t, T_TURN, T_IGNITE - 0.2))
	var face_in := (inward + tang * 0.35).normalized()
	var axis := face_in.cross(_dep)
	axis = axis.normalized() if axis.length() > 1e-4 else tang.cross(inward).normalized()
	var nose := face_in.rotated(axis, face_in.angle_to(_dep) * k)
	if t >= T_IGNITE:
		var tau := t - T_IGNITE
		p = _p_ig + _dep * (0.5 * 55.0 * tau * tau) + tang * (RO * OMEGA * tau)
		rig.set_throttle(AICineUtil.ease_out(AICineUtil.seg(t, T_IGNITE, T_IGNITE + 0.4)) * 1.1)
	else:
		rig.set_throttle(0.0)
	_place_ship(p, nose)
	var up := tang.cross(inward).normalized()
	if t < T_TURN:
		var kk := AICineUtil.seg(t, 0.0, T_TURN)
		var from := p - inward * (70.0 - 12.0 * kk) + tang * 48.0 + up * 16.0
		cam_xform = AICineUtil.look(from, p.lerp(Vector3.ZERO, 0.05), 2.0)
		cam_fov = 44.0
	elif t < T_IGNITE:
		var from := p + tang * 52.0 + up * 8.0 - inward * 12.0
		cam_xform = AICineUtil.look(from, p, 0.0)
		cam_fov = 46.0
	else:
		var from := _p_ig + _dep * 270.0 + tang * (RO * OMEGA * 2.2 + 34.0) + up * 14.0
		cam_xform = AICineUtil.look(from, p + _dep * 10.0, -2.0)
		cam_fov = 50.0


func _update_earth(t: float) -> void:
	var tau := t - T_CUT
	# Fast approach that eases out: Earth grows from a disc to a horizon.
	var s := 6100.0 * AICineUtil.ease_out(clampf(tau / 6.5, 0.0, 1.0), 2.4) + maxf(0.0, tau - 6.5) * 8.0
	var p := _b0 + _bdir * s
	_place_ship(p, _bdir)
	rig.set_throttle((1.0 - AICineUtil.seg(t, T_CUT + 1.4, T_CUT + 2.4)) * 0.9)
	earth.rotation_degrees.y = 200.0 + t * 0.8
	var side := _bdir.cross(Vector3.UP).normalized()
	var up := side.cross(_bdir).normalized()
	if t < T_SCREEN:
		var from := p - _bdir * 75.0 + up * 17.0 + side * 14.0
		cam_xform = AICineUtil.look(from, Vector3(0, 180.0, 0).lerp(p + _bdir * 400.0, 0.25), -3.0)
		cam_fov = 42.0
	else:
		# Slow endless drift for the end screen.
		var a := (t - T_SCREEN) * 0.035
		var from := p + side * (95.0 * cos(a)) + _bdir * (-60.0 + 30.0 * sin(a)) + up * (24.0 + 6.0 * sin(a * 0.7))
		cam_xform = AICineUtil.look(from, p + _bdir * 220.0 - up * 40.0 + side * 25.0, -4.0)
		cam_fov = 46.0


func _place_ship(center: Vector3, nose: Vector3) -> void:
	var ref := Vector3.UP if absf(nose.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(nose).normalized()
	var z := x.cross(nose).normalized()
	rig.global_transform = Transform3D(Basis(x, nose, z), center - nose * SHIP_H * 0.5)


# --- end screen -------------------------------------------------------------

func _on_skip() -> void:
	if _screen_shown:
		return
	stop_loop(_burn_loop, 0.3)
	_burn_loop = -1
	_fade_cut(func() -> void:
		jump_to(T_SCREEN)
		_cut_to_earth()
		_show_end_screen())


func _fade_cut(mid: Callable) -> void:
	var tw := fade_to(1.0, 0.3)
	tw.tween_callback(mid)
	tw.tween_property(_fade_rect, "color:a", 0.0, 0.6)


func _show_end_screen() -> void:
	if _screen_shown:
		return
	_screen_shown = true
	hide_skip()
	set_letterbox(false)
	if not _won:
		_won = true
		GameState.set_phase(GameState.Phase.VICTORY)
		Events.game_won.emit()
	sfx(&"cinematic_hit", -4.0)
	AudioManager.play_ui(&"mission_complete")
	_screen.visible = true
	_screen.modulate.a = 1.0
	_vignette.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_vignette, "modulate:a", 1.0, 0.9)
	# Title: fade + letter-spacing settle + slight scale.
	_title_font.spacing_glyph = 44
	for l in [_title] + _glows:
		(l as Label).modulate.a = 0.0
		tw.tween_property(l, "modulate:a", 1.0, 0.7).set_delay(0.2)
	tw.tween_property(_title_font, "spacing_glyph", 12, 2.2).set_delay(0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_subline.modulate.a = 0.0
	tw.tween_property(_subline, "modulate:a", 1.0, 0.8).set_delay(1.0)
	_panel.modulate.a = 0.0
	tw.tween_property(_panel, "modulate:a", 1.0, 0.5).set_delay(1.5)
	for i in _rows.size():
		var row := _rows[i]
		row.modulate.a = 0.0
		tw.tween_property(row, "modulate:a", 1.0, 0.35).set_delay(1.7 + 0.28 * i)
		tw.tween_method(_set_stat.bind(i), 0.0, 1.0, 0.9).set_delay(1.7 + 0.28 * i).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_menu_btn.modulate.a = 0.0
	_menu_btn.disabled = false
	tw.tween_property(_menu_btn, "modulate:a", 1.0, 0.6).set_delay(3.0)
	tw.tween_callback(_menu_btn.grab_focus).set_delay(3.0)
	_start_sweep()


func _start_sweep() -> void:
	_sweep_tw = create_tween().set_loops()
	_sweep_tw.tween_interval(0.9)
	_sweep_tw.tween_method(func(v: float) -> void: _title_mat.set_shader_parameter(&"sweep", v), -0.3, 1.3, 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_sweep_tw.tween_interval(2.2)


func _stat_values() -> Array:
	var rs: Dictionary = {}
	if GameState.get(&"run_stats") is Dictionary:
		rs = GameState.run_stats
	var secs := float(rs.get("time_sec", 0.0))
	var fired := int(rs.get("shots_fired", 0))
	var hit := int(rs.get("shots_hit", 0))
	var acc := -1.0
	if fired > 0:
		acc = 100.0 * float(hit) / float(fired)
	return [secs, float(rs.get("keys_killed", 0)), float(rs.get("food_eaten", 0)), acc]


func _set_stat(k: float, i: int) -> void:
	var v: float = _stat_values()[i]
	match i:
		0:
			var s := int(round(v * k))
			if s >= 3600:
				_values[i].text = "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
			else:
				_values[i].text = "%d:%02d" % [s / 60, s % 60]
		1, 2:
			_values[i].text = str(int(round(v * k)))
		3:
			_values[i].text = "—" if v < 0.0 else "%d %%" % int(round(v * k))


func _build_screen_ui() -> void:
	_screen = Control.new()
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.visible = false
	ui_content.add_child(_screen)
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.25))
	g.set_color(1, Color(0, 0, 0, 0.88))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.45)
	gt.fill_to = Vector2(1.15, 1.05)
	gt.width = 256
	gt.height = 256
	_vignette = TextureRect.new()
	_vignette.texture = gt
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_vignette)
	_title_font = FontVariation.new()
	_title_font.base_font = AICineUtil.font(800)
	_title_font.spacing_glyph = 12
	for spec: Array in [[40, Color(1.0, 0.5, 0.12, 0.10)], [22, Color(1.0, 0.62, 0.22, 0.20)]]:
		var gl := AICineUtil.label(_screen, "ИГРА ПРОЙДЕНА", 88, _title_font, Color(0, 0, 0, 0), int(spec[0]), spec[1])
		gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_glows.append(gl)
	_title = AICineUtil.label(_screen, "ИГРА ПРОЙДЕНА", 88, _title_font, Color(1.0, 0.95, 0.85), 5, Color(0.12, 0.05, 0.0, 0.7))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_mat = ShaderMaterial.new()
	_title_mat.shader = TITLE_SHADER
	_title.material = _title_mat
	_subline = AICineUtil.label(_screen, "Ключи уничтожены. Экипаж возвращается на Землю.", 24, AICineUtil.font(500), Color(1, 1, 1, 0.92), 6, Color(0, 0, 0, 0.75))
	_subline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.07, 0.62)
	sb.border_color = Color(1.0, 0.8, 0.55, 0.28)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	_panel.add_theme_stylebox_override(&"panel", sb)
	_screen.add_child(_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 6)
	_panel.add_child(vb)
	var names: Array[String] = ["ВРЕМЯ ПРОХОЖДЕНИЯ", "УНИЧТОЖЕНО КЛЮЧЕЙ", "СЪЕДЕНО ЕДЫ", "ТОЧНОСТЬ СТРЕЛЬБЫ"]
	for i in names.size():
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 44)
		vb.add_child(row)
		var n := AICineUtil.label(row, names[i], 17, AICineUtil.font(600, 2), Color(1, 1, 1, 0.7))
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var v := AICineUtil.label(row, "0", 28, AICineUtil.font(700), Color(1.0, 0.86, 0.62))
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		v.custom_minimum_size = Vector2(150, 0)
		_rows.append(row)
		_values.append(v)
	_menu_btn = Button.new()
	_menu_btn.text = "В ГЛАВНОЕ МЕНЮ"
	_menu_btn.disabled = true
	_menu_btn.add_theme_font_override(&"font", AICineUtil.font(700, 2))
	_menu_btn.add_theme_color_override(&"font_color", Color(1.0, 0.94, 0.84))
	_menu_btn.add_theme_color_override(&"font_hover_color", Color(1, 1, 1))
	_menu_btn.add_theme_color_override(&"font_focus_color", Color(1, 1, 1))
	_menu_btn.add_theme_color_override(&"font_pressed_color", Color(1.0, 0.85, 0.6))
	for st in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		var b := StyleBoxFlat.new()
		b.bg_color = Color(1.0, 0.62, 0.25, 0.14)
		if st == &"hover":
			b.bg_color = Color(1.0, 0.62, 0.25, 0.3)
		elif st == &"pressed":
			b.bg_color = Color(1.0, 0.7, 0.3, 0.48)
		b.border_color = Color(1.0, 0.78, 0.5, 0.75)
		b.set_border_width_all(2)
		b.set_corner_radius_all(12)
		if st == &"focus":
			b.draw_center = false
			b.border_color = Color(1, 1, 1, 0.55)
			b.expand_margin_left = 4
			b.expand_margin_right = 4
			b.expand_margin_top = 4
			b.expand_margin_bottom = 4
		_menu_btn.add_theme_stylebox_override(st, b)
	_menu_btn.mouse_entered.connect(func() -> void: AudioManager.play_ui(&"ui_hover"))
	_menu_btn.pressed.connect(_go_menu)
	_screen.add_child(_menu_btn)
	_layout_content(ui_root.size)


func _layout_content(size: Vector2) -> void:
	if _screen == null:
		return
	var s := size.y / 720.0
	_screen.position = Vector2.ZERO
	_screen.size = size
	_vignette.position = Vector2.ZERO
	_vignette.size = size
	var ty := size.y * 0.13
	for l in [_title] + _glows:
		var lab := l as Label
		lab.add_theme_font_size_override(&"font_size", int(88 * s))
		lab.position = Vector2(0.0, ty)
		lab.size = Vector2(size.x, 120.0 * s)
	for i in _glows.size():
		_glows[i].add_theme_constant_override(&"outline_size", int((40 if i == 0 else 22) * s))
	_title.add_theme_constant_override(&"outline_size", int(5 * s))
	_title_mat.set_shader_parameter(&"rect_height", 120.0 * s)
	_title_mat.set_shader_parameter(&"rect_width", size.x)
	_subline.add_theme_font_size_override(&"font_size", int(24 * s))
	_subline.add_theme_constant_override(&"outline_size", int(6 * s))
	_subline.position = Vector2(0.0, ty + 118.0 * s)
	_subline.size = Vector2(size.x, 40.0 * s)
	var pw := 560.0 * s
	_panel.custom_minimum_size = Vector2(pw, 0.0)
	_panel.position = Vector2((size.x - pw) * 0.5, size.y * 0.42)
	_panel.size = Vector2(pw, 0.0)
	for i in _rows.size():
		_rows[i].custom_minimum_size = Vector2(0, 44.0 * s)
		var n := _rows[i].get_child(0) as Label
		n.add_theme_font_size_override(&"font_size", int(17 * s))
		_values[i].add_theme_font_size_override(&"font_size", int(28 * s))
		_values[i].custom_minimum_size = Vector2(150.0 * s, 0.0)
	_menu_btn.add_theme_font_size_override(&"font_size", int(24 * s))
	_menu_btn.custom_minimum_size = Vector2(380.0, 66.0) * s
	_menu_btn.size = _menu_btn.custom_minimum_size
	_menu_btn.position = Vector2((size.x - _menu_btn.size.x) * 0.5, size.y * 0.8)


func _go_menu() -> void:
	if _leaving:
		return
	_leaving = true
	AudioManager.play_ui(&"ui_click")
	AudioManager.stop_music(1.0)
	var tw := fade_to(1.0, 0.6)
	tw.finished.connect(func() -> void:
		end()
		if ResourceLoader.exists(SceneLoader.MAIN_MENU):
			SceneLoader.change_scene(SceneLoader.MAIN_MENU)
		else:
			push_warning("Finale: main menu scene missing"))
