class_name AIRocketRig
extends Node3D
## Rocket model (ModelUtil.ROCKET, nose +Y, bottom at local y = 0) plus engine
## effects: one layered plume per nozzle cluster (auto-detected from the
## model's "exhaust" material vertices), nozzle flares and an exhaust light.
## Used by all cutscenes: launch (sea-level plume), arrival/finale (vacuum).

const FLAME_SHADER := preload("res://shaders/cutscenes/rocket_flame.gdshader")

var model: Node3D
var height: float = 40.0
## Nozzle exits in rig space: x, y, z = exit centre, w = radius.
var nozzles: Array[Vector4] = []
var throttle: float = 0.0
var vacuum: bool = false
var flicker_amount: float = 0.1
var plume_scale: float = 1.0

var _plumes: Array[MeshInstance3D] = []
var _cores: Array[MeshInstance3D] = []
var _flares: Array[MeshInstance3D] = []
var _light: OmniLight3D
var _light_energy: float = 9.0
var _mat_plume: ShaderMaterial
var _mat_core: ShaderMaterial
var _mesh_sea: CylinderMesh
var _mesh_vac: CylinderMesh
var _mesh_core: CylinderMesh
var _t: float = 0.0
var _seed: float = 0.0


func build(h: float, light_range: float = 70.0, with_light: bool = true) -> void:
	height = h
	_seed = randf() * 100.0
	model = ModelUtil.instance_model(ModelUtil.ROCKET, h, ModelUtil.Align.BOTTOM)
	model.name = "RocketModel"
	add_child(model)
	_find_nozzles()
	_build_flames()
	if with_light:
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.62, 0.3)
		_light.omni_range = light_range
		_light.omni_attenuation = 1.3
		_light.shadow_enabled = false
		_light.light_energy = 0.0
		_light.position = _nozzle_centre() + Vector3(0, -h * 0.06, 0)
		add_child(_light)
	set_throttle(0.0)


func set_vacuum(on: bool) -> void:
	vacuum = on
	for p in _plumes:
		p.mesh = _mesh_vac if on else _mesh_sea
	_mat_plume.set_shader_parameter(&"core_color", Color(0.95, 0.93, 1.0) if on else Color(1.0, 0.95, 0.82))
	_mat_plume.set_shader_parameter(&"mid_color", Color(0.55, 0.62, 1.0) if on else Color(1.0, 0.56, 0.16))
	_mat_plume.set_shader_parameter(&"tail_color", Color(0.25, 0.2, 0.55) if on else Color(0.85, 0.22, 0.05))
	_mat_plume.set_shader_parameter(&"falloff", 2.4 if on else 1.6)
	_mat_core.set_shader_parameter(&"diamonds", 0.0 if on else 1.0)
	_update_flames()


func set_throttle(v: float) -> void:
	throttle = clampf(v, 0.0, 1.5)
	_update_flames()


func set_light_energy(e: float) -> void:
	_light_energy = e


## World-space centre of the nozzle exits.
func get_exhaust_position() -> Vector3:
	return to_global(_nozzle_centre())


func _nozzle_centre() -> Vector3:
	if nozzles.is_empty():
		return Vector3.ZERO
	var c := Vector3.ZERO
	for n in nozzles:
		c += Vector3(n.x, n.y, n.z)
	return c / float(nozzles.size())


func _process(delta: float) -> void:
	if throttle <= 0.001:
		return
	_t += delta
	_update_flames()


func _update_flames() -> void:
	var f := 1.0
	if throttle > 0.001:
		f = 1.0 + flicker_amount * (sin(_t * 31.0 + _seed) * 0.5 + sin(_t * 57.0 + _seed * 1.7) * 0.3 + sin(_t * 89.0) * 0.2)
	var on := throttle > 0.001
	for i in _plumes.size():
		var n := nozzles[i]
		var r := n.w
		var len_k := (0.35 + 0.65 * minf(throttle, 1.0)) * f * plume_scale
		var plume_len := r * (11.0 if vacuum else 15.0) * len_k
		var core_len := r * (3.0 if vacuum else 5.2) * len_k
		var p := _plumes[i]
		p.visible = on
		p.scale = Vector3(r, plume_len, r)
		p.position = Vector3(n.x, n.y - plume_len * 0.5, n.z)
		p.set_instance_shader_parameter(&"intensity", throttle * f * (0.55 if vacuum else 1.0))
		var c := _cores[i]
		c.visible = on
		c.scale = Vector3(r, core_len, r)
		c.position = Vector3(n.x, n.y - core_len * 0.5, n.z)
		c.set_instance_shader_parameter(&"intensity", throttle * f * 1.25)
		var fl := _flares[i]
		fl.visible = on
		AICineUtil.set_flare(fl, throttle * f * (1.4 if vacuum else 1.0))
	if _light != null:
		_light.visible = on
		_light.light_energy = _light_energy * throttle * f


