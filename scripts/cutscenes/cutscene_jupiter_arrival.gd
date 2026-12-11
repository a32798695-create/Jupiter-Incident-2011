extends AICutsceneBase
## Cutscene 2 (~11.6 s): the ship (rocket model) arrives at Jupiter, flips with
## RCS, retro-burns and settles into orbit. Played by SceneLoader.play_overlay()
## inside a SubViewport with its own World3D while the tree is paused: the root
## runs PROCESS_MODE_ALWAYS, UI follows get_viewport().get_visible_rect(), only
## non-positional, non-pausable audio is used. next_scene stays "".
##   0.0  chase cam: coasting toward the giant planet
##   3.2  side cam: RCS flip (engines forward)
##   4.0  retro burn, deceleration along the insertion arc
##   8.0  burn cut-off, wide orbital shot, «ОРБИТА ЮПИТЕРА»
##  10.9  fade out, finished at 11.6

const T_FLIP := 3.2
const T_BURN := 4.0
const T_ORBIT := 8.0
const T_FADE := 10.9
const T_END := 11.6
const SHIP_H := 40.0
const R := 1500.0                 # Jupiter radius (scene units)
const RO := 2150.0                # orbit radius
const THETA0 := deg_to_rad(40.0)  # insertion point angle
const OMEGA := deg_to_rad(4.2)    # orbital angular speed (rad/s)

var rig: AIRocketRig
var jupiter: Node3D
var sun: DirectionalLight3D
var _p0: Vector3
var _p1: Vector3
var _p2: Vector3
var _p3: Vector3
var _k1: float
var _c: float
var _burn_loop: int = -1
var _rcs: Array[MeshInstance3D] = []
var _rcs_t: float = -10.0
var _title: Label
var _title_font: FontVariation
var _title_line: ColorRect
var _title_sub: Label


