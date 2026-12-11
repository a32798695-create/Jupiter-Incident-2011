class_name ShipSpaceView
extends Node3D
## ============================================================================
##  What is visible through the ship windows (contract §4.8): Jupiter + sun.
##  Everything here lives on visual layer 20 ("space") only; the child "Sun"
##  DirectionalLight3D has cull_mask = layer 20, so it never lights the interior.
##  Modes: &"cruise" (small, far ahead), &"orbit" (huge, drifting past),
##  &"departure" (behind the ship, shrinking). Transitions blend over ~8 s.
## ============================================================================

const SPACE_LAYER := 1 << 19
const PLANET_DIAMETER_RATIO := 0.5556   ## planet diameter / fitted size (ring hidden)
const RING_NODE := "pierscien_Pierscien_0"
const ATMO_SHADER := preload("res://shaders/ship/jupiter_atmosphere.gdshader")

## Per mode: planet direction (from the ship), distance, radius, sun direction (towards the sun).
const STATES := {
	&"cruise": {"dir": Vector3(0.06, -0.03, -1.0), "dist": 3600.0, "radius": 70.0, "sun": Vector3(0.55, 0.32, 0.75)},
	&"orbit": {"dir": Vector3(-0.36, -0.16, -0.92), "dist": 2600.0, "radius": 1300.0, "sun": Vector3(0.78, 0.22, -0.3)},
	&"departure": {"dir": Vector3(0.25, -0.08, 0.96), "dist": 3700.0, "radius": 260.0, "sun": Vector3(0.6, 0.3, -0.7)},
}

@export var transition_time := 8.0
@export var orbit_drift_deg := 18.0          ## azimuth swing of the planet in orbit
@export var orbit_drift_period := 150.0      ## seconds
@export var spin_speed := 0.006              ## planet rotation (rad/s), bands drift

var mode: StringName = &"cruise"

var _from: Dictionary = STATES[&"cruise"]
var _to: Dictionary = STATES[&"cruise"]
var _blend := 1.0
var _time := 0.0
var _planet: Node3D
var _spin: Node3D
var _atmo_mat: ShaderMaterial
var _env: Environment

@onready var _sun: DirectionalLight3D = get_node_or_null(^"Sun") as DirectionalLight3D


func _ready() -> void:
	var we := get_parent().get_node_or_null(^"WorldEnvironment") as WorldEnvironment
	if we:
		_env = we.environment
	_spawn_planet()
	_apply(0.0)


func _spawn_planet() -> void:
	_planet = Node3D.new()
	_planet.name = "Jupiter"
	add_child(_planet)
	_spin = Node3D.new()
	_spin.name = "Spin"
	_spin.rotation = Vector3(deg_to_rad(3.1), 0.0, 0.0)   # axial tilt
	_planet.add_child(_spin)
	if ResourceLoader.exists(ModelUtil.JUPITER):
		var model := ModelUtil.instance_model(ModelUtil.JUPITER, 1.0 / PLANET_DIAMETER_RATIO)
		if model:
			_spin.add_child(model)
			var ring := model.find_child(RING_NODE, true, false)
			if ring is Node3D:
				(ring as Node3D).visible = false
			for mi in ModelUtil.get_mesh_instances(model):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for i in mi.get_surface_override_material_count():
					var m := mi.get_active_material(i) as BaseMaterial3D
					if m:
						m = m.duplicate() as BaseMaterial3D
						m.disable_fog = true
						m.roughness = 0.9
						m.metallic_specular = 0.2
						mi.set_surface_override_material(i, m)
	else:
		push_warning("ShipSpaceView: Jupiter model missing: " + ModelUtil.JUPITER)
	# thin atmosphere rim (additive fresnel, brighter on the day side)
	var atmo := MeshInstance3D.new()
	atmo.name = "Atmosphere"
	var sm := SphereMesh.new()
	sm.radius = 0.515
	sm.height = 1.03
	sm.radial_segments = 64
	sm.rings = 32
	atmo.mesh = sm
	_atmo_mat = ShaderMaterial.new()
	_atmo_mat.shader = ATMO_SHADER
	atmo.material_override = _atmo_mat
	atmo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_planet.add_child(atmo)
	ModelUtil.set_layers_recursive(_planet, SPACE_LAYER)


func set_mode(new_mode: StringName, instant: bool = false) -> void:
	if not STATES.has(new_mode):
		push_warning("ShipSpaceView: unknown mode %s" % new_mode)
		return
	_from = _current()
	_to = STATES[new_mode]
	mode = new_mode
	_blend = 1.0 if instant else 0.0


var _last_sun := Vector3.ZERO
var _sky_drift := 0.0


func _process(delta: float) -> void:
	_time += delta
	if _blend < 1.0:
		_blend = minf(1.0, _blend + delta / maxf(transition_time, 0.01))
	_apply(delta)


func _current() -> Dictionary:
	var t := smoothstep(0.0, 1.0, _blend)
	var a: Vector3 = _from["dir"]
	var b: Vector3 = _to["dir"]
	var sa: Vector3 = _from["sun"]
	var sb: Vector3 = _to["sun"]
	return {
		"dir": a.normalized().slerp(b.normalized(), t),
		"dist": lerpf(_from["dist"], _to["dist"], t),
		"radius": exp(lerpf(log(float(_from["radius"])), log(float(_to["radius"])), t)),
		"sun": sa.normalized().slerp(sb.normalized(), t),
	}


func _apply(delta: float) -> void:
	if _planet == null:
		return
	var s := _current()
	var dir: Vector3 = s["dir"]
	var orbit_w := smoothstep(0.0, 1.0, _blend) if mode == &"orbit" else 0.0
	if orbit_w > 0.0:
		var swing := deg_to_rad(orbit_drift_deg) * sin(_time * TAU / orbit_drift_period) * orbit_w
		dir = dir.rotated(Vector3.UP, swing)
		dir = dir.rotated(Vector3.RIGHT, 0.04 * sin(_time * TAU / (orbit_drift_period * 0.61)) * orbit_w)
	var radius: float = s["radius"]
	_planet.position = dir * float(s["dist"])
	_planet.scale = Vector3.ONE * radius * 2.0
	_spin.rotate_y(spin_speed * delta)
	# the sun only moves during a view transition: skip redundant light/material updates
	var sun_dir: Vector3 = (s["sun"] as Vector3).normalized()
	if sun_dir.distance_squared_to(_last_sun) > 1e-8:
		_last_sun = sun_dir
		if _sun:
			_sun.basis = Basis.looking_at(-sun_dir, Vector3.UP if absf(sun_dir.y) < 0.95 else Vector3.FORWARD)
		if _atmo_mat:
			_atmo_mat.set_shader_parameter(&"sun_dir_world", sun_dir)
	# slow orbital star drift, applied in small steps (~2 Hz) instead of every frame
	if _env and orbit_w > 0.0:
		_sky_drift += delta * 0.0025 * orbit_w
		if _sky_drift > 0.0012:
			_env.sky_rotation.y += _sky_drift
			_sky_drift = 0.0
