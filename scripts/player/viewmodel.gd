class_name GPViewmodel
extends Node3D
## First-person viewmodel rig, child of the player camera (local space = camera
## space). Everything attached renders on visual layer 2 ("viewmodel"), casts no
## shadows. Composes every frame:
##   rest pose + look sway + walk bob + breathing + sprint pose + landing dip +
##   wall retraction + recoil springs + animation channels (equip / reload /
##   lower) written by GPBlasterController and GPEatController.

const VIEW_LAYER_BITS: int = 1 << 1
const MASK_WORLD: int = 1

## Where the weapon's Grip marker sits in camera space (m).
@export var hand_position: Vector3 = Vector3(0.165, -0.185, -0.29)
## Rest rotation of the weapon (degrees, x pitch, y yaw, z roll).
@export var hand_rotation_deg: Vector3 = Vector3(1.2, 2.2, 0.0)
@export var sway_rot_per_dps: float = 0.012
@export var sway_pos_per_dps: float = 0.00008
@export var sway_max_deg: float = 5.5
@export var sway_max_offset: float = 0.022
@export var sway_smoothing: float = 11.0
@export var bob_offset: Vector3 = Vector3(0.010, 0.008, 0.0)
@export var sprint_pos: Vector3 = Vector3(-0.03, -0.045, 0.035)
@export var sprint_rot_deg: Vector3 = Vector3(-16.0, 26.0, 9.0)
@export var retract_ray_length: float = 0.78
@export var retract_full_distance: float = 0.36

## Animation channels (written by controllers, read every frame).
var equip_pos: Vector3 = Vector3.ZERO
var equip_rot_deg: Vector3 = Vector3.ZERO
var reload_pos: Vector3 = Vector3.ZERO
var reload_rot_deg: Vector3 = Vector3.ZERO
## 0 = weapon up, 1 = lowered out of view (eating, mini-game...).
var lower: float = 0.0

var weapon_pivot: Node3D
var weapon: Node3D

var _player: Node3D
var _camera: Camera3D
var _recoil_pos := GPSpring.new(260.0, 22.0, 0.12)
var _recoil_rot := GPSpring.new(300.0, 21.0, 0.5)
var _land := GPSpring.new(110.0, 12.0, 0.2)
var _sway_rot := Vector3.ZERO
var _sway_pos := Vector3.ZERO
var _retract := 0.0
var _time := 0.0
var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	_camera = get_parent() as Camera3D
	var n: Node = self
	while n != null and not (n is CharacterBody3D):
		n = n.get_parent()
	_player = n as Node3D
	weapon_pivot = Node3D.new()
	weapon_pivot.name = "WeaponPivot"
	add_child(weapon_pivot)
	_ray.collision_mask = MASK_WORLD
	_ray.collide_with_areas = false
	if _player is CollisionObject3D:
		_ray.exclude = [(_player as CollisionObject3D).get_rid()]


## Attaches a weapon visual so that its "Grip" marker is at the hand position.
func attach_weapon(node: Node3D) -> void:
	if weapon and is_instance_valid(weapon):
		weapon.queue_free()
	weapon = node
	weapon_pivot.add_child(weapon)
	var grip := weapon.get_node_or_null(^"Grip") as Node3D
	if grip:
		weapon.position = -_relative_xf(weapon, grip).origin
	else:
		weapon.position = Vector3(0.0, 0.06, 0.08)
	prepare_view_node(weapon)


