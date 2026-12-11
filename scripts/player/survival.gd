class_name GPSurvival
extends Node
## Survival stats (docs §1.3): health, hunger, oxygen, energy (0..100).
##  * Hunger starts at 100 and drops by exactly 1 every 3 s in gameplay phases.
##    At 0 health drains slowly (death reason &"starvation").
##  * Oxygen & energy drain only during BLACKOUT (~75 s to suffocation),
##    regenerate otherwise. Oxygen 0 -> fast health drain (&"suffocation").
##  * Events.stat_changed: immediate for discrete changes, throttled to ~10 Hz
##    for continuous drains. Events.stat_critical when crossing 25 %.

## Health reached 0 through a drain or damage. reason: &"keys", &"suffocation", &"starvation", &"generic".
signal depleted(reason: StringName)
## Accumulated drain damage reported about once per second (for feedback).
signal drain_damage_tick(amount: float, kind: StringName)
## Local mirror of Events.stat_changed (every change, unthrottled).
signal value_changed(stat: StringName, value: float, max_value: float)

const HEALTH := &"health"
const HUNGER := &"hunger"
const OXYGEN := &"oxygen"
const ENERGY := &"energy"
const STATS: Array[StringName] = [&"health", &"hunger", &"oxygen", &"energy"]

@export var max_value: float = 100.0
## Hunger -1 every `hunger_step_interval` seconds.
@export var hunger_step_interval: float = 3.0
@export var critical_ratio: float = 0.25
@export var starvation_damage_per_sec: float = 0.8
## Seconds for oxygen to go 100 -> 0 during the blackout (+ ~4 s of suffocation).
@export var oxygen_blackout_duration: float = 70.0
@export var suffocation_damage_per_sec: float = 25.0
@export var energy_blackout_drain_per_sec: float = 1.1
@export var oxygen_regen_per_sec: float = 9.0
@export var energy_regen_per_sec: float = 6.0
## Continuous changes are pushed to Events.stat_changed at most this often.
@export var emit_interval: float = 0.1

## When false nothing drains (dead, cutscene, tests).
var simulate: bool = true

var _values: Dictionary = {}
var _critical: Dictionary = {}
var _dirty: Dictionary = {}
var _emit_timer := 0.0
var _hunger_timer := 0.0
var _drain_acc: Dictionary = {&"suffocation": 0.0, &"starvation": 0.0}
var _drain_tick_timer := 0.0
var _depleted := false
var _last_damage_kind: StringName = &"generic"
var _life_support_down := false


func _ready() -> void:
	for s in STATS:
		_values[s] = max_value
		_critical[s] = false
		_dirty[s] = false
	Events.blackout_started.connect(_on_blackout_started)
	Events.power_restored.connect(_on_power_restored)


func _on_blackout_started() -> void:
	_life_support_down = true


func _on_power_restored() -> void:
	_life_support_down = false


func is_life_support_down() -> bool:
	return _life_support_down


## Emits stat_changed for all four stats (called once at start by the game).
func emit_all() -> void:
	for s in STATS:
		_emit(s)


func get_value(stat: StringName) -> float:
	return float(_values.get(stat, 0.0))


func get_ratio(stat: StringName) -> float:
	return get_value(stat) / max_value


func is_critical(stat: StringName) -> bool:
	return bool(_critical.get(stat, false))


func is_depleted() -> bool:
	return _depleted


## Sets a stat. discrete = true emits Events.stat_changed immediately.
func set_value(stat: StringName, v: float, discrete: bool = true) -> void:
	if not _values.has(stat):
		return
	var nv := clampf(v, 0.0, max_value)
	if nv == float(_values[stat]): # exact: approx-compare could leave O2 stuck a hair above 0
		return
	_values[stat] = nv
	value_changed.emit(stat, nv, max_value)
	_update_critical(stat)
	if discrete:
		_emit(stat)
	else:
		_dirty[stat] = true


## Adds `amount` (may be negative) to a stat as a discrete change.
func add(stat: StringName, amount: float) -> void:
	set_value(stat, get_value(stat) + amount, true)