func _build_flames() -> void:
	var noise := AICineUtil.noise()
	_mat_plume = ShaderMaterial.new()
	_mat_plume.shader = FLAME_SHADER
	_mat_plume.set_shader_parameter(&"noise_tex", noise)
	_mat_plume.set_shader_parameter(&"brightness", 1.7)
	_mat_core = ShaderMaterial.new()
	_mat_core.shader = FLAME_SHADER
	_mat_core.set_shader_parameter(&"noise_tex", noise)
	_mat_core.set_shader_parameter(&"core_color", Color(1.0, 1.0, 0.95))
	_mat_core.set_shader_parameter(&"mid_color", Color(1.0, 0.86, 0.55))
	_mat_core.set_shader_parameter(&"tail_color", Color(1.0, 0.55, 0.2))
	_mat_core.set_shader_parameter(&"brightness", 2.6)
	_mat_core.set_shader_parameter(&"falloff", 1.1)
	_mat_core.set_shader_parameter(&"scroll_speed", 4.0)
	_mat_core.set_shader_parameter(&"diamonds", 1.0)
	_mesh_sea = _cone(1.0, 2.3)
	_mesh_vac = _cone(1.0, 5.0)
	_mesh_core = _cone(0.82, 0.32)
	for n in nozzles:
		var p := MeshInstance3D.new()
		p.mesh = _mesh_sea
		p.material_override = _mat_plume
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.extra_cull_margin = 8.0
		add_child(p)
		_plumes.append(p)
		var c := MeshInstance3D.new()
		c.mesh = _mesh_core
		c.material_override = _mat_core
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(c)
		_cores.append(c)
		_flares.append(AICineUtil.flare(self, Vector3(n.x, n.y - n.w * 0.6, n.z), n.w * 9.0, Color(1.0, 0.78, 0.5), 0.0))


func _cone(top_r: float, bottom_r: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = 1.0
	m.radial_segments = 20
	m.rings = 6
	m.cap_top = false
	m.cap_bottom = false
	return m


## Nozzle exits from the AABB of the model's "exhaust" surfaces. Measured
## layout of rocket.glb (rig space): a central core cluster plus four boosters
## at (+-0.76 hx, +-0.64 hz) of the exhaust half-extents; radii 0.35/0.27 hx.
func _find_nozzles() -> void:
	nozzles.clear()
	var have := false
	var bb := AABB()
	for mi in ModelUtil.get_mesh_instances(model):
		if mi.mesh == null:
			continue
		var xf := _relative(mi)
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			var nm := String(mi.name) + " " + (m.resource_name if m != null else "")
			if not nm.to_lower().contains("exhaust"):
				continue
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			var step := maxi(1, verts.size() / 4000)
			for i in range(0, verts.size(), step):
				var p := xf * verts[i]
				if not have:
					bb = AABB(p, Vector3.ZERO)
					have = true
				else:
					bb = bb.expand(p)
	if not have:
		nozzles.append(Vector4(0.0, 0.0, 0.0, height * 0.045))
		return
	var c := bb.get_center()
	var hx := bb.size.x * 0.5
	var hz := bb.size.z * 0.5
	var y := bb.position.y + 0.05
	nozzles.append(Vector4(c.x, y + 0.1, c.z, hx * 0.35))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			nozzles.append(Vector4(c.x + sx * hx * 0.76, y, c.z + sz * hz * 0.64, hx * 0.27))
	if OS.is_debug_build() and "--cutscene-log" in OS.get_cmdline_user_args():
		print("ROCKET exhaust aabb ", bb, " nozzles ", nozzles)


func _relative(node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != self:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
