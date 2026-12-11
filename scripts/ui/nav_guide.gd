class_name UINavGuide
extends Node3D
## Glowing animated floor path from the player (GameState.player) to the
## current navigation target (Events.nav_target_changed). Path from the ship
## navmesh via NavigationServer3D (fallback: straight line), refreshed ~3x/s,
## snapped to the floor (+3 cm) and rounded at corners; the ribbon mesh is
## rebuilt only when the path really changes. A light pillar + floor ring mark
## the destination. Unshaded/additive (visible in the blackout), no shadows.

const PATH_SHADER := preload("res://ui/shaders/nav_path.gdshader")
const BEACON_SHADER := preload("res://ui/shaders/nav_beacon.gdshader")

const REFRESH_INTERVAL := 0.33
const RIBBON_WIDTH := 0.42
const FLOOR_LIFT := 0.03
const ARRIVE_DISTANCE := 1.4
const CORNER_RADIUS := 0.75
const FLOOR_MASK := 1 # physics layer "world"
const SAME_PATH_TOLERANCE := 0.06

var target: Node3D = null
var label: String = ""

var _ribbon: MeshInstance3D
var _mesh: ArrayMesh
var _path_mat: ShaderMaterial
var _beacon: Node3D
var _beacon_mats: Array[ShaderMaterial] = []
var _refresh_left: float = 0.0
var _last_path := PackedVector3Array()
var _appear: float = 0.0


func _ready() -> void:
	_build()
	Events.nav_target_changed.connect(set_target)


## Sets (or clears with null) the destination. Also driven by Events.
func set_target(t: Node3D, text: String = "") -> void:
	target = t if t != null and is_instance_valid(t) else null
	label = text
	_last_path = PackedVector3Array()
	_refresh_left = 0.0


## Current smoothed path (global space, on the floor). Empty when hidden.
func get_current_path() -> PackedVector3Array:
	return _last_path


func _process(delta: float) -> void:
	var player := _player()
	var valid := player != null and _target_valid()
	var show := valid and _flat_distance(player.global_position, target.global_position) > ARRIVE_DISTANCE
	_appear = move_toward(_appear, 1.0 if show and not _last_path.is_empty() else 0.0, delta * 2.5)
	_path_mat.set_shader_parameter(&"appear", _appear)
	for m in _beacon_mats:
		m.set_shader_parameter(&"appear", _appear)
	_ribbon.visible = _appear > 0.001
	_beacon.visible = _ribbon.visible


func _physics_process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = REFRESH_INTERVAL
	var player := _player()
	if player == null or not _target_valid():
		return
	_refresh_path(player.global_position, target.global_position)


func _player() -> Node3D:
	var p: Node3D = GameState.player
	if p != null and is_instance_valid(p) and p.is_inside_tree():
		return p
	return null


func _target_valid() -> bool:
	return target != null and is_instance_valid(target) and target.is_inside_tree()


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ============================================================================ path

func _refresh_path(from: Vector3, to: Vector3) -> void:
	var path := PackedVector3Array()
	var map := get_world_3d().navigation_map
	if map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0:
		path = NavigationServer3D.map_get_path(map, from, to, true)
	if path.size() < 2:
		path = PackedVector3Array([from, Vector3(to.x, from.y, to.z)])
	path = _snap_to_floor(path)
	if _same_path(path, _last_path):
		return
	_last_path = path
	_rebuild(path)
	_beacon.global_position = path[path.size() - 1]


func _snap_to_floor(path: PackedVector3Array) -> PackedVector3Array:
	var space := get_world_3d().direct_space_state
	var out := PackedVector3Array()
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = FLOOR_MASK
	q.collide_with_areas = false
	for p in path:
		q.from = p + Vector3.UP * 0.6
		q.to = p + Vector3.DOWN * 2.2
		var hit := space.intersect_ray(q) if space != null else {}
		var y: float = (hit["position"] as Vector3).y if not hit.is_empty() else p.y
		out.append(Vector3(p.x, y + FLOOR_LIFT, p.z))
	return out


static func _same_path(a: PackedVector3Array, b: PackedVector3Array) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	if a[0].distance_to(b[0]) > 0.25:
		return false
	for i in range(1, a.size()):
		if a[i].distance_to(b[i]) > SAME_PATH_TOLERANCE:
			return false
	return true


## Rounds corners with short quadratic Bézier arcs.
static func _smooth(path: PackedVector3Array) -> PackedVector3Array:
	if path.size() < 3:
		return path
	var out := PackedVector3Array([path[0]])
	for i in range(1, path.size() - 1):
		var p := path[i]
		var len_in := p.distance_to(path[i - 1])
		var len_out := p.distance_to(path[i + 1])
		if len_in < 0.01 or len_out < 0.01:
			continue
		var a := p + (path[i - 1] - p) / len_in * minf(CORNER_RADIUS, len_in * 0.45)
		var b := p + (path[i + 1] - p) / len_out * minf(CORNER_RADIUS, len_out * 0.45)
		out.append(a)
		for k in range(1, 5):
			var t := k / 5.0
			out.append(a.lerp(p, t).lerp(p.lerp(b, t), t))
		out.append(b)
	out.append(path[path.size() - 1])
	return out


func _rebuild(raw: PackedVector3Array) -> void:
	var pts := _smooth(raw)
	var n := pts.size()
	var dist := PackedFloat32Array()
	dist.resize(n)
	for i in range(1, n):
		dist[i] = dist[i - 1] + pts[i].distance_to(pts[i - 1])
	var total := dist[n - 1]
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var idx := PackedInt32Array()
	var half := RIBBON_WIDTH * 0.5
	for i in n:
		var tangent := pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
		tangent.y = 0.0
		if tangent.length_squared() < 1e-6:
			tangent = Vector3.FORWARD
		var side := tangent.normalized().cross(Vector3.UP) * half
		verts.append(pts[i] - side)
		verts.append(pts[i] + side)
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
		uvs.append(Vector2(0.0, dist[i]))
		uvs.append(Vector2(1.0, dist[i]))
		var d := Vector2(dist[i], total - dist[i])
		uv2s.append(d)
		uv2s.append(d)
		if i < n - 1:
			var v := i * 2
			idx.append_array(PackedInt32Array([v, v + 1, v + 2, v + 1, v + 3, v + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = idx
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


# ============================================================================ build

func _build() -> void:
	_mesh = ArrayMesh.new()
	_path_mat = ShaderMaterial.new()
	_path_mat.shader = PATH_SHADER
	_ribbon = MeshInstance3D.new()
	_ribbon.name = "Ribbon"
	_ribbon.top_level = true
	_ribbon.mesh = _mesh
	_ribbon.material_override = _path_mat
	_ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ribbon.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_ribbon.visible = false
	add_child(_ribbon)

	_beacon = Node3D.new()
	_beacon.name = "Beacon"
	_beacon.top_level = true
	_beacon.visible = false
	add_child(_beacon)
	var pillar := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.75, 2.6)
	q.center_offset = Vector3(0.0, 1.3, 0.0)
	pillar.mesh = q
	pillar.material_override = _beacon_material(0)
	pillar.extra_cull_margin = 1.0
	_beacon.add_child(pillar)
	var ring := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.8, 1.8)
	ring.mesh = pm
	ring.position.y = 0.005
	ring.material_override = _beacon_material(1)
	_beacon.add_child(ring)
	for mi: MeshInstance3D in [pillar, ring]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func _beacon_material(mode: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BEACON_SHADER
	m.set_shader_parameter(&"mode", mode)
	_beacon_mats.append(m)
	return m
