class_name GPGame
extends Node3D
## Root of res://scenes/game/game.tscn (docs §4.2). Instantiates at runtime,
## each guarded by ResourceLoader.exists() with a working fallback:
##   ship interior (fallback: GPFallbackShip test level + environment),
##   player at Anchor_PlayerSpawn, device interactables at their anchors,
##   weapon pickup, food, AI wave spawner, UI (HUD / touch / pause / game over /
##   nav guide; fallback: GPFallbackHud), then starts GPGameFlow at
##   GameState.start_phase_override (CRUISE by default).

const SHIP_SCENE := "res://scenes/ship/ship_interior.tscn"
const PLAYER_SCENE := "res://scenes/player/player.tscn"
const WAVE_SPAWNER_SCENE := "res://scenes/enemies/wave_spawner.tscn"
const HUD_SCENE := "res://scenes/ui/hud.tscn"
const TOUCH_SCENE := "res://scenes/ui/touch_controls.tscn"
const PAUSE_SCENE := "res://scenes/ui/pause_menu.tscn"
const GAME_OVER_SCENE := "res://scenes/ui/game_over.tscn"
const NAV_GUIDE_SCENE := "res://scenes/ui/nav_guide.tscn"
const MINIGAME_SCENE := "res://scenes/minigames/breaker_minigame.tscn"

## Device interactables: id -> [anchor, device group, prompt, icon, hold, loop sfx, extra sfx]
const DEVICE_DEFS: Dictionary = {
	&"nav": [&"Anchor_NavConsole", &"console_nav", "Проверить навигацию", &"console", 2.0, &"console_progress", &""],
	&"airlock": [&"Anchor_AirlockPanel", &"panel_airlock", "Проверить давление шлюза", &"console", 2.0, &"console_progress", &"airlock_hiss"],
	&"scanner": [&"Anchor_ScannerConsole", &"console_scanner", "Откалибровать сканеры", &"console", 3.0, &"scanner_calibrate", &""],
	&"breaker": [&"Anchor_Breaker", &"breaker_panel", "Открыть электрощит", &"switch", 0.0, &"", &""],
}

## Spawn the fallback HUD when res://scenes/ui/hud.tscn is missing.
@export var use_fallback_hud: bool = true
## Fixed food RNG seed for tests (-1 = random).
@export var food_seed: int = -1
## Overrides the start phase (tests); -1 = GameState.start_phase_override / CRUISE.
@export var forced_start_phase: int = -1

var ship: Node3D
var player: GPPlayer
var food: GPFoodManager
var flow: GPGameFlow
var wave_spawner: Node
var weapon_pickup: GPWeaponPickup
var devices: Dictionary = {}
var ui_nodes: Dictionary = {}
var start_phase: int = GameState.Phase.CRUISE
var using_fallback_ship := false


func _ready() -> void:
	var p := forced_start_phase if forced_start_phase >= 0 else GameState.consume_start_phase()
	start_phase = p if GameState.is_gameplay_phase(p) else GameState.Phase.CRUISE
	_spawn_ship()
	_spawn_player()
	_spawn_devices()
	_spawn_weapon_pickup()
	_spawn_food()
	_spawn_wave_spawner()
	_spawn_ui()
	flow = GPGameFlow.new()
	flow.name = "GameFlow"
	add_child(flow)
	flow.setup(self)
	# Start one frame later so every UI node is connected to Events first, and
	# never under the loading screen (missions, announcements, music, hunger).
	SceneLoader.when_transition_finished(flow.start.bind(start_phase))


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _spawn_ship() -> void:
	if ResourceLoader.exists(SHIP_SCENE):
		var packed := load(SHIP_SCENE) as PackedScene
		if packed:
			ship = packed.instantiate() as Node3D
	if ship == null:
		using_fallback_ship = true
		ship = GPFallbackShip.new()
	add_child(ship)


func _spawn_player() -> void:
	var packed := load(PLAYER_SCENE) as PackedScene
	player = packed.instantiate() as GPPlayer
	add_child(player)
	var spawn := GPShipQuery.get_anchor(ship, &"Anchor_PlayerSpawn")
	if spawn:
		var f := GPShipQuery.flat_forward(spawn)
		player.teleport_to(spawn.global_position + Vector3.UP * 0.05, atan2(-f.x, -f.z))
	else:
		push_warning("GPGame: Anchor_PlayerSpawn missing, spawning at the origin")
		player.teleport_to(Vector3(0.0, 0.1, 0.0), 0.0)