## Applies direct damage (keys etc.). Returns true when health reached 0.
func apply_damage(amount: float, kind: StringName = &"generic") -> bool:
	if _depleted:
		return true
	_last_damage_kind = kind
	add(HEALTH, -absf(amount))
	return _check_depleted()


func heal(amount: float) -> void:
	if _depleted:
		return
	add(HEALTH, absf(amount))


## Restores everything (used by start-at-phase setups and tests).
func reset_all() -> void:
	_depleted = false
	_hunger_timer = 0.0
	for s in STATS:
		set_value(s, max_value, true)


func _process(delta: float) -> void:
	if not simulate or _depleted:
		return
	if GameState.is_gameplay_phase():
		_simulate(delta)
	_emit_timer -= delta
	if _emit_timer <= 0.0:
		_emit_timer = emit_interval
		for s in STATS:
			if _dirty[s]:
				_emit(s)


func _simulate(delta: float) -> void:
	# Hunger: exact -1 steps every hunger_step_interval seconds.
	_hunger_timer += delta
	while _hunger_timer >= hunger_step_interval:
		_hunger_timer -= hunger_step_interval
		if get_value(HUNGER) > 0.0:
			add(HUNGER, -1.0)

	# Life support is down from Events.blackout_started until Events.power_restored.
	var blackout := _life_support_down and GameState.phase == GameState.Phase.BLACKOUT
	if blackout:
		set_value(OXYGEN, get_value(OXYGEN) - max_value / maxf(oxygen_blackout_duration, 1.0) * delta, false)
		set_value(ENERGY, get_value(ENERGY) - energy_blackout_drain_per_sec * delta, false)
	else:
		if get_value(OXYGEN) < max_value:
			set_value(OXYGEN, get_value(OXYGEN) + oxygen_regen_per_sec * delta, false)
		if get_value(ENERGY) < max_value:
			set_value(ENERGY, get_value(ENERGY) + energy_regen_per_sec * delta, false)

	# Drain damage.
	var dmg_suff := 0.0
	var dmg_starve := 0.0
	if get_value(OXYGEN) <= 0.0:
		dmg_suff = suffocation_damage_per_sec * delta
	if get_value(HUNGER) <= 0.0:
		dmg_starve = starvation_damage_per_sec * delta
	if dmg_suff > 0.0 or dmg_starve > 0.0:
		_last_damage_kind = &"suffocation" if dmg_suff >= dmg_starve else &"starvation"
		_drain_acc[&"suffocation"] = float(_drain_acc[&"suffocation"]) + dmg_suff
		_drain_acc[&"starvation"] = float(_drain_acc[&"starvation"]) + dmg_starve
		set_value(HEALTH, get_value(HEALTH) - dmg_suff - dmg_starve, false)
		_drain_tick_timer -= delta
		if _drain_tick_timer <= 0.0:
			_drain_tick_timer = 1.0
			for k: StringName in _drain_acc.keys():
				var a := float(_drain_acc[k])
				if a > 0.0:
					drain_damage_tick.emit(a, k)
					_drain_acc[k] = 0.0
		if _check_depleted():
			_emit(HEALTH)
	else:
		_drain_tick_timer = 0.0


func _check_depleted() -> bool:
	if _depleted:
		return true
	if get_value(HEALTH) > 0.0:
		return false
	_depleted = true
	var reason: StringName = &"generic"
	match _last_damage_kind:
		&"key", &"keys":
			reason = &"keys"
		&"suffocation":
			reason = &"suffocation"
		&"starvation":
			reason = &"starvation"
	depleted.emit(reason)
	return true


func _update_critical(stat: StringName) -> void:
	var r := get_ratio(stat)
	var was := bool(_critical[stat])
	# Small hysteresis so a value hovering around the threshold does not spam.
	if not was and r < critical_ratio:
		_critical[stat] = true
		Events.stat_critical.emit(stat, true)
	elif was and r >= critical_ratio + 0.02:
		_critical[stat] = false
		Events.stat_critical.emit(stat, false)


func _emit(stat: StringName) -> void:
	_dirty[stat] = false
	Events.stat_changed.emit(stat, get_value(stat), max_value)
