class_name ShipLighting
extends Node
## ============================================================================
##  Lighting controller of ShipInterior (child "Lighting").
##  Modes: &"normal", &"alarm", &"blackout", &"restored".
##  Works per zone (meta "zone" on Geometry meshes, lights and beacons):
##    * main lights (group ship_light_main) + light-panel emission
##    * emergency lights (group ship_light_emergency) + red lamp emission
##    * rotating beacons (group ship_beacon: pivot with SpotLight3D children)
##    * screens (alarm overlay / power), lit signs, LEDs
##  Blackout: ~1.3 s flicker, sparks at "spark_point" anchors, then red only.
##  Restored: rooms switch back on one by one (electrical first), warmer.
## ============================================================================

const RESTORE_ORDER: Array[String] = ["electrical", "spine_b", "armory", "spine_a", "food", "quarters", "neck", "bridge", "airlock"]
const EMISSIVE_SLOTS: Array[StringName] = [&"light", &"light_emergency", &"beacon", &"screen", &"signs_lit", &"led"]
const BEACON_SPEED := 4.2          ## rad/s
const WARM := Color(1.0, 0.86, 0.68)

var mode: StringName = &"normal"
var alarm := false

var _zones: Dictionary = {}        ## zone -> ZoneState
var _probes: Array[ReflectionProbe] = []
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _probe_level := 1.0
var _probe_target := 1.0
var _env: Environment
var _amb_energy := 0.38
var _amb_color := Color(0.32, 0.35, 0.42)
var _cam_pos := Vector3.ZERO
const AMBIENT_DARK := Color(0.42, 0.16, 0.16)
const SPARK_MAX := 4               ## spark showers per blackout (= VFX pool size)
const SPARK_RANGE := 16.0          ## only spark points this close to the camera


class ZoneState:
	var mats: Dictionary = {}                  ## slot -> ShaderMaterial
	var main: Array[Light3D] = []
	var emergency: Array[Light3D] = []
	var beacons: Array[Node3D] = []
	var level := 1.0                            ## applied main level
	var target := 1.0
	var delay := 0.0
	var flicker := 0.0
	var warmth := 0.0
	var emg := 0.0
	var emg_target := 0.0
	var beacons_on := false
	var screen_power := 1.0
	var screen_alarm := 0.0
	var dirty := true


func _ready() -> void:
	_rng.randomize()
	var ship := get_parent()
	var geo := ship.get_node_or_null(^"Geometry")
	if geo:
		for c in geo.get_children():
			var mi := c as MeshInstance3D
			if mi and mi.mesh and mi.has_meta(&"zone"):
				_bind_mesh(mi, String(mi.get_meta(&"zone")))
	var lights := ship.get_node_or_null(^"Lights")
	if lights:
		for c in lights.get_children():
			_bind_light(c)
	for n in ship.find_children("*", "ReflectionProbe", true, false):
		_probes.append(n as ReflectionProbe)
	var we := ship.get_node_or_null(^"WorldEnvironment") as WorldEnvironment
	if we and we.environment:
		_env = we.environment
		# base values live in metadata so a reloaded (cached) environment is not drifted
		_amb_energy = float(_env.get_meta(&"ambient_base_energy", _env.ambient_light_energy))
		_amb_color = _env.get_meta(&"ambient_base_color", _env.ambient_light_color)
	_apply_all(true)


func _zone(z: String) -> ZoneState:
	var s: ZoneState = _zones.get(z)
	if s == null:
		s = ZoneState.new()
		_zones[z] = s
	return s


func _bind_mesh(mi: MeshInstance3D, zone: String) -> void:
	var zs := _zone(zone)
	for i in mi.mesh.get_surface_count():
		var slot := StringName(mi.mesh.surface_get_name(i))
		if not EMISSIVE_SLOTS.has(slot):
			continue
		var m: ShaderMaterial = zs.mats.get(slot)
		if m == null:
			var src := mi.mesh.surface_get_material(i) as ShaderMaterial
			if src == null:
				continue
			m = src.duplicate() as ShaderMaterial
			zs.mats[slot] = m
		mi.set_surface_override_material(i, m)


func _bind_light(n: Node) -> void:
	if not n.has_meta(&"zone"):
		return
	var zs := _zone(String(n.get_meta(&"zone")))
	if n.is_in_group(&"ship_beacon"):
		zs.beacons.append(n as Node3D)
		return
	var l := n as Light3D
	if l == null:
		return
	if not l.has_meta(&"base_energy"):
		l.set_meta(&"base_energy", l.light_energy)
	if not l.has_meta(&"base_color"):
		l.set_meta(&"base_color", l.light_color)
	if l.is_in_group(&"ship_light_emergency"):
		zs.emergency.append(l)
	else:
		zs.main.append(l)


