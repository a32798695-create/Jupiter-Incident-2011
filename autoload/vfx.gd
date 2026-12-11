extends Node
## ============================================================================
##  VFX — pooled visual effects (autoload "VFX").
##  OWNER: Subagent_3D_Interior_Assets. API below is a CONTRACT: keep names &
##  signatures. Effect ids: docs/ARCHITECTURE.md §5.2. Unknown ids never crash:
##  warn once and return null. Effects recycle themselves (per-id pools).
##  Particle nodes join "quality_particles" (Settings sets amount_ratio from
##  Settings.get_particle_scale()); effect lights are skipped on LOW quality.
##  Effects are built in code from the recipes below (GPUParticles3D + pooled
##  OmniLight3D flashes); geometry renders on visual layers 1 + 3 (vfx).
## ============================================================================

const TEX := "res://assets/textures/vfx/"
const ADD_SHADER := "res://shaders/vfx/vfx_additive.gdshader"
const VFX_LAYERS := 1 | 4
const MAX_LIGHTS := 4
const MAX_DECALS := 24
const DECAL_LIFE := 14.0
const DECAL_FADE := 3.0
const TRACER_SPEED := 150.0
const TRACER_LEN := 1.8
const TRACER_WIDTH := 0.05
const MAX_TRACERS := 24

const SPARK := [Color(1.0, 0.96, 0.78, 1.0), Color(1.0, 0.62, 0.2, 1.0), Color(0.95, 0.28, 0.06, 0.0)]
const SPARK_CYAN := [Color(0.85, 1.0, 1.0, 1.0), Color(0.35, 0.85, 1.0, 1.0), Color(0.1, 0.4, 1.0, 0.0)]
const SPARK_VIOLET := [Color(1.0, 0.9, 1.0, 1.0), Color(0.75, 0.45, 1.0, 1.0), Color(0.4, 0.15, 1.0, 0.0)]

var _recipes := {}
var _protos := {}
var _idle := {}
var _count := {}
var _active: Array[Dictionary] = []
var _lights: Array[OmniLight3D] = []
var _light_owner: Array = []
var _tracers: Array[Dictionary] = []
var _tracer_idle: Array[MeshInstance3D] = []
var _tracer_mesh: ArrayMesh
var _tracer_mat: ShaderMaterial
var _decals: Array[Dictionary] = []
var _decal_idle: Array[Decal] = []
var _mats := {}
var _curves := {}
var _warned := {}
var _container: Node3D
var _scene: Node
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_container = Node3D.new()
	_container.name = "Effects"
	add_child(_container)
	for i in MAX_LIGHTS:
		var l := OmniLight3D.new()
		l.name = "FlashLight%d" % i
		l.visible = false
		l.shadow_enabled = false
		l.omni_attenuation = 1.6
		l.distance_fade_enabled = true
		l.distance_fade_begin = 22.0
		l.distance_fade_length = 6.0
		_container.add_child(l)
		_lights.append(l)
		_light_owner.append(null)
	_define_recipes()


func _exit_tree() -> void:
	clear_all()
	for p in _protos.values():
		if is_instance_valid(p):
			(p as Node).free()
	_protos.clear()


# =============================================================================
#  Public API (contract)
# =============================================================================

## Spawns a one-shot effect at a world position, oriented so its local +Y
## follows `normal`. parent == null -> world space (current scene); with a parent
## the effect follows that node until it finishes.
func spawn(id: StringName, position: Vector3, normal: Vector3 = Vector3.UP, parent: Node = null) -> Node3D:
	if not _recipes.has(id):
		_warn(id)
		return null
	_sync_scene()
	var node := _take(id)
	if node == null:
		return null
	var xf := Transform3D(_basis_from_normal(normal, _rng.randf() * TAU), position)
	node.global_transform = xf
	node.visible = true
	for c in node.get_children():
		var p := c as GPUParticles3D
		if p:
			p.restart()
	var r: Dictionary = _recipes[id]
	var e := {"node": node, "id": id, "t": 0.0, "life": float(r["life"]), "light": -1, "follow": null,
			"offset": Transform3D.IDENTITY, "flicker": node.get_node_or_null(^"Arc")}
	var n3 := parent as Node3D
	if n3 and n3.is_inside_tree():
		e["follow"] = n3
		e["offset"] = n3.global_transform.affine_inverse() * xf
	if r.has("light") and _particle_scale() >= 0.5:
		e["light"] = _take_light(e, xf.origin + xf.basis.y * 0.12, r["light"])
	if e["flicker"]:
		(e["flicker"] as Node3D).visible = true
	_active.append(e)
	return node


