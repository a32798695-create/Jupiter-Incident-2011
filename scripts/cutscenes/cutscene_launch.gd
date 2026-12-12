extends AICutsceneBase
## Cutscene 1: rocket launch at dawn (~21.6 s), then SceneLoader.GAME.
## Timeline (s, locked to music_launch via the audio clock):
##   0.0  A  establishing dolly, service arms swing away, vapour venting
##   3.0  B  low trench shot; countdown voice + «3» «2» «1» «GO!» exactly at
##          0.08 / 0.94 / 1.78 / 2.76 s of the voice (audio clock, same frame)
##   5.76    ignition (flash, flames, trench smoke, rumble, shake)
##   6.3  C  wide low angle, lift-off at 6.8
##   9.6  D  tower-top camera, rocket roars past
##  12.6  E  chase from below, sky darkens to space, stars appear
##  15.76 F  orbit: Earth below, rocket streaks past the camera, fade, game

const T0 := 3.0
const ONSETS: Array[float] = [0.08, 0.94, 1.78, 2.76]
const CD_TEXT: Array[String] = ["3", "2", "1", "GO!"]
const T_GO := T0 + 2.76
const T_LIFT := 6.8
const T_C := 6.3
const T_D := 9.6
const T_E := 12.6
const T_SPACE := 15.76
const T_FADE := 20.0
const T_END := 21.6
const ROCKET_H := 40.0
const EARTH_SIZE := 2650.0
const SKY_SHADER := preload("res://shaders/cutscenes/earth_sky.gdshader")

var site: AILaunchSite
var rig: AIRocketRig
var sun: DirectionalLight3D
var env_ground: Environment
var env_space: Environment
var world_env: WorldEnvironment
var sky_mat: ShaderMaterial
var space_root: Node3D
var earth_atmo: MeshInstance3D

var _vapor: GPUParticles3D
var _trench_a: GPUParticles3D
var _trench_b: GPUParticles3D
var _pad_cloud: GPUParticles3D
var _trail: GPUParticles3D
var _smoke_mats: Array[ShaderMaterial] = []
var _engine_loop: int = -1
var _burn: float = 0.0
var _in_space: bool = false
var _base_y: float = AILaunchSite.ROCKET_BASE_Y

var _cd_label: Label
var _cd_flash: ColorRect
var _cd_player: Node = null
var _cd_start: float = -1.0
var _cd_next: int = 0
var _cd_tw: Tween
var _cd_tw_out: Tween


func _setup() -> void:
	sync_to_music = true
	sync_music_id = &"music_launch"
	music_start_time = 0.0
	_build_environment()
	site = AILaunchSite.new()
	site.name = "LaunchSite"
	add_child(site)
	site.build()
	rig = AIRocketRig.new()
	rig.name = "Rocket"
	add_child(rig)
	rig.position = Vector3(0, _base_y, 0)
	rig.rotation_degrees.y = 90.0
	rig.build(ROCKET_H, 95.0)
	rig.set_light_energy(16.0)
	_build_smoke()
	_build_space()
	_build_countdown_ui()
	_schedule()
	cam_fov = 38.0
	_update(0.0)


func _schedule() -> void:
	at(0.0, func() -> void: AudioManager.play_music(&"music_launch", 0.0))
	at(0.5, func() -> void: show_caption("КОСМОДРОМ · 05:42\nСТАРТ ЭКСПЕДИЦИИ К ЮПИТЕРУ", 3.6))
	at(0.9, func() -> void: sfx(&"airlock_hiss", -14.0, 0.8))
	at(2.3, func() -> void: sfx(&"airlock_hiss", -16.0, 0.7))
	at(T0, _start_countdown)
	at(T_GO, _ignite)
	at(T_LIFT, _liftoff)
	at(T_D, func() -> void: shake(0.9, 2.6))
	at(T_SPACE, _enter_space)
	at(T_SPACE + 0.55, func() -> void: sfx(&"sonic_whoosh", -1.0))
	at(17.3, func() -> void: show_subtitle("Корабль ложится на курс к Юпитеру.", 3.2))
	at(T_FADE, func() -> void: fade_to(1.0, 1.5))
	at(T_END, end)


# --- build ------------------------------------------------------------------

