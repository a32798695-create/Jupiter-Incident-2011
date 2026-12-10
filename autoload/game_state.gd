extends Node
## ============================================================================
##  GameState — global run state & service locator (autoload "GameState").
##  OWNER: Subagent_Gameplay_Systems (implements). The Phase enum and the
##  public members below are a CONTRACT used by every domain.
## ============================================================================

enum Phase {
	NONE = 0,
	MENU = 1,
	CUTSCENE_LAUNCH = 2,    ## cutscene 1: launch from Earth
	CRUISE = 3,             ## in-ship, autopilot to Jupiter, missions 1-4
	CUTSCENE_ARRIVAL = 4,   ## cutscene 2: arrival / orbit insertion at Jupiter
	ORBIT = 5,              ## in-ship, orbiting Jupiter, calm before the incident
	BLACKOUT = 6,           ## lights out, siren, O2/energy draining, mission 5a
	INVASION = 7,           ## keys attack, weapon pickup, waves, missions 5b-6
	CUTSCENE_FINALE = 8,    ## cutscene 3: ship turns from Jupiter, flies to Earth
	VICTORY = 9,            ## "ИГРА ПРОЙДЕНА"
	GAME_OVER = 10,
}

var phase: int = Phase.NONE

## Set by the Player on _ready (also in group "player").
var player: Node3D = null
## Set by ShipInterior on _ready (also in group "ship_interior").
var ship: Node3D = null

## When >= 0 the game scene starts directly at this phase (CRUISE, ORBIT,
## BLACKOUT or INVASION) with earlier missions auto-completed. -1 = normal start.
## Used by "retry from checkpoint" and by tests. Also settable from the command
## line: godot ... -- --start-phase=blackout   (cruise|orbit|blackout|invasion)
var start_phase_override: int = -1

## Last reached checkpoint phase (CRUISE or BLACKOUT). The game-over "Повторить"
## button does: GameState.start_phase_override = GameState.checkpoint_phase;
## SceneLoader.change_scene(SceneLoader.GAME)
var checkpoint_phase: int = Phase.CRUISE

## Run statistics shown on the victory / game-over screens.
## keys: "time_sec", "keys_killed", "food_eaten", "shots_fired", "shots_hit", "deaths"
var run_stats: Dictionary = {}


func set_phase(p: int) -> void:
	if p == phase:
		return
	phase = p
	Events.game_phase_changed.emit(p)


## Fresh run from the main menu (clears checkpoint & overrides).
func reset_run() -> void:
	start_phase_override = -1
	checkpoint_phase = Phase.CRUISE
	run_stats = {"time_sec": 0.0, "keys_killed": 0, "food_eaten": 0, "shots_fired": 0, "shots_hit": 0, "deaths": 0}
	player = null
	ship = null


func _ready() -> void:
	reset_run()