## Short glowing laser bolt travelling from -> to at ~150 m/s (blaster shots).
func spawn_tracer(from: Vector3, to: Vector3, color: Color = Color(0.35, 0.9, 1.0)) -> void:
	var dist := from.distance_to(to)
	if dist < 0.05:
		return
	_sync_scene()
	var mi := _take_tracer()
	mi.set_instance_shader_parameter(&"tint", color)
	mi.set_instance_shader_parameter(&"fade", 1.0)
	mi.visible = true
	var t := {"mi": mi, "from": from, "dir": (to - from) / dist, "dist": dist, "t": 1.0 / 60.0}
	_tracers.append(t)
	_update_tracer(t)


## Persistent scorch/impact decal on a surface (auto-fades, capped count).
func spawn_decal(id: StringName, position: Vector3, normal: Vector3) -> void:
	if id != &"scorch":
		_warn(id)
		return
	_sync_scene()
	var d: Decal
	if not _decal_idle.is_empty():
		d = _decal_idle.pop_back()
	elif _decals.size() >= MAX_DECALS:
		d = _decals.pop_front()["d"]
	else:
		d = Decal.new()
		d.texture_albedo = load(TEX + "scorch.png")
		d.texture_normal = load(TEX + "scorch_n.png")
		d.cull_mask = 1
		d.upper_fade = 0.35
		d.lower_fade = 0.35
		d.normal_fade = 0.45
		d.albedo_mix = 0.92
		d.distance_fade_enabled = true
		d.distance_fade_begin = 18.0
		d.distance_fade_length = 4.0
		_container.add_child(d)
	var s := _rng.randf_range(0.8, 1.3)
	d.size = Vector3(0.22 * s, 0.14, 0.22 * s)
	d.global_transform = Transform3D(_basis_from_normal(normal, _rng.randf() * TAU), position + normal.normalized() * 0.01)
	d.modulate = Color(1, 1, 1, 1)
	d.visible = true
	_decals.append({"d": d, "t": 0.0})


func has_effect(id: StringName) -> bool:
	return _recipes.has(id) or id == &"scorch"


## Hides every running effect, tracer and decal (called automatically on scene change).
func clear_all() -> void:
	for i in range(_active.size() - 1, -1, -1):
		_release(i)
	for t in _tracers:
		_free_tracer(t["mi"])
	_tracers.clear()
	for d in _decals:
		(d["d"] as Decal).visible = false
		_decal_idle.append(d["d"])
	_decals.clear()


# =============================================================================
#  Frame update
# =============================================================================

## Effects belong to the scene they were spawned in: a scene change clears them.
func _sync_scene() -> void:
	var sc := get_tree().current_scene
	if sc != _scene:
		_scene = sc
		clear_all()


func _process(delta: float) -> void:
	_sync_scene()
	for i in range(_active.size() - 1, -1, -1):
		var e: Dictionary = _active[i]
		var t: float = e["t"] + delta
		e["t"] = t
		var node: Node3D = e["node"]
		var follow = e["follow"]
		if follow != null:
			if is_instance_valid(follow) and (follow as Node3D).is_inside_tree():
				node.global_transform = (follow as Node3D).global_transform * (e["offset"] as Transform3D)
			else:
				e["follow"] = null
		var li: int = e["light"]
		if li >= 0:
			_update_light(e, li, t)
		var arc = e["flicker"]
		if arc != null:
			_update_arc(arc as Node3D, t, float(_recipes[e["id"]].get("arc_time", 0.4)))
		if t >= float(e["life"]):
			_release(i)
	for i in range(_tracers.size() - 1, -1, -1):
		var tr: Dictionary = _tracers[i]
		tr["t"] = float(tr["t"]) + delta
		if not _update_tracer(tr):
			_free_tracer(tr["mi"])
			_tracers.remove_at(i)
	for i in range(_decals.size() - 1, -1, -1):
		var dd: Dictionary = _decals[i]
		var dt: float = dd["t"] + delta
		dd["t"] = dt
		if dt > DECAL_LIFE:
			var d: Decal = dd["d"]
			var k := 1.0 - (dt - DECAL_LIFE) / DECAL_FADE
			if k <= 0.0:
				d.visible = false
				_decal_idle.append(d)
				_decals.remove_at(i)
			else:
				d.modulate = Color(1, 1, 1, k)