## Anchor or a placeholder near the spawn (so a missing marker never soft-locks).
func get_anchor_or_placeholder(id: StringName, fallback_offset: Vector3) -> Node3D:
	var a := GPShipQuery.get_anchor(ship, id)
	if a:
		return a
	push_warning("GPGame: anchor %s missing, using a placeholder" % id)
	var m := Marker3D.new()
	m.name = String(id)
	add_child(m)
	var base := player.global_position if player else Vector3.ZERO
	m.global_position = base + fallback_offset
	return m


func _spawn_devices() -> void:
	var offsets: Array[Vector3] = [Vector3(-2, 0, -2), Vector3(2, 0, -2), Vector3(-2, 0, 2), Vector3(2, 0, 2)]
	var i := 0
	for id: StringName in DEVICE_DEFS:
		var d: Array = DEVICE_DEFS[id]
		var anchor := get_anchor_or_placeholder(d[0], offsets[i % offsets.size()])
		i += 1
		var it := GPDeviceInteractable.new()
		it.name = "Device_" + String(id)
		it.device_id = id
		it.device_group = d[1]
		it.prompt = d[2]
		it.icon = d[3]
		it.hold_duration = float(d[4])
		it.progress_loop_sfx = d[5]
		it.extra_complete_sfx = d[6]
		if id == &"breaker":
			it.start_sfx = &""
			it.complete_sfx = &"breaker_click"
			it.cancel_sfx = &""
		it.enabled = false
		add_child(it)
		it.global_transform = _flat_xf(anchor)
		# Tall box in front of the standing spot: hit by the camera ray whether
		# the marker sits on the floor or at screen height.
		it.set_shape(Vector3(1.0, 2.2, 0.9), Vector3(0.0, 0.9, -0.45))
		devices[id] = it


func _spawn_weapon_pickup() -> void:
	var anchor := get_anchor_or_placeholder(&"Anchor_WeaponPickup", Vector3(0, 1.0, 3))
	weapon_pickup = GPWeaponPickup.new()
	weapon_pickup.name = "WeaponPickup"
	add_child(weapon_pickup)
	# Lay the blaster sideways on the rack (barrel across the player's view).
	weapon_pickup.global_transform = _flat_xf(anchor).rotated_local(Vector3.UP, PI * 0.5)


func _spawn_food() -> void:
	food = GPFoodManager.new()
	food.name = "Food"
	add_child(food)
	food.setup(ship, food_seed)


func _spawn_wave_spawner() -> void:
	if ResourceLoader.exists(WAVE_SPAWNER_SCENE):
		var packed := load(WAVE_SPAWNER_SCENE) as PackedScene
		if packed:
			wave_spawner = packed.instantiate()
			add_child(wave_spawner)


func _spawn_ui() -> void:
	var hud_present := _add_ui(&"hud", HUD_SCENE)
	_add_ui(&"nav_guide", NAV_GUIDE_SCENE)
	_add_ui(&"touch_controls", TOUCH_SCENE)
	_add_ui(&"pause_menu", PAUSE_SCENE)
	var game_over_present := _add_ui(&"game_over", GAME_OVER_SCENE)
	if use_fallback_hud and (not hud_present or not game_over_present):
		var hud := GPFallbackHud.new()
		hud.name = "FallbackHud"
		hud.show_stats_and_missions = not hud_present
		hud.show_game_over = not game_over_present
		add_child(hud)
		ui_nodes[&"fallback_hud"] = hud


func _add_ui(key: StringName, path: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var n := packed.instantiate()
	add_child(n)
	ui_nodes[key] = n
	return true


## Marker transform without pitch/roll (yaw only).
static func _flat_xf(n: Node3D) -> Transform3D:
	var f := GPShipQuery.flat_forward(n)
	return Transform3D(Basis(Vector3.UP, atan2(-f.x, -f.z)), n.global_position)
