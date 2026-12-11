class_name GPFoodManager
extends Node3D
## Spawns space food at the ship's "food_spawn" anchors (every anchor of the
## living quarters first, then random others, >= 8 items) and slowly respawns
## eaten items at empty spots away from the player, so food never runs out.

signal item_spawned(item: GPFoodItem)
signal item_consumed(item: GPFoodItem)

@export var min_items: int = 8
@export var max_items: int = 12
@export var respawn_time: float = 90.0
@export var respawn_min_player_distance: float = 4.0
@export var quarters_room: StringName = &"quarters"

var _spots: Array[Node3D] = []
var _items: Array = []
var _pending: Array[float] = []
var _rng := RandomNumberGenerator.new()


func setup(ship: Node, rng_seed: int = -1) -> void:
	if rng_seed >= 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	_spots = GPShipQuery.get_anchors(ship, &"food_spawn")
	_spots.sort_custom(func(a: Node3D, b: Node3D) -> bool: return String(a.name) < String(b.name))
	_items.clear()
	_items.resize(_spots.size())
	if _spots.is_empty():
		push_warning("GPFoodManager: no 'food_spawn' anchors in the ship")
		return
	var target_count := clampi(_spots.size(), mini(min_items, _spots.size()), max_items)
	var order: Array[int] = []
	var others: Array[int] = []
	for i in _spots.size():
		if GPShipQuery.room_at(get_tree(), _spots[i].global_position) == quarters_room:
			order.append(i)
		else:
			others.append(i)
	# Shuffle the non-quarters spots deterministically with our RNG.
	for i in range(others.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t := others[i]
		others[i] = others[j]
		others[j] = t
	order.append_array(others)
	# Guarantee a variety of the four kinds among the first items.
	var kinds: Array[StringName] = GPFoodCatalog.IDS.duplicate()
	for n in mini(target_count, order.size()):
		var id: StringName = kinds[n % kinds.size()] if n < kinds.size() * 2 else GPFoodCatalog.random_id(_rng)
		_spawn_at(order[n], id, false)


func get_items() -> Array[GPFoodItem]:
	var out: Array[GPFoodItem] = []
	for it: Variant in _items:
		if it is GPFoodItem and is_instance_valid(it) and (it as GPFoodItem).enabled:
			out.append(it)
	return out


func count_available() -> int:
	return get_items().size()


## Nearest available food, preferring items inside `room` (room_zone id).
func get_nearest_food(from: Vector3, room: StringName = &"") -> GPFoodItem:
	var best: GPFoodItem = null
	var best_d := INF
	var best_room: GPFoodItem = null
	var best_room_d := INF
	for it in get_items():
		var d := it.global_position.distance_squared_to(from)
		if d < best_d:
			best_d = d
			best = it
		if room != &"" and d < best_room_d and GPShipQuery.room_at(get_tree(), it.global_position) == room:
			best_room_d = d
			best_room = it
	return best_room if best_room else best


func _spawn_at(index: int, id: StringName, animated: bool) -> GPFoodItem:
	var spot := _spots[index]
	var item := GPFoodItem.new()
	item.name = "Food_%02d" % index
	item.food_id = id
	item.spot_index = index
	add_child(item)
	var yaw := _rng.randf_range(-PI, PI)
	item.global_transform = Transform3D(Basis(Vector3.UP, yaw), spot.global_position)
	item.consumed.connect(_on_item_consumed)
	_items[index] = item
	if animated:
		item.play_spawn_in()
	item_spawned.emit(item)
	return item


func _on_item_consumed(item: GPFoodItem) -> void:
	if item.spot_index >= 0 and item.spot_index < _items.size() and _items[item.spot_index] == item:
		_items[item.spot_index] = null
	item_consumed.emit(item)
	get_tree().create_timer(1.0, false).timeout.connect(item.queue_free)
	_pending.append(respawn_time)


func _process(delta: float) -> void:
	if _pending.is_empty():
		return
	for i in range(_pending.size() - 1, -1, -1):
		_pending[i] -= delta
		if _pending[i] <= 0.0:
			if _try_respawn():
				_pending.remove_at(i)
			else:
				_pending[i] = 5.0


func _try_respawn() -> bool:
	var free_spots: Array[int] = []
	var player_pos := Vector3.INF
	if GameState.player and is_instance_valid(GameState.player):
		player_pos = GameState.player.global_position
	for i in _spots.size():
		if _items[i] != null:
			continue
		if player_pos.is_finite() and _spots[i].global_position.distance_to(player_pos) < respawn_min_player_distance:
			continue
		free_spots.append(i)
	if free_spots.is_empty():
		return false
	var idx := free_spots[_rng.randi_range(0, free_spots.size() - 1)]
	_spawn_at(idx, GPFoodCatalog.random_id(_rng), true)
	return true