func _update_light(e: Dictionary, li: int, t: float) -> void:
	var l := _lights[li]
	var cfg: Dictionary = _recipes[e["id"]]["light"]
	var dur: float = cfg.get("time", 0.12)
	var k := clampf(1.0 - t / dur, 0.0, 1.0)
	var energy: float = cfg.get("energy", 2.0) * k * k
	if cfg.get("flicker", false):
		energy *= _rng.randf_range(0.35, 1.25)
	l.light_energy = energy
	var follow = e["follow"]
	if follow != null:
		l.global_position = (e["node"] as Node3D).global_position
	if k <= 0.0:
		_free_light(li)
		e["light"] = -1


func _update_arc(arc: Node3D, t: float, dur: float) -> void:
	if t > dur:
		arc.visible = false
		return
	arc.visible = _rng.randf() < 0.78
	arc.basis = Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(_rng.randf_range(0.6, 1.2), _rng.randf_range(0.7, 1.15), 1.0))
	if _rng.randf() < 0.5:
		arc.basis = arc.basis * Basis(Vector3.FORWARD, PI)


# =============================================================================
#  Pools
# =============================================================================

func _take(id: StringName) -> Node3D:
	var idle: Array = _idle.get(id, [])
	while not idle.is_empty():
		var n = idle.pop_back()
		if is_instance_valid(n):
			return n
	var cap: int = int(_recipes[id].get("pool", 4))
	if int(_count.get(id, 0)) < cap:
		if not _protos.has(id):
			_protos[id] = _build(id)
		var node: Node3D = (_protos[id] as Node3D).duplicate()
		node.name = "%s_%d" % [id, int(_count.get(id, 0))]
		_container.add_child(node)
		_count[id] = int(_count.get(id, 0)) + 1
		return node
	# all busy: recycle the oldest running instance of this effect
	for i in _active.size():
		if _active[i]["id"] == id:
			var node: Node3D = _active[i]["node"]
			_release(i)
			_idle[id].erase(node)
			return node
	return null


func _release(i: int) -> void:
	var e: Dictionary = _active[i]
	_active.remove_at(i)
	var node: Node3D = e["node"]
	var li: int = e["light"]
	if li >= 0:
		_free_light(li)
	if not is_instance_valid(node):
		return
	node.visible = false
	for c in node.get_children():
		var p := c as GPUParticles3D
		if p:
			p.emitting = false
	if not _idle.has(e["id"]):
		_idle[e["id"]] = []
	_idle[e["id"]].append(node)


func _take_light(e: Dictionary, pos: Vector3, cfg: Dictionary) -> int:
	var best := -1
	for i in MAX_LIGHTS:
		if _light_owner[i] == null:
			best = i
			break
	if best < 0:
		return -1
	var l := _lights[best]
	_light_owner[best] = e
	l.light_color = cfg.get("color", Color(1, 0.7, 0.4))
	l.omni_range = cfg.get("range", 2.5)
	l.light_energy = cfg.get("energy", 2.0)
	l.global_position = pos
	l.visible = true
	return best


func _free_light(i: int) -> void:
	_light_owner[i] = null
	_lights[i].visible = false


func _take_tracer() -> MeshInstance3D:
	if not _tracer_idle.is_empty():
		return _tracer_idle.pop_back()
	if _tracers.size() >= MAX_TRACERS:
		var old: Dictionary = _tracers.pop_front()
		return old["mi"]
	if _tracer_mesh == null:
		_tracer_mesh = _strip_mesh()
		_tracer_mat = ShaderMaterial.new()
		_tracer_mat.shader = load(ADD_SHADER)
		_tracer_mat.set_shader_parameter(&"tex", load(TEX + "spark.png"))
		_tracer_mat.set_shader_parameter(&"energy", 4.0)
		_tracer_mat.set_shader_parameter(&"end_soft", 0.25)
	var mi := MeshInstance3D.new()
	mi.mesh = _tracer_mesh
	mi.material_override = _tracer_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = VFX_LAYERS
	_container.add_child(mi)
	return mi