func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.add_to_group(&"quality_environment")
	add_child(world_env)
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env_ground = Environment.new()
	env_ground.background_mode = Environment.BG_SKY
	env_ground.sky = sky
	env_ground.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_ground.ambient_light_color = Color(0.36, 0.38, 0.5)
	env_ground.ambient_light_energy = 0.55
	env_ground.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env_ground.tonemap_mode = Environment.TONE_MAPPER_AGX
	env_ground.tonemap_exposure = 1.05
	env_ground.glow_enabled = true
	env_ground.glow_intensity = 0.75
	env_ground.glow_strength = 1.0
	env_ground.glow_bloom = 0.04
	env_ground.glow_hdr_threshold = 0.95
	env_ground.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env_ground.fog_enabled = true
	env_ground.fog_light_color = Color(0.62, 0.52, 0.55)
	env_ground.fog_density = 0.00055
	env_ground.fog_sun_scatter = 0.3
	env_ground.fog_sky_affect = 0.0
	env_ground.adjustment_enabled = true
	env_ground.adjustment_saturation = 1.08
	env_ground.adjustment_contrast = 1.05
	world_env.environment = env_ground
	env_space = Environment.new()
	env_space.background_mode = Environment.BG_SKY
	var space_sky := Sky.new()
	space_sky.sky_material = load("res://resources/sky/space_sky_material.tres") as Material
	space_sky.radiance_size = Sky.RADIANCE_SIZE_64
	env_space.sky = space_sky
	env_space.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_space.ambient_light_color = Color(0.16, 0.18, 0.26)
	env_space.ambient_light_energy = 0.5
	env_space.tonemap_mode = Environment.TONE_MAPPER_AGX
	env_space.glow_enabled = true
	env_space.glow_intensity = 0.8
	env_space.glow_bloom = 0.03
	env_space.glow_hdr_threshold = 0.95
	env_space.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.64, 0.4)
	sun.light_energy = 1.1
	sun.directional_shadow_max_distance = 260.0
	sun.add_to_group(&"quality_shadow_ultra")
	add_child(sun)
	# Sun low behind the pad as seen from the establishing shot.
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.62, -0.075, 0.78), Vector3.UP)


func _build_smoke() -> void:
	var noise_lit := Color(0.8, 0.7, 0.66)
	var noise_shade := Color(0.25, 0.26, 0.33)
	var m_vapor := AICineUtil.smoke_material(Color(0.95, 0.95, 0.98), Color(0.55, 0.58, 0.66), 0.55)
	var m_ground := AICineUtil.smoke_material(noise_lit, noise_shade, 1.0)
	m_ground.set_shader_parameter(&"glow_height", 26.0)
	var m_trail := AICineUtil.smoke_material(noise_lit, Color(0.36, 0.36, 0.44), 0.9)
	_smoke_mats = [m_ground, m_trail]
	_vapor = AICineUtil.smoke_emitter(rig, m_vapor, {
		"amount": 40, "lifetime": 3.2, "box": Vector3(2.2, 9.0, 2.2), "dir": Vector3(0, -1, 0),
		"spread": 40.0, "vel": Vector2(0.4, 1.4), "gravity": Vector3(0, -0.8, 0), "scale": Vector2(1.4, 3.4),
		"alpha": 0.5, "local": false, "preprocess": 3.0, "grow": 0.5})
	_vapor.position = Vector3(0, 20.0, 0)
	_trench_a = _trench_emitter(m_ground, 1.0)
	_trench_b = _trench_emitter(m_ground, -1.0)
	_pad_cloud = AICineUtil.smoke_emitter(site, m_ground, {
		"amount": 72, "lifetime": 7.0, "sphere": 6.0, "dir": Vector3.UP, "spread": 80.0,
		"vel": Vector2(5.0, 12.0), "damping": Vector2(1.2, 2.5), "gravity": Vector3(0, 0.9, 0),
		"scale": Vector2(13.0, 24.0), "alpha": 0.62, "grow": 0.3})
	_pad_cloud.position = Vector3(0, 6.0, 0)
	_pad_cloud.emitting = false
	_trail = AICineUtil.smoke_emitter(self, m_trail, {
		"amount": 220, "lifetime": 6.0, "sphere": 1.6, "dir": Vector3(0, -1, 0), "spread": 10.0,
		"vel": Vector2(9.0, 18.0), "damping": Vector2(1.0, 2.0), "gravity": Vector3(0.5, 0.5, 0),
		"scale": Vector2(6.0, 11.0), "alpha": 0.6, "grow": 0.3,
		"aabb": AABB(Vector3(-200, -400, -200), Vector3(400, 900, 400))})
	_trail.emitting = false


