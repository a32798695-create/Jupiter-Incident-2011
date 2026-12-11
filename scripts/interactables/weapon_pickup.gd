class_name GPWeaponPickup
extends GPInteractable
## The blaster resting in the armory at Anchor_WeaponPickup (marker = blaster
## centre). Visible all game long, interactable once enabled by the game flow
## (invasion). Interact -> player.pickup_blaster(self) plays the equip animation.

const BLASTER_SCENE := "res://scenes/props/weapons/blaster.tscn"

signal picked_up()

@export var weapon_id: StringName = &"blaster"

var visual: Node3D
var taken: bool = false
var _highlight: GPHighlight
var _beacon: OmniLight3D
var _time := 0.0


func _init() -> void:
	super._init()
	prompt = "Взять бластер"
	icon = &"pickup"
	hold_duration = 0.0
	max_distance = 2.2
	enabled = false


func _ready() -> void:
	super._ready()
	visual = instantiate_blaster()
	visual.name = "Visual"
	add_child(visual)
	var aabb := ModelUtil.get_merged_aabb(visual)
	var size := aabb.size if aabb.size != Vector3.ZERO else Vector3(0.1, 0.15, 0.5)
	set_shape(size + Vector3(0.3, 0.3, 0.3), aabb.get_center())
	_highlight = GPHighlight.new(visual, Color(0.4, 0.9, 1.0))
	_beacon = OmniLight3D.new()
	_beacon.light_color = Color(0.35, 0.85, 1.0)
	_beacon.omni_range = 1.6
	_beacon.light_energy = 0.0
	_beacon.shadow_enabled = false
	_beacon.position = Vector3(0.0, 0.25, 0.15)
	add_child(_beacon)
	_set_visual_glow(0.15)
	presentation_changed.connect(_on_presentation_changed)


## Instantiates the Interior blaster prop or the procedural fallback.
static func instantiate_blaster() -> Node3D:
	if ResourceLoader.exists(BLASTER_SCENE):
		var packed := load(BLASTER_SCENE) as PackedScene
		if packed:
			var inst := packed.instantiate() as Node3D
			if inst:
				return inst
	return GPFallbackBlaster.new()


func can_interact(player: Node) -> bool:
	if taken or not super.can_interact(player):
		return false
	if player and player.has_method(&"can_pickup_weapon"):
		return bool(player.call(&"can_pickup_weapon"))
	return true


## Removes the weapon from the rack (picked up or start-at-INVASION).
func take() -> void:
	if taken:
		return
	taken = true
	enabled = false
	set_focused(false)
	visual.visible = false
	_beacon.visible = false
	set_process(false)
	picked_up.emit()


func _process(delta: float) -> void:
	if taken:
		return
	_time += delta
	if enabled:
		var p := 0.5 + 0.5 * sin(_time * 3.2)
		_set_visual_glow(0.45 + 0.55 * p)
		_beacon.light_energy = 0.35 + 0.5 * p


func _on_presentation_changed() -> void:
	if not enabled and not taken:
		_set_visual_glow(0.15)
		_beacon.light_energy = 0.0


func _set_visual_glow(v: float) -> void:
	if visual and visual.has_method(&"set_glow"):
		visual.call(&"set_glow", v)


func _on_focus_changed(on: bool) -> void:
	if _highlight:
		_highlight.set_active(on)


func _on_interacted(by: Node) -> void:
	if by and by.has_method(&"pickup_blaster"):
		by.call(&"pickup_blaster", self)