func _free_tracer(mi: MeshInstance3D) -> void:
	mi.visible = false
	_tracer_idle.append(mi)


## Camera-facing ribbon from the tail to the head. Returns false when finished.
func _update_tracer(tr: Dictionary) -> bool:
	var travelled: float = float(tr["t"]) * TRACER_SPEED
	var dist: float = tr["dist"]
	var head := minf(travelled, dist)
	var tail := clampf(travelled - TRACER_LEN, 0.0, dist)
	if tail >= dist - 0.001:
		return false
	var dir: Vector3 = tr["dir"]
	var from: Vector3 = tr["from"]
	var a := from + dir * tail
	var b := from + dir * head
	var cam := get_viewport().get_camera_3d()
	var view := (cam.global_position - (a + b) * 0.5) if cam else Vector3.UP
	var side := dir.cross(view)
	if side.length_squared() < 1e-8:
		side = dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
	side = side.normalized()
	var n := (-dir).cross(side)
	var length := maxf(head - tail, 0.01)
	var mi: MeshInstance3D = tr["mi"]
	mi.global_transform = Transform3D(Basis(side * TRACER_WIDTH, n, -dir * length), a)
	# fade the last stretch as the bolt lands
	mi.set_instance_shader_parameter(&"fade", clampf((dist - tail) / TRACER_LEN, 0.25, 1.0))
	return true


## Unit quad in the XZ plane from z = 0 to z = -1 (x in [-0.5, 0.5]); length along V.
func _strip_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0.5, 0, -1), Vector3(-0.5, 0, -1)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[k])
		st.add_vertex(pts[k])
	return st.commit()


# =============================================================================
#  Effect recipes + construction
# =============================================================================

