extends Node
## ============================================================================
##  GameState — global run state & service locator (autoload "GameState").
##  OWNER: Subagent_Gameplay_Systems (implements). The Phase enum and the
##  public members below are a CONTRACT used by every domain.
##
##  * set_phase() emits Events.game_phase_changed.
##  * run_stats["time_sec"] accumulates automatically during the in-ship
##    gameplay phases (CRUISE, ORBIT, BLACKOUT, INVASION) while the tree is
##    not paused. Other counters are incremented by their owners:
##    shots_fired / shots_hit / food_eaten / deaths (Gameplay), keys_killed (AI).
##  * Command line (after "--"):
##      --start-phase=cruise|orbit|blackout|invasion   -> start_phase_override
##      --skip-cutscenes                               -> skip_cutscenes = true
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

## Command-line names accepted by --start-phase=.
const START_PHASE_NAMES: Dictionary = {
	"cruise": Phase.CRUISE,
	"orbit": Phase.ORBIT,
	"blackout": Phase.BLACKOUT,
	"invasion": Phase.INVASION,
}

## Emitted when a run_stats counter changes through add_stat().
signal run_stat_changed(key: String, value: Variant)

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

## True when "--skip-cutscenes" was passed: the in-game arrival overlay is skipped.
var skip_cutscenes: bool = false

## Phase that was active before the last set_phase() call.
var previous_phase: int = Phase.NONE


func set_phase(p: int) -> void:
	if p == phase:
		return
	previous_phase = phase
	phase = p
	Events.game_phase_changed.emit(p)


## Fresh run from the main menu (clears checkpoint & overrides).
func reset_run() -> void:
	start_phase_override = -1
	checkpoint_phase = Phase.CRUISE
	run_stats = {"time_sec": 0.0, "keys_killed": 0, "food_eaten": 0, "shots_fired": 0, "shots_hit": 0, "deaths": 0}
	player = null
	ship = null


## True for the in-ship phases where the player is in control (CRUISE, ORBIT,
## BLACKOUT, INVASION). Pass a phase or omit it to test the current one.
func is_gameplay_phase(p: int = -1) -> bool:
	var q := phase if p < 0 else p
	return q == Phase.CRUISE or q == Phase.ORBIT or q == Phase.BLACKOUT or q == Phase.INVASION


## Adds `amount` to a numeric run_stats counter (creates it when missing).
func add_stat(key: String, amount: float = 1.0) -> void:
	var cur: Variant = run_stats.get(key, 0)
	if cur is int and is_equal_approx(amount, roundf(amount)):
		run_stats[key] = int(cur) + int(amount)
	else:
		run_stats[key] = float(cur) + amount
	run_stat_changed.emit(key, run_stats[key])


## Records the checkpoint phase (only CRUISE or BLACKOUT are meaningful).
func set_checkpoint(p: int) -> void:
	checkpoint_phase = p


## Returns start_phase_override and clears it (the game scene calls this once).
## Returns -1 for a normal start.
func consume_start_phase() -> int:
	var p := start_phase_override
	start_phase_override = -1
	return p


## Human readable (debug) name of a phase.
func get_phase_name(p: int = -1) -> String:
	var q := phase if p < 0 else p
	for k: String in Phase.keys():
		if int(Phase[k]) == q:
			return k
	return "UNKNOWN"


## Parses "cruise" / "orbit" / "blackout" / "invasion" (case-insensitive) or a
## numeric phase. Returns -1 when unknown.
static func phase_from_name(phase_name: String) -> int:
	var s := phase_name.strip_edges().to_lower()
	if START_PHASE_NAMES.has(s):
		return int(START_PHASE_NAMES[s])
	if s.is_valid_int():
		var v := s.to_int()
		if v == Phase.CRUISE or v == Phase.ORBIT or v == Phase.BLACKOUT or v == Phase.INVASION:
			return v
	return -1


func _ready() -> void:
	reset_run()
	_parse_command_line(OS.get_cmdline_user_args())


func _process(delta: float) -> void:
	# Autoload with PROCESS_MODE_INHERIT -> does not run while the tree is paused.
	if is_gameplay_phase():
		run_stats["time_sec"] = float(run_stats.get("time_sec", 0.0)) + delta


func _parse_command_line(args: PackedStringArray) -> void:
	for raw in args:
		var a := raw.strip_edges()
		if a.begins_with("--start-phase="):
			var p := phase_from_name(a.get_slice("=", 1))
			if p >= 0:
				start_phase_override = p
			else:
				push_warning("GameState: unknown --start-phase value '%s' (use cruise|orbit|blackout|invasion)" % a)
		elif a == "--skip-cutscenes":
			skip_cutscenes = true