func _trench_emitter(m: ShaderMaterial, side: float) -> GPUParticles3D:
	var p := AICineUtil.smoke_emitter(site, m, {
		"amount": 110, "lifetime": 8.0, "box": Vector3(4.0, 1.5, 1.0), "dir": Vector3(0, 0.12, side),
		"spread": 24.0, "vel": Vector2(18.0, 34.0), "damping": Vector2(2.5, 4.5), "gravity": Vector3(0, 1.5, 0),
		"scale": Vector2(10.0, 19.0), "alpha": 0.68, "grow": 0.28,
		"aabb": AABB(Vector3(-90, -10, -150), Vector3(180, 90, 300))})
	p.position = Vector3(0, 2.2, 21.0 * side)
	p.emitting = false
	return p


func _build_space() -> void:
	space_root = Node3D.new()
	space_root.name = "Space"
	space_root.visible = false
	add_child(space_root)
	var earth := ModelUtil.instance_model(ModelUtil.EARTH, EARTH_SIZE)
	space_root.add_child(earth)
	var r := EARTH_SIZE * 0.5 * 0.98
	earth.position = Vector3(0, -r - 175.0, -r * 0.55 - 320.0)
	earth.rotation_degrees = Vector3(12, 140, 0)
	ModelUtil.set_cast_shadows_recursive(earth, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	earth_atmo = AICineUtil.atmosphere(space_root, r * 1.03, earth.position, Color(0.35, 0.62, 1.0), 2.6, 1.3)


func _build_countdown_ui() -> void:
	_cd_flash = ColorRect.new()
	_cd_flash.color = Color(1.0, 0.82, 0.6, 0.0)
	_cd_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_content.add_child(_cd_flash)
	_cd_label = AICineUtil.label(ui_content, "", 190, AICineUtil.font(800), Color(1, 1, 1), 22, Color(1.0, 0.45, 0.1, 0.45))
	_cd_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cd_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cd_label.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.55))
	_cd_label.add_theme_constant_override(&"shadow_offset_y", 6)
	_cd_label.modulate.a = 0.0
	_layout_content(ui_root.size)


func _layout_content(size: Vector2) -> void:
	if _cd_label == null:
		return
	var s := size.y / 720.0
	_cd_label.add_theme_font_size_override(&"font_size", int(190 * s))
	_cd_label.add_theme_constant_override(&"outline_size", int(22 * s))
	_cd_label.size = Vector2(size.x, 300.0 * s)
	_cd_label.position = Vector2(0.0, size.y * 0.5 - 150.0 * s)
	_cd_label.pivot_offset = _cd_label.size * 0.5
	_cd_flash.position = Vector2.ZERO
	_cd_flash.size = size


# --- cues -------------------------------------------------------------------

func _start_countdown() -> void:
	_cd_player = sfx(&"countdown")
	_cd_start = time
	if log_enabled:
		print("COUNTDOWN START frame=%d t=%.4f music=%.4f player=%s" % [Engine.get_process_frames(), time, AudioManager.get_music_position(), str(_cd_player != null)])


func _update_countdown() -> void:
	if _cd_start < 0.0 or _cd_next >= ONSETS.size():
		return
	var heard := -1.0
	if _cd_player != null and is_instance_valid(_cd_player) and bool(_cd_player.get(&"playing")):
		heard = AudioManager.get_heard_position(_cd_player)
	var clock := time - _cd_start
	while _cd_next < ONSETS.size():
		var onset := ONSETS[_cd_next]
		var due := false
		if _cd_player == null:
			due = clock >= onset
		else:
			due = (heard >= onset) or clock >= onset + 0.2
		if not due:
			break
		_show_number(_cd_next, heard, clock)
		_cd_next += 1