func _define_recipes() -> void:
	var smoke_grey := Color(0.44, 0.44, 0.46, 0.62)
	_recipes = {
		&"sparks": {"pool": 6, "emit": [_rs(18, 0.55, Vector2(2.5, 5.5), SPARK), _rf(0.22, 0.09, Color(1.0, 0.75, 0.4))],
				"light": {"color": Color(1.0, 0.72, 0.38), "energy": 2.2, "range": 2.6, "time": 0.14}},
		&"spark_shower": {"pool": 4, "emit": [_rs(44, 1.1, Vector2(1.5, 4.5), SPARK, 70.0, 0.085),
				_rf(0.4, 0.14, Color(1.0, 0.8, 0.5)),
				{"amount": 8, "life": 1.6, "burst": 0.5, "vel": Vector2(0.4, 1.4), "spread": 60.0, "gravity": Vector3(0, -6.0, 0),
					"size": Vector2(0.025, 0.025), "mat": "flash", "colors": SPARK, "life_rand": 0.4},
				_rsm(5, 1.8, Vector2(0.2, 0.5), 0.55, Color(0.4, 0.4, 0.42, 0.45))],
				"light": {"color": Color(1.0, 0.7, 0.35), "energy": 3.2, "range": 3.6, "time": 0.3, "flicker": true}},
		&"electric_arc": {"pool": 3, "arc": true, "arc_time": 0.45, "emit": [_rs(10, 0.4, Vector2(1.5, 3.5), SPARK_CYAN, 80.0, 0.05)],
				"light": {"color": Color(0.5, 0.72, 1.0), "energy": 2.6, "range": 3.0, "time": 0.45, "flicker": true}},
		&"smoke_puff": {"pool": 6, "emit": [_rsm(9, 1.8, Vector2(0.25, 0.7), 0.66, smoke_grey)]},
		&"smoke_vent": {"pool": 3, "emit": [_rsm(22, 2.4, Vector2(0.8, 1.6), 0.6, Color(0.46, 0.46, 0.48, 0.5), 15.0, 0.0, 0.2)]},
		&"steam_burst": {"pool": 3, "emit": [{"amount": 20, "life": 0.9, "burst": 0.75, "vel": Vector2(3.0, 5.0), "spread": 12.0,
				"gravity": Vector3(0, 0.3, 0), "damp": 3.2, "size": Vector2(0.35, 0.35), "scale": Vector2(0.7, 1.2), "mat": "smoke",
				"curve": "grow", "spin": true, "flipbook": true, "radius": 0.03,
				"colors": [Color(0.9, 0.92, 0.95, 0.0), Color(0.9, 0.92, 0.95, 0.5), Color(0.95, 0.96, 1.0, 0.0)]}]},
		&"muzzle_flash": {"pool": 6, "emit": [_rf(0.28, 0.06, Color(0.6, 0.92, 1.0), "star")],
				"light": {"color": Color(0.45, 0.88, 1.0), "energy": 2.5, "range": 2.5, "time": 0.07}},
		&"laser_impact": {"pool": 10, "emit": [_rf(0.3, 0.09, Color(0.55, 0.95, 1.0)), _rs(10, 0.35, Vector2(1.5, 3.5), SPARK_CYAN, 60.0, 0.05, -6.0),
				_rr(0.5, 0.22, Color(0.4, 0.9, 1.0, 0.9), false)],
				"light": {"color": Color(0.4, 0.88, 1.0), "energy": 1.6, "range": 1.8, "time": 0.1}},
		&"key_hit": {"pool": 8, "emit": [_rf(0.26, 0.08, Color(0.85, 0.55, 1.0)), _rs(14, 0.4, Vector2(1.8, 4.0), SPARK_VIOLET, 70.0, 0.055, -5.0)],
				"light": {"color": Color(0.75, 0.5, 1.0), "energy": 1.8, "range": 2.0, "time": 0.1}},
		&"key_explosion": {"pool": 4, "emit": [_rf(1.1, 0.22, Color(0.95, 0.8, 1.0)), _rs(40, 0.9, Vector2(3.0, 7.0), SPARK_VIOLET, 180.0, 0.09, -4.0),
				_rr(1.8, 0.35, Color(0.7, 0.5, 1.0, 0.8), true), _rsm(8, 1.6, Vector2(0.4, 1.2), 0.6, Color(0.25, 0.2, 0.3, 0.45), 180.0),
				_rsh(12, 1.2, Vector2(2.0, 5.0), Color(0.18, 0.16, 0.22))],
				"light": {"color": Color(0.85, 0.6, 1.0), "energy": 5.0, "range": 5.0, "time": 0.38}},
		&"breach_burst": {"pool": 2, "emit": [_rf(1.3, 0.26, Color(0.85, 0.92, 1.0)), _rs(50, 1.4, Vector2(4.0, 9.0), SPARK, 70.0, 0.1),
				_rsm(18, 2.2, Vector2(1.0, 3.0), 0.8, Color(0.55, 0.57, 0.6, 0.45), 50.0, 0.8, 0.05),
				_rsh(16, 1.6, Vector2(3.0, 7.0), Color(0.3, 0.31, 0.33))],
				"light": {"color": Color(0.85, 0.9, 1.0), "energy": 6.0, "range": 6.0, "time": 0.45, "flicker": true}},
		&"food_crumbs": {"pool": 3, "emit": [{"amount": 10, "life": 0.9, "burst": 0.9, "vel": Vector2(0.3, 1.0), "spread": 60.0,
				"gravity": Vector3(0, -9.8, 0), "size": Vector2(0.012, 0.012), "scale": Vector2(0.5, 1.2), "mat": "crumb", "spin": true,
				"colors": [Color(0.62, 0.45, 0.28), Color(0.55, 0.38, 0.22)]}]},
	}
	for id in _recipes:
		var r: Dictionary = _recipes[id]
		var life := 0.0
		for c: Dictionary in r["emit"]:
			var l: float = float(c["life"]) * (2.0 - float(c.get("burst", 0.9))) * (1.0 + float(c.get("life_rand", 0.0)) * 0.2)
			life = maxf(life, l)
		if r.has("light"):
			life = maxf(life, float(r["light"].get("time", 0.1)))
		if r.has("arc_time"):
			life = maxf(life, float(r["arc_time"]))
		r["life"] = life + 0.1


func _rf(size: float, life: float, col: Color, mat: String = "flash") -> Dictionary:
	return {"amount": 1, "life": life, "burst": 1.0, "vel": Vector2.ZERO, "gravity": Vector3.ZERO, "size": Vector2(size, size),
			"mat": mat, "curve": "pop", "colors": [col, Color(col.r, col.g, col.b, 0.0)], "spread": 0.0}


