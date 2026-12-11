extends CharacterBody3D
## Dummy player for AI tests: duck-typed like the real player (take_damage,
## get_camera, is_dead, heal), strafes along a loop so keys must chase it.

var world: Node = null
var health: float = 100.0
var moving: bool = true
var _t: float = 0.0
var _route: Array[Vector3] = [Vector3(-6, 0, 9), Vector3(-10, 0, 9), Vector3(-11, 0, -8), Vector3(-2, 0, -10),
	Vector3(-1, 0, 6), Vector3(-6, 0, 9)]
var _ri: int = 0


func setup(w: Node) -> void:
	world = w
	add_to_group(&"player")


func get_camera() -> Camera3D:
	return get_node_or_null("Camera3D") as Camera3D


func is_dead() -> bool:
	return health <= 0.0


func heal(amount: float) -> void:
	health = minf(100.0, health + amount)


func take_damage(amount: float, source_position: Vector3 = Vector3.INF, kind: StringName = &"generic") -> void:
	if world != null and world.has_method(&"on_player_damaged"):
		world.call(&"on_player_damaged", amount, source_position, kind)
	if world != null and bool(world.get(&"god_mode")):
		return
	health -= amount


func _physics_process(delta: float) -> void:
	_t += delta
	if not moving or world == null or not bool(world.get(&"player_moves")):
		velocity = Vector3.ZERO
		return
	var goal := _route[_ri]
	var to := goal - global_position
	to.y = 0.0
	if to.length() < 0.4:
		_ri = (_ri + 1) % _route.size()
	velocity = to.normalized() * 2.2
	velocity.y = 0.0
	move_and_slide()
	# look around slowly (camera yaw) so on-screen culling paths are exercised
	rotation.y = sin(_t * 0.4) * 1.2