func _show_number(i: int, heard: float, clock: float) -> void:
	if log_enabled:
		print("COUNTDOWN %s frame=%d voice_heard=%.4f clock=%.4f" % [CD_TEXT[i], Engine.get_process_frames(), heard, clock])
	var go := i == 3
	_cd_label.text = CD_TEXT[i]
	_cd_label.add_theme_color_override(&"font_color", Color(1.0, 0.86, 0.58) if go else Color(1, 1, 1))
	_cd_label.pivot_offset = _cd_label.size * 0.5
	if _cd_tw != null:
		_cd_tw.kill()
	if _cd_tw_out != null:
		_cd_tw_out.kill()
	# Fully visible on the trigger frame (same frame as the heard onset);
	# only the scale pops in.
	_cd_label.modulate.a = 1.0
	_cd_label.scale = Vector2.ONE * (1.5 if go else 1.3)
	_cd_tw = create_tween()
	_cd_tw.tween_property(_cd_label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_cd_tw_out = create_tween()
	if go:
		_cd_tw_out.tween_interval(0.55)
		_cd_tw_out.set_parallel(true)
		_cd_tw_out.tween_property(_cd_label, "modulate:a", 0.0, 0.6)
		_cd_tw_out.tween_property(_cd_label, "scale", Vector2.ONE * 1.6, 0.6).set_ease(Tween.EASE_IN)
	else:
		_cd_tw_out.tween_interval(0.5)
		_cd_tw_out.tween_property(_cd_label, "modulate:a", 0.0, 0.22)


func _ignite() -> void:
	sfx(&"rocket_ignition", 0.0)
	_engine_loop = loop(&"rocket_engine_loop", -6.0)
	shake(0.55, 3.2)
	_cd_flash.color.a = 0.0
	var tw := create_tween()
	tw.tween_property(_cd_flash, "color:a", 0.42, 0.06)
	tw.tween_property(_cd_flash, "color:a", 0.0, 0.5)
	_trench_a.emitting = true
	_trench_b.emitting = true
	at(T_GO + 0.35, func() -> void: _pad_cloud.emitting = true)
	_vapor.emitting = false


func _liftoff() -> void:
	sfx(&"liftoff_roar", 0.0)
	sfx(&"rocket_rumble", -2.0)
	shake(0.75, 3.0)
	_trail.emitting = true
	if _engine_loop >= 0:
		AudioManager.set_loop_volume(_engine_loop, 0.0)


func _enter_space() -> void:
	_in_space = true
	site.visible = false
	for p: GPUParticles3D in [_trench_a, _trench_b, _pad_cloud, _trail, _vapor]:
		p.emitting = false
		p.visible = false
	space_root.visible = true
	world_env.environment = env_space
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.light_energy = 1.7
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.4, -0.75, -0.5), Vector3.UP)
	earth_atmo.material_override.set_shader_parameter(&"sun_dir", Vector3(-0.4, 0.75, 0.5))
	rig.set_vacuum(true)
	rig.set_throttle(1.0)
	rig.plume_scale = 1.3
	if _engine_loop >= 0:
		stop_loop(_engine_loop, 0.25)
		_engine_loop = -1
	sfx(&"cinematic_hit", -4.0)


# --- per frame --------------------------------------------------------------

func _alt(t: float) -> float:
	var tau := t - T_LIFT
	if tau <= 0.0:
		return 0.0
	return 0.5 * 2.6 * tau * tau + 0.22 * tau * tau * tau


func _update(delta: float) -> void:
	var t := time
	_update_countdown()
	if _in_space:
		_update_space(t)
		return
	site.set_arms([AICineUtil.seg(t, 1.0, 3.4), AICineUtil.seg(t, 1.6, 4.0), AICineUtil.seg(t, 2.1, 4.6)])
	# Engine: ignition spool-up with a flash, then full thrust.
	if t >= T_GO:
		var k := AICineUtil.seg(t, T_GO, T_GO + 0.7)
		rig.set_throttle(0.25 + 0.75 * AICineUtil.ease_out(k) + 0.25 * exp(-(t - T_GO) * 6.0))
		_burn = minf(1.0, _burn + delta * 2.0)
	var alt := _alt(t)
	rig.position.y = _base_y + alt
	var near_pad := clampf(1.0 - alt / 140.0, 0.0, 1.0)
	site.set_burn(_burn * near_pad)
	for m in _smoke_mats:
		m.set_shader_parameter(&"glow_strength", _burn * (0.35 + 0.65 * near_pad))
	_trail.global_position = rig.get_exhaust_position() + Vector3(0, -3.0, 0)
	var altk := AICineUtil.smoother(AICineUtil.seg(t, 12.9, 15.6))
	sky_mat.set_shader_parameter(&"altitude", altk)
	env_ground.fog_density = 0.00055 * (1.0 - altk)
	env_ground.ambient_light_energy = 0.55 * (1.0 - altk * 0.6)
	_camera_ground(t, alt)