func _rs(n: int, life: float, vel: Vector2, cols: Array, spread: float = 55.0, size: float = 0.07, grav: float = -9.8) -> Dictionary:
	return {"amount": n, "life": life, "burst": 0.92, "vel": vel, "spread": spread, "gravity": Vector3(0, grav, 0), "damp": 0.6,
			"size": Vector2(size * 0.27, size * 1.7), "scale": Vector2(0.55, 1.15), "mat": "spark", "align": "vel", "colors": cols, "life_rand": 0.45}


func _rsm(n: int, life: float, vel: Vector2, size: float, col: Color, spread: float = 35.0, burst: float = 0.85, rise: float = 0.15) -> Dictionary:
	return {"amount": n, "life": life, "burst": burst, "vel": vel, "spread": spread, "gravity": Vector3(0, rise, 0), "damp": 0.8,
			"size": Vector2(size, size), "scale": Vector2(0.7, 1.2), "mat": "smoke", "curve": "grow", "spin": true, "flipbook": true,
			"colors": [Color(col.r, col.g, col.b, 0.0), col, Color(col.r * 1.1, col.g * 1.1, col.b * 1.1, 0.0)], "radius": 0.05, "life_rand": 0.3}


func _rr(size: float, life: float, col: Color, billboard: bool) -> Dictionary:
	return {"amount": 1, "life": life, "burst": 1.0, "vel": Vector2.ZERO, "gravity": Vector3.ZERO, "size": Vector2(size, size),
			"mat": "ring_bb" if billboard else "ring", "face_y": not billboard, "local": true, "curve": "ring",
			"colors": [col, Color(col.r, col.g, col.b, 0.0)], "spread": 0.0}


func _rsh(n: int, life: float, vel: Vector2, col: Color) -> Dictionary:
	return {"amount": n, "life": life, "burst": 0.95, "vel": vel, "spread": 75.0, "gravity": Vector3(0, -9.8, 0), "damp": 0.3,
			"size": Vector2(0.022, 0.022), "scale": Vector2(0.5, 1.3), "mat": "shard", "box": true, "spin": true, "colors": [col, col]}


func _build(id: StringName) -> Node3D:
	var r: Dictionary = _recipes[id]
	var root := Node3D.new()
	root.visible = false
	var i := 0
	for c: Dictionary in r["emit"]:
		var p := _emitter(c)
		p.name = "E%d" % i
		root.add_child(p)
		i += 1
	if r.get("arc", false):
		var arc := MeshInstance3D.new()
		arc.name = "Arc"
		arc.mesh = _arc_mesh()
		var m := ShaderMaterial.new()
		m.shader = load(ADD_SHADER)
		m.set_shader_parameter(&"tex", load(TEX + "bolt.png"))
		m.set_shader_parameter(&"energy", 3.5)
		m.set_shader_parameter(&"length_along_u", true)
		m.set_shader_parameter(&"end_soft", 0.15)
		arc.material_override = m
		arc.set_instance_shader_parameter(&"tint", Color(0.55, 0.8, 1.0, 1.0))
		arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arc.layers = VFX_LAYERS
		root.add_child(arc)
	return root


## Two crossed vertical quads (0.5 m tall) with the bolt texture along U.
func _arc_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [Vector3(1, 0, 0), Vector3(0, 0, 1)]:
		var s: Vector3 = side * 0.07
		var pts := [-s, s, s + Vector3(0, 0.5, 0), -s + Vector3(0, 0.5, 0)]
		var uvs := [Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_normal(side.cross(Vector3.UP))
			st.set_uv(uvs[k])
			st.add_vertex(pts[k])
	return st.commit()


func _emitter(c: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = int(c.get("amount", 8))
	p.lifetime = float(c.get("life", 1.0))
	p.one_shot = true
	p.explosiveness = float(c.get("burst", 0.9))
	p.randomness = 0.25
	p.fixed_fps = 30
	p.interpolate = true
	p.local_coords = bool(c.get("local", false))
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-4, -4, -4), Vector3(8, 8, 8))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.layers = VFX_LAYERS
	if c.get("align", "") == "vel":
		p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = float(c.get("spread", 30.0))
	var v: Vector2 = c.get("vel", Vector2(1, 2))
	pm.initial_velocity_min = v.x
	pm.initial_velocity_max = v.y
	pm.gravity = c.get("gravity", Vector3(0, -9.8, 0))
	var damp: float = c.get("damp", 0.0)
	pm.damping_min = damp * 0.7
	pm.damping_max = damp
	var sc: Vector2 = c.get("scale", Vector2.ONE)
	pm.scale_min = sc.x
	pm.scale_max = sc.y
	if c.has("curve"):
		pm.scale_curve = _curve(String(c["curve"]))
	pm.color_ramp = _gradient(c["colors"])
	pm.lifetime_randomness = float(c.get("life_rand", 0.2))
	if c.get("spin", false):
		pm.angle_min = -180.0
		pm.angle_max = 180.0
		pm.angular_velocity_min = -120.0
		pm.angular_velocity_max = 120.0
	var rad: float = c.get("radius", 0.0)
	if rad > 0.0:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = rad
	if c.get("flipbook", false):
		pm.anim_speed_min = 0.6
		pm.anim_speed_max = 1.0
		pm.anim_offset_min = 0.0
		pm.anim_offset_max = 0.5
	p.process_material = pm
	var mesh: PrimitiveMesh
	if c.get("box", false):
		var b := BoxMesh.new()
		var bs: Vector2 = c["size"]
		b.size = Vector3(bs.x, bs.y * 0.4, bs.x * 0.7)
		mesh = b
	else:
		var q := QuadMesh.new()
		q.size = c.get("size", Vector2(0.2, 0.2))
		if c.get("face_y", false):
			q.orientation = PlaneMesh.FACE_Y
		mesh = q
	mesh.material = _material(String(c.get("mat", "flash")))
	p.draw_pass_1 = mesh
	p.add_to_group(&"quality_particles")
	return p


