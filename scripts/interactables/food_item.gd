class_name GPFoodItem
extends GPInteractable
## A piece of space food lying on a surface. Interact -> the player eats it
## (GPEatController plays the animation). Spawned by GPFoodManager at
## "food_spawn" anchors; the anchor marks the resting point on the surface.

signal consumed(item: GPFoodItem)

@export var food_id: StringName = &"food_tube"

var spot_index: int = -1
var visual: Node3D
var _highlight: GPHighlight
var _idle_time := 0.0


func _init() -> void:
	super._init()
	icon = &"eat"
	hold_duration = 0.0
	max_distance = 1.9


func _ready() -> void:
	super._ready()
	prompt = GPFoodCatalog.get_prompt(food_id)
	visual = GPFoodCatalog.instantiate_visual(food_id)
	visual.name = "Visual"
	add_child(visual)
	_rest_on_surface()
	_highlight = GPHighlight.new(visual)


## Places the prop so that its AABB bottom touches this node's origin.
func _rest_on_surface() -> void:
	var aabb := ModelUtil.get_merged_aabb(visual)
	visual.position = Vector3(0.0, -aabb.position.y, 0.0) if aabb.size != Vector3.ZERO else Vector3(0.0, 0.03, 0.0)
	var h := maxf(aabb.size.y, 0.05)
	set_shape(Vector3(maxf(aabb.size.x, 0.18) + 0.14, h + 0.16, maxf(aabb.size.z, 0.18) + 0.14), Vector3(0.0, h * 0.5, 0.0))


func get_hunger_restore() -> float:
	return GPFoodCatalog.get_hunger(food_id)


func get_energy_restore() -> float:
	return GPFoodCatalog.get_energy(food_id)


func can_interact(player: Node) -> bool:
	if not super.can_interact(player):
		return false
	if player and player.has_method(&"can_eat"):
		return bool(player.call(&"can_eat"))
	return true


## Hides the item and disables it (the eat animation uses its own copy).
func consume() -> void:
	enabled = false
	visible = false
	set_focused(false)
	consumed.emit(self)


## Scale-in animation for respawned items.
func play_spawn_in() -> void:
	if visual == null:
		return
	visual.scale = Vector3.ONE * 0.01
	var tw := create_tween()
	tw.tween_property(visual, ^"scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_focus_changed(on: bool) -> void:
	if _highlight:
		_highlight.set_active(on)


func _on_interacted(by: Node) -> void:
	if by and by.has_method(&"start_eating"):
		by.call(&"start_eating", self)