func _setup() -> void:
	fade_in_time = 0.8
	_build_world()
	_build_path()
	_build_title_ui()
	at(0.25, func() -> void: sfx(&"sonic_whoosh", -9.0, 0.8))
	at(0.0, func() -> void: loop(&"amb_orbit", -10.0))
	at(T_FLIP, _flip)
	at(T_BURN, _start_burn)
	at(T_ORBIT, _stop_burn)
	at(T_ORBIT + 0.3, _show_title)
	at(T_ORBIT + 1.1, func() -> void: AudioManager.play_voice(&"vo_orbit"))
	at(9.3, func() -> void:
		sfx(&"ship_thrusters", -9.0, 1.1)
		_rcs_t = time)
	at(T_FADE, func() -> void: fade_to(1.0, 0.65))
	at(T_END, end)
	cam_fov = 55.0
	_update(0.0)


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
	env.ambient_light_color = Color(0.2, 0.18, 0.2)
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
	# Jupiter: the faint ring makes the fitted AABB 1.8x the planet diameter.
	jupiter = ModelUtil.instance_model(ModelUtil.JUPITER, R * 2.0 / 0.556)
	add_child(jupiter)
	jupiter.rotation_degrees = Vector3(3.0, 0.0, 0.0)
	ModelUtil.set_cast_shadows_recursive(jupiter, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var atmo := AICineUtil.atmosphere(self, R * 1.035, Vector3.ZERO, Color(1.0, 0.78, 0.55), 2.4, 1.1)
	atmo.material_override.set_shader_parameter(&"sun_dir", Vector3(0.55, 0.18, 0.82))
	atmo.material_override.set_shader_parameter(&"terminator_color", Color(0.9, 0.45, 0.25))
	# Two Galilean moons for scale.
	var io := AICineUtil.sphere(self, 70.0, Vector3(-3300, 420, 2600), AICineUtil.mat(Color(0.86, 0.74, 0.38), 0.9), 32)
	io.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var europa := AICineUtil.sphere(self, 52.0, Vector3(3900, -260, 4200), AICineUtil.mat(Color(0.86, 0.84, 0.8), 0.8), 32)
	europa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig = AIRocketRig.new()
	rig.name = "Ship"
	add_child(rig)
	rig.build(SHIP_H, 60.0, false)
	rig.set_vacuum(true)
	rig.plume_scale = 1.6
	ModelUtil.set_cast_shadows_recursive(rig.model, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	for i in 4:
		var a := TAU * i / 4.0
		var f := AICineUtil.flare(rig, Vector3(cos(a) * 2.2, SHIP_H * 0.86, sin(a) * 2.2), 7.0, Color(0.85, 0.92, 1.0), 0.0)
		_rcs.append(f)


## Coast + retro-burn along a cubic Bezier ending tangent to the circular
## orbit at THETA0 with the orbital speed (deterministic in t: skip-safe).
func _build_path() -> void:
	_p3 = _orbit_pos(THETA0)
	var d1 := _orbit_tangent(THETA0)
	_p0 = Vector3(700.0, 520.0, 7600.0)
	var d0 := (_p3 - _p0).normalized().lerp(Vector3(0, 0, -1), 0.4).normalized()
	var l := _p0.distance_to(_p3) / 3.0
	_p1 = _p0 + d0 * l
	_p2 = _p3 - d1 * l
	# u(t): constant rate k1 until T_BURN, then constant deceleration c so that
	# u(T_ORBIT) = 1 and the end speed equals the orbital speed RO * OMEGA.
	var e := RO * OMEGA / (3.0 * l) * T_ORBIT
	var tb := T_BURN / T_ORBIT
	# In normalised time x = t / T_ORBIT: u' = k for x < tb, then k - c (x - tb).
	# Solve u(1) = 1 and u'(1) = e.
	var span := 1.0 - tb
	# u(1) = k tb + k span - 0.5 c span^2 = 1 ; u'(1) = k - c span = e
	# -> c = (k - e) / span ; k (tb + span) - 0.5 (k - e) span = 1
	_k1 = (1.0 - 0.5 * e * span) / (tb + 0.5 * span)
	_c = (_k1 - e) / span


func _u(t: float) -> float:
	var x := clampf(t / T_ORBIT, 0.0, 1.0)
	var tb := T_BURN / T_ORBIT
	if x <= tb:
		return _k1 * x
	var d := x - tb
	return _k1 * tb + _k1 * d - 0.5 * _c * d * d


func _orbit_pos(theta: float) -> Vector3:
	var p := Vector3(sin(theta), 0.0, cos(theta)) * RO
	return p.rotated(Vector3.RIGHT, deg_to_rad(8.0))


func _orbit_tangent(theta: float) -> Vector3:
	return Vector3(cos(theta), 0.0, -sin(theta)).rotated(Vector3.RIGHT, deg_to_rad(8.0)).normalized()


func _bez(u: float) -> Vector3:
	var v := 1.0 - u
	return _p0 * v * v * v + _p1 * 3.0 * v * v * u + _p2 * 3.0 * v * u * u + _p3 * u * u * u


func _ship_state(t: float) -> Array:
	if t < T_ORBIT:
		var u := _u(t)
		var p := _bez(u)
		var dir := (_bez(minf(u + 0.002, 1.0)) - _bez(maxf(u - 0.002, 0.0))).normalized()
		return [p, dir]
	var th := THETA0 + OMEGA * (t - T_ORBIT)
	return [_orbit_pos(th), _orbit_tangent(th)]


func _flip() -> void:
	sfx(&"ship_thrusters", -4.0)
	_rcs_t = time


func _start_burn() -> void:
	_burn_loop = loop(&"ship_engine_burn", -2.0)
	sfx(&"rocket_rumble", -10.0, 1.2)
	shake(0.35, 4.0)


func _stop_burn() -> void:
	stop_loop(_burn_loop, 0.7)
	_burn_loop = -1


func _update(_delta: float) -> void:
	var t := time
	var st := _ship_state(t)
	var p: Vector3 = st[0]
	var v: Vector3 = st[1]
	# Attitude: prograde -> flip to retrograde (3.2-4.0) -> back to prograde after orbit insertion.
	var flip := AICineUtil.smoother(AICineUtil.seg(t, T_FLIP, T_BURN))
	var unflip := AICineUtil.smoother(AICineUtil.seg(t, 9.3, 11.0))
	var ang := PI * (flip - unflip)
	var side := v.cross(Vector3.UP).normalized()
	var up := side.cross(v).normalized()
	var nose := v.rotated(side, ang)
	var bx := side
	var bz := bx.cross(nose).normalized()
	rig.global_transform = Transform3D(Basis(bx, nose, bz), p - nose * SHIP_H * 0.5)
	var thr := 0.0
	if t >= T_BURN and t < T_ORBIT:
		thr = AICineUtil.ease_out(AICineUtil.seg(t, T_BURN, T_BURN + 0.5)) * (1.0 - AICineUtil.seg(t, T_ORBIT - 0.35, T_ORBIT))
	rig.set_throttle(thr)
	var rk := clampf(1.0 - (t - _rcs_t) / 0.7, 0.0, 1.0)
	for i in _rcs.size():
		AICineUtil.set_flare(_rcs[i], rk * (1.6 if (i + int(t * 20.0)) % 2 == 0 else 0.8))
	jupiter.rotation_degrees.y = 20.0 + t * 1.2
	# Cameras.
	if t < T_FLIP:
		# Chase from behind/above: the giant planet ahead, ship in the lower third.
		var k := AICineUtil.seg(t, 0.0, T_FLIP)
		var from := p - v * (64.0 - 14.0 * k) + up * 7.0 + side * 10.0
		var target := p + (-p).normalized() * 260.0 - up * 14.0
		cam_xform = AICineUtil.look(from, target, -3.0)
		cam_fov = 44.0
	elif t < T_ORBIT:
		var k := AICineUtil.seg(t, T_FLIP, T_ORBIT)
		var from := p + side * (70.0 + 30.0 * k) + up * (10.0 + 6.0 * k) - v * (20.0 - 50.0 * k)
		cam_xform = AICineUtil.look(from, p + v * 10.0 * k, 3.0)
		cam_fov = 46.0
	else:
		# Trailing orbital shot: ship ahead, Jupiter's limb curving below.
		var k := AICineUtil.seg(t, T_ORBIT, T_END)
		var radial := p.normalized()
		var from := p - v * (115.0 + 40.0 * k) + radial * (38.0 + 18.0 * k) + side * 26.0
		var target := p + v * 160.0 - radial * 95.0
		cam_xform = AICineUtil.look(from, target, -6.0)
		cam_fov = 50.0


func _build_title_ui() -> void:
	_title_font = FontVariation.new()
	_title_font.base_font = AICineUtil.font(700)
	_title_font.spacing_glyph = 26
	_title = AICineUtil.label(ui_content, "ОРБИТА ЮПИТЕРА", 54, _title_font, Color(1.0, 0.93, 0.8), 10, Color(0.1, 0.05, 0.0, 0.6))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.modulate.a = 0.0
	_title_line = ColorRect.new()
	_title_line.color = Color(1.0, 0.78, 0.5, 0.85)
	_title_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_content.add_child(_title_line)
	_title_line.modulate.a = 0.0
	_title_sub = AICineUtil.label(ui_content, "Корабль вышел на стабильную орбиту", 20, AICineUtil.font(500, 1), Color(1, 1, 1, 0.9), 5, Color(0, 0, 0, 0.7))
	_title_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_sub.modulate.a = 0.0
	_layout_content(ui_root.size)


func _layout_content(size: Vector2) -> void:
	if _title == null:
		return
	var s := size.y / 720.0
	_title.add_theme_font_size_override(&"font_size", int(54 * s))
	_title.add_theme_constant_override(&"outline_size", int(10 * s))
	_title.position = Vector2(0.0, size.y * 0.62)
	_title.size = Vector2(size.x, 80.0 * s)
	_title_line.position = Vector2(size.x * 0.5 - 230.0 * s, size.y * 0.62 + 82.0 * s)
	_title_line.size = Vector2(460.0 * s, maxf(2.0 * s, 1.0))
	_title_line.pivot_offset = _title_line.size * 0.5
	_title_sub.add_theme_font_size_override(&"font_size", int(20 * s))
	_title_sub.position = Vector2(0.0, size.y * 0.62 + 92.0 * s)
	_title_sub.size = Vector2(size.x, 36.0 * s)


func _show_title() -> void:
	sfx(&"cinematic_hit", -3.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_title, "modulate:a", 1.0, 0.6)
	tw.tween_property(_title_font, "spacing_glyph", 9, 1.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_title_line.scale = Vector2(0.0, 1.0)
	tw.tween_property(_title_line, "modulate:a", 1.0, 0.4)
	tw.tween_property(_title_line, "scale", Vector2.ONE, 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_title_sub, "modulate:a", 1.0, 0.8).set_delay(0.6)
	var out := create_tween().set_parallel(true)
	out.tween_interval(T_FADE - T_ORBIT - 0.3 - 0.4)
	out.chain().tween_property(_title, "modulate:a", 0.0, 0.5)
	out.tween_property(_title_line, "modulate:a", 0.0, 0.5)
	out.tween_property(_title_sub, "modulate:a", 0.0, 0.5)