## Puts a node (and all children) on the viewmodel layer without shadows.
static func prepare_view_node(node: Node) -> void:
	ModelUtil.set_layers_recursive(node, VIEW_LAYER_BITS)
	ModelUtil.set_cast_shadows_recursive(node, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_disable_shadows_recursive(node)


static func _disable_shadows_recursive(node: Node) -> void:
	if node is Light3D:
		(node as Light3D).shadow_enabled = false
	for c in node.get_children():
		_disable_shadows_recursive(c)


func get_weapon() -> Node3D:
	return weapon


## Global position of the weapon muzzle (falls back to a point ahead of the camera).
func get_muzzle_position() -> Vector3:
	if weapon and is_instance_valid(weapon) and weapon.visible:
		var m := weapon.get_node_or_null(^"Muzzle") as Node3D
		if m:
			return m.global_position
	if _camera:
		return _camera.global_transform * Vector3(0.12, -0.12, -0.6)
	return global_position


## 0..1 how much the weapon is pushed back by a wall.
func get_retract() -> float:
	return _retract


## Recoil kick for one shot (strength ~1).
func kick(strength: float = 1.0) -> void:
	# Spring units are metres / radians; impulses are velocities.
	_recoil_pos.impulse(Vector3(randf_range(-0.07, 0.07), 0.16, 1.05) * strength)
	_recoil_rot.impulse(Vector3(deg_to_rad(7.5), deg_to_rad(randf_range(-2.0, 2.0)), deg_to_rad(randf_range(-3.0, 3.0))) * 20.0 * strength)


func on_landed(impact: float) -> void:
	_land.impulse(Vector3(0.0, -0.9 * clampf(impact, 0.0, 1.0) - 0.15, 0.0))


func _process(delta: float) -> void:
	_time += delta
	var look := Vector2.ZERO
	var bob_phase := 0.0
	var bob_amount := 0.0
	var sprint_t := 0.0
	if _player:
		if _player.has_method(&"get_last_look_delta"):
			look = _player.call(&"get_last_look_delta")
		bob_phase = float(_player.get(&"bob_phase"))
		bob_amount = float(_player.get(&"bob_amount"))
		sprint_t = float(_player.get(&"sprint_t"))
	var dt := maxf(delta, 0.0001)
	var rate := look / dt # degrees per second
	var k := 1.0 - exp(-sway_smoothing * delta)
	var tr := Vector3(rate.y * sway_rot_per_dps, rate.x * sway_rot_per_dps, rate.x * sway_rot_per_dps * 0.7)
	tr = tr.clamp(Vector3.ONE * -sway_max_deg, Vector3.ONE * sway_max_deg)
	_sway_rot = _sway_rot.lerp(tr, k)
	var tp := Vector3(-rate.x * sway_pos_per_dps, rate.y * sway_pos_per_dps, 0.0)
	tp = tp.clamp(Vector3.ONE * -sway_max_offset, Vector3.ONE * sway_max_offset)
	_sway_pos = _sway_pos.lerp(tp, k)

	var bob := Vector3(
		sin(bob_phase) * bob_offset.x,
		(-cos(bob_phase * 2.0 + 0.5) * 0.5 - 0.5) * bob_offset.y,
		0.0
	) * bob_amount
	var breath := Vector3(0.0, sin(_time * 1.7) * 0.0016, 0.0)
	var breath_rot := Vector3(sin(_time * 1.3) * 0.35, sin(_time * 0.9) * 0.2, 0.0)

	# Wall retraction.
	var target_retract := 0.0
	if _camera and _camera.is_inside_tree():
		var from := _camera.global_position
		_ray.from = from
		_ray.to = from + (-_camera.global_basis.z) * retract_ray_length
		var hit: Dictionary = _camera.get_world_3d().direct_space_state.intersect_ray(_ray)
		if not hit.is_empty():
			var d := from.distance_to(hit.get("position", from) as Vector3)
			target_retract = clampf(1.0 - (d - retract_full_distance) / (retract_ray_length - retract_full_distance), 0.0, 1.0)
	_retract = lerpf(_retract, target_retract, 1.0 - exp(-12.0 * delta))

	var rp := _recoil_pos.step(delta)
	var rr := _recoil_rot.step(delta)
	var lp := _land.step(delta)

	var low := lower * lower * (3.0 - 2.0 * lower) # smoothstep
	var pos := hand_position + _sway_pos + bob + breath + lp
	pos += sprint_pos * sprint_t
	pos += Vector3(-0.025, -0.035, 0.15) * _retract
	pos += Vector3(0.02, -0.3, 0.06) * low
	pos += rp
	pos += equip_pos + reload_pos
	var rot_deg := hand_rotation_deg + _sway_rot + breath_rot
	rot_deg += sprint_rot_deg * sprint_t
	rot_deg += Vector3(30.0, 14.0, 7.0) * _retract
	rot_deg += Vector3(-32.0, 12.0, -8.0) * low
	rot_deg += equip_rot_deg + reload_rot_deg
	var rot := Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)) + rr
	weapon_pivot.transform = Transform3D(Basis.from_euler(rot), pos)


static func _relative_xf(root: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
