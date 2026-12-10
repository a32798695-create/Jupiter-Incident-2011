extends RefCounted
## Build context for the ship: geometry partitions (one MeshBuilder per zone),
## colliders, navmesh obstacles, lights, anchors, devices, room zones, occluders.

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")

var zones: Dictionary = {}          ## zone -> MB
var colliders: Array = []           ## [AABB]
var nav_obstacles: Array = []       ## [AABB] (extruded furniture footprints)
var lights: Array = []              ## Dictionary per light
var beacons: Array = []             ## {zone, pos}
var anchors: Array = []             ## {name, group, xf}
var devices: Array = []             ## {name, scene, xf}
var room_zones: Array = []          ## {room_id, room_name, aabb}
var occluders: Array = []           ## [AABB]
var zone_rooms: Dictionary = {}     ## zone -> room id (for lighting order)


func mb(zone: String) -> MB:
	var m: MB = zones.get(zone)
	if m == null:
		m = MB.new()
		zones[zone] = m
	return m


## role: "main" | "emergency" | "shine". opts: range, energy, color, spot (Vector3 dir),
## angle, shadow ("light" | "ultra" | "")
func add_light(zone: String, role: String, pos: Vector3, opts: Dictionary = {}) -> void:
	var d := opts.duplicate()
	d["zone"] = zone
	d["role"] = role
	d["pos"] = pos
	lights.append(d)


func add_beacon(zone: String, pos: Vector3) -> void:
	beacons.append({"zone": zone, "pos": pos})


func box_collider(p0: Vector3, p1: Vector3) -> void:
	var mn := Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z))
	var mx := Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))
	colliders.append(AABB(mn, mx - mn))


## Furniture: collider (to `top`) + nav obstacle extruded to 2.4 m.
func furniture(p0: Vector3, p1: Vector3, collide: bool = true) -> void:
	var mn := Vector3(minf(p0.x, p1.x), 0.0, minf(p0.z, p1.z))
	var mx := Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))
	if collide:
		colliders.append(AABB(Vector3(mn.x, maxf(minf(p0.y, p1.y), 0.0), mn.z), Vector3(mx.x - mn.x, mx.y - maxf(minf(p0.y, p1.y), 0.0), mx.z - mn.z)))
	nav_obstacles.append(AABB(mn, Vector3(mx.x - mn.x, 2.4, mx.z - mn.z)))


## Marker; yaw_deg rotates about Y (yaw 0 -> -Z forward).
func anchor(name: String, group: String, pos: Vector3, yaw_deg: float = 0.0) -> void:
	anchors.append({"name": name, "group": group, "xf": Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)})


## Marker oriented by an explicit basis (spark points: -Z into the surface).
func anchor_basis(name: String, group: String, xf: Transform3D) -> void:
	anchors.append({"name": name, "group": group, "xf": xf})


func device(name: String, scene: String, pos: Vector3, yaw_deg: float) -> void:
	devices.append({"name": name, "scene": scene, "xf": Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)})


func room(room_id: String, room_name: String, p0: Vector3, p1: Vector3) -> void:
	var mn := Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z))
	var mx := Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))
	room_zones.append({"room_id": room_id, "room_name": room_name, "aabb": AABB(mn, mx - mn)})


func occluder(p0: Vector3, p1: Vector3) -> void:
	var mn := Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z))
	var mx := Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))
	occluders.append(AABB(mn, mx - mn))