# ---------------------------------------------------------------------------- API
func set_mode(new_mode: StringName, instant: bool = false) -> void:
	var prev := mode
	mode = new_mode
	match new_mode:
		&"normal":
			for zs: ZoneState in _zones.values():
				_assign(zs, 1.0, 0.0, 0.0, false, 1.0, 0.0)
			_probe_target = 1.0
		&"alarm":
			for zs: ZoneState in _zones.values():
				_assign(zs, 0.7, 0.15, 1.0, true, 1.0, 1.0)
			_probe_target = 0.75
		&"blackout":
			for zs: ZoneState in _zones.values():
				_assign(zs, 0.0, 0.0, 1.0, true, 0.08, 1.0)
				if not instant:
					zs.flicker = _rng.randf_range(0.8, 1.5)
					zs.delay = _rng.randf_range(0.0, 0.25)
			_probe_target = 0.12
			if not instant:
				_spark_burst()
		&"restored":
			var i := 0
			for z in RESTORE_ORDER:
				var zs: ZoneState = _zones.get(z)
				if zs == null:
					continue
				_assign(zs, 0.88, 0.35, 0.0, true, 1.0, 0.0)
				if not instant and prev != &"restored":
					zs.delay = 0.35 + i * 0.45
					zs.flicker = _rng.randf_range(0.35, 0.7)
				i += 1
			for z: String in _zones:
				if not RESTORE_ORDER.has(z):
					_assign(_zones[z], 0.88, 0.35, 0.0, true, 1.0, 0.0)
			_probe_target = 0.9
		_:
			push_warning("ShipLighting: unknown mode %s" % new_mode)
			mode = prev
			return
	if alarm and new_mode != &"blackout":
		for zs: ZoneState in _zones.values():
			zs.beacons_on = true
	if instant:
		for zs: ZoneState in _zones.values():
			zs.delay = 0.0
			zs.flicker = 0.0
			zs.level = zs.target
			zs.emg = zs.emg_target
		_probe_level = _probe_target
	_apply_all(true)


func set_alarm(active: bool) -> void:
	alarm = active
	for zs: ZoneState in _zones.values():
		zs.beacons_on = active or mode == &"blackout" or mode == &"alarm" or mode == &"restored"
		zs.dirty = true


func _assign(zs: ZoneState, main: float, warmth: float, emg: float, beacons: bool, screen_power: float, screen_alarm: float) -> void:
	zs.target = main
	zs.warmth = warmth
	zs.emg_target = emg
	zs.beacons_on = beacons
	zs.screen_power = screen_power
	zs.screen_alarm = screen_alarm
	zs.delay = 0.0
	zs.flicker = 0.0
	zs.dirty = true


# ---------------------------------------------------------------------------- update
func _process(delta: float) -> void:
	_time += delta
	for zs: ZoneState in _zones.values():
		var changed := zs.dirty
		if zs.delay > 0.0:
			zs.delay -= delta
		elif zs.flicker > 0.0:
			zs.flicker -= delta
			var lit := _rng.randf() < (0.55 if zs.target > 0.0 else 0.4)
			zs.level = (maxf(zs.target, 0.9) if lit else 0.0) * _rng.randf_range(0.4, 1.1)
			if zs.flicker <= 0.0:
				zs.level = zs.target
			changed = true
		elif absf(zs.level - zs.target) > 0.001:
			zs.level = move_toward(zs.level, zs.target, delta * 2.5)
			changed = true
		if absf(zs.emg - zs.emg_target) > 0.001 and zs.delay <= 0.0:
			zs.emg = move_toward(zs.emg, zs.emg_target, delta * 1.5)
			changed = true
		if changed:
			_apply_zone(zs)
		if zs.beacons_on:
			for b in zs.beacons:
				b.rotate_y(BEACON_SPEED * delta)
	if absf(_probe_level - _probe_target) > 0.001:
		_probe_level = move_toward(_probe_level, _probe_target, delta * 0.8)
		for p in _probes:
			p.intensity = _probe_level
		_apply_ambient()
	# alarm pulse on the emergency lamps (emission only, cheap)
	if mode == &"alarm" or mode == &"blackout":
		var pulse := 0.55 + 0.45 * sin(_time * 5.0)
		for zs: ZoneState in _zones.values():
			var em: ShaderMaterial = zs.mats.get(&"light_emergency")
			if em:
				em.set_shader_parameter(&"power", maxf(zs.emg, 0.6) * pulse)