func _camera_ground(t: float, alt: float) -> void:
	var rp := rig.position
	if t < T0:
		var k := AICineUtil.smooth(t / T0)
		var from := Vector3(64, 4.5, 80).lerp(Vector3(54, 6.0, 66), k)
		cam_xform = AICineUtil.look(from, Vector3(-5, 26, 0), -1.5)
		cam_fov = 42.0
	elif t < T_C:
		var k := AICineUtil.seg(t, T0, T_C)
		var from := Vector3(1.8, 2.3, 37.0).lerp(Vector3(1.2, 2.5, 30.5), AICineUtil.smooth(k))
		cam_xform = AICineUtil.look(from, Vector3(0, 10.0, 0), 1.5)
		cam_fov = 52.0
	elif t < T_D:
		var k := AICineUtil.seg(t, T_C, T_D)
		var from := Vector3(-76, 3.0, 70).lerp(Vector3(-66, 3.6, 61), k)
		var target := Vector3(rp.x, rp.y + 17.0 + alt * 0.15, rp.z)
		cam_xform = AICineUtil.look(from, target, 0.0)
		cam_fov = 40.0 - 4.0 * k
	elif t < T_E:
		var k := AICineUtil.seg(t, T_D, T_E)
		var from := Vector3(AILaunchSite.TOWER_X + 2.5, AILaunchSite.TOWER_TOP + 2.6, 6.5)
		var target := rp + Vector3(0, 6.0 + 10.0 * k, 0)
		cam_xform = AICineUtil.look(from, target, -6.0 * k)
		cam_fov = 62.0
	else:
		var k := AICineUtil.seg(t, T_E, T_SPACE)
		var ang := deg_to_rad(-35.0 + 40.0 * k)
		var off := Vector3(cos(ang) * 30.0, -26.0, sin(ang) * 30.0)
		cam_xform = AICineUtil.look(rp + off, rp + Vector3(0, 26.0, 0), 4.0)
		cam_fov = 46.0


func _update_space(t: float) -> void:
	# Rocket climbs in from below-left, streaks past the camera (~16.6 s), then
	# accelerates away over the Earth limb toward deep space.
	var t_pass := 16.6
	var a := Vector3(-34.0, -60.0, 46.0)
	var b := Vector3(-7.0, -6.0, -16.0)
	var away := Vector3(0.14, 0.2, -1.0).normalized()
	var p: Vector3
	var vel: Vector3
	if t < t_pass:
		var k := AICineUtil.seg(t, T_SPACE, t_pass)
		var e := 1.0 - (1.0 - k) * (1.0 - k) * 0.5 - 0.5 * (1.0 - k)
		p = a.lerp(b, e)
		vel = (b - a).normalized().lerp(away, k * k).normalized()
	else:
		var tau := t - t_pass
		var bend := (b - a).normalized().lerp(away, minf(1.0, tau * 1.5)).normalized()
		p = b + away * (45.0 * tau + 60.0 * tau * tau) + (bend - away) * 6.0
		vel = bend
	var x := vel.cross(Vector3.UP).normalized()
	var z := x.cross(vel).normalized()
	rig.global_transform = Transform3D(Basis(x, vel, z), p)
	var fwd := Vector3(0, -0.07, -1.0) * 400.0
	var look_k := clampf(1.0 - absf(t - t_pass) / 1.6, 0.0, 1.0) * 0.3
	cam_xform = AICineUtil.look(Vector3.ZERO, fwd.lerp(p, look_k), 0.0)
	cam_fov = 50.0


func _on_skip() -> void:
	AudioManager.stop_music(0.6)
	var tw := fade_to(1.0, 0.5)
	tw.finished.connect(end)