func _material(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.disable_receive_shadows = true
	match key:
		"spark", "flash", "star", "ring", "ring_bb":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.disable_fog = true
			var tex := {"spark": "spark.png", "flash": "glow.png", "star": "flare.png", "ring": "ring.png", "ring_bb": "ring.png"}
			m.albedo_texture = load(TEX + String(tex[key]))
			m.albedo_color = Color(2.0, 1.9, 1.8) if key == "spark" else Color(2.0, 2.0, 2.0)
			if key != "spark" and key != "ring":
				m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		"smoke":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_texture = load(TEX + "smoke.png")
			m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.particles_anim_h_frames = 4
			m.particles_anim_v_frames = 4
			m.particles_anim_loop = false
			m.roughness = 1.0
			m.metallic_specular = 0.0
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"crumb":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.3
			m.albedo_texture = load(TEX + "glow.png")
			m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.roughness = 0.9
		"shard":
			m.roughness = 0.45
			m.metallic = 0.6
	_mats[key] = m
	return m


func _curve(name: String) -> CurveTexture:
	if _curves.has(name):
		return _curves[name]
	var cv := Curve.new()
	match name:
		"pop":
			cv.add_point(Vector2(0.0, 0.45))
			cv.add_point(Vector2(0.18, 1.0))
			cv.add_point(Vector2(1.0, 0.25))
		"grow":
			cv.add_point(Vector2(0.0, 0.35))
			cv.add_point(Vector2(1.0, 1.0), 0.4, 0.0)
		"ring":
			cv.add_point(Vector2(0.0, 0.12), 0.0, 2.2)
			cv.add_point(Vector2(1.0, 1.0))
		_:
			cv.add_point(Vector2(0.0, 1.0))
			cv.add_point(Vector2(1.0, 0.2))
	var ct := CurveTexture.new()
	ct.curve = cv
	_curves[name] = ct
	return ct


func _gradient(cols: Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var colors := PackedColorArray()
	for i in cols.size():
		offs.append(float(i) / maxf(cols.size() - 1, 1))
		colors.append(cols[i])
	g.offsets = offs
	g.colors = colors
	var gt := GradientTexture1D.new()
	gt.gradient = g
	gt.width = 64
	return gt


# =============================================================================
#  Helpers
# =============================================================================

func _basis_from_normal(normal: Vector3, spin: float) -> Basis:
	var y := normal.normalized() if normal.length_squared() > 1e-6 else Vector3.UP
	var ref := Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	return Basis(x, y, z) * Basis(Vector3.UP, spin)


func _particle_scale() -> float:
	var s := get_node_or_null(^"/root/Settings")
	if s and s.has_method(&"get_particle_scale"):
		return float(s.call(&"get_particle_scale"))
	return 1.0


func _warn(id: StringName) -> void:
	if not _warned.has(id):
		_warned[id] = true
		push_warning("VFX: unknown effect id '%s'" % id)