func _apply_all(force: bool) -> void:
	for zs: ZoneState in _zones.values():
		if force:
			zs.dirty = true
		_apply_zone(zs)
	for p in _probes:
		p.intensity = _probe_level
	_apply_ambient()


## Ambient follows the probe level: dim and reddish in a blackout, full in normal mode.
func _apply_ambient() -> void:
	if _env == null:
		return
	_env.ambient_light_energy = _amb_energy * (0.25 + 0.75 * _probe_level)
	_env.ambient_light_color = AMBIENT_DARK.lerp(_amb_color, clampf(_probe_level * 1.25 - 0.15, 0.0, 1.0))


func _apply_zone(zs: ZoneState) -> void:
	zs.dirty = false
	var lv := clampf(zs.level, 0.0, 1.5)
	for l in zs.main:
		var e: float = l.get_meta(&"base_energy", 1.0)
		var c: Color = l.get_meta(&"base_color", Color.WHITE)
		l.light_energy = e * lv
		l.light_color = c * Color(1, 1, 1).lerp(WARM, zs.warmth)
		l.visible = lv > 0.02
	for l in zs.emergency:
		var e: float = l.get_meta(&"base_energy", 1.0)
		l.light_energy = e * zs.emg
		l.visible = zs.emg > 0.02
	for b in zs.beacons:
		b.visible = zs.beacons_on
	var m: ShaderMaterial = zs.mats.get(&"light")
	if m:
		m.set_shader_parameter(&"power", lv)
	m = zs.mats.get(&"light_emergency")
	if m:
		m.set_shader_parameter(&"power", zs.emg)
	m = zs.mats.get(&"beacon")
	if m:
		m.set_shader_parameter(&"power", 1.0 if zs.beacons_on else 0.0)
	m = zs.mats.get(&"screen")
	if m:
		var sp := zs.screen_power * (0.25 + 0.75 * clampf(lv + zs.emg * 0.2, 0.0, 1.0)) if zs.screen_alarm < 0.5 else zs.screen_power
		m.set_shader_parameter(&"power", sp)
		m.set_shader_parameter(&"alarm", zs.screen_alarm)
	m = zs.mats.get(&"signs_lit")
	if m:
		m.set_shader_parameter(&"power", clampf(lv, 0.45, 1.0))
	m = zs.mats.get(&"led")
	if m:
		m.set_shader_parameter(&"power", clampf(lv + 0.25, 0.3, 1.0))


# ---------------------------------------------------------------------------- sparks
## Bursts at the spark points nearest to the camera only: the VFX pools (4 showers,
## 4 flash lights) would otherwise be spent on rooms the player cannot see.
func _spark_burst() -> void:
	var ship := get_parent()
	var pts: Array = ship.call(&"get_anchors", &"spark_point") if ship.has_method(&"get_anchors") else []
	var near: Array[Node3D] = []
	for p in pts:
		var n3 := p as Node3D
		if n3:
			near.append(n3)
	var cam := get_viewport().get_camera_3d()
	if cam:
		_cam_pos = cam.global_position
		near = near.filter(_is_near_camera)
		near.sort_custom(_closer_to_camera)
	for i in mini(near.size(), SPARK_MAX):
		var t := get_tree().create_timer(0.05 + 0.3 * i + _rng.randf_range(0.0, 0.25), false)
		t.timeout.connect(_spark_at.bind(near[i]))


func _is_near_camera(n: Node3D) -> bool:
	return n.global_position.distance_to(_cam_pos) < SPARK_RANGE


func _closer_to_camera(a: Node3D, b: Node3D) -> bool:
	return a.global_position.distance_squared_to(_cam_pos) < b.global_position.distance_squared_to(_cam_pos)


func _spark_at(n3: Node3D) -> void:
	if not is_instance_valid(n3) or not n3.is_inside_tree():
		return
	var pos := n3.global_position
	var nrm := n3.global_transform.basis.z.normalized()
	var vfx := get_node_or_null(^"/root/VFX")
	if vfx:
		vfx.call(&"spawn", &"spark_shower", pos, nrm)
		if _rng.randf() < 0.5:
			vfx.call(&"spawn", &"smoke_puff", pos, nrm)
	var audio := get_node_or_null(^"/root/AudioManager")
	if audio:
		audio.call(&"play_sfx", &"sparks", pos)
