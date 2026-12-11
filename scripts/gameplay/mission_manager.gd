class_name GPMissionManager
extends Node
## The six strictly sequential missions (docs §1.2) and their Events:
## missions_initialized, mission_activated, mission_completed,
## mission_state_changed, mission_text_changed, all_missions_completed.

const LOCKED: int = 0
const ACTIVE: int = 1
const COMPLETED: int = 2

const NAV_CHECK := &"nav_check"
const EAT := &"eat"
const AIRLOCK := &"airlock"
const SCANNERS := &"scanners"
const POWER_WEAPON := &"power_weapon"
const DESTROY_KEYS := &"destroy_keys"

const ORDER: Array[StringName] = [&"nav_check", &"eat", &"airlock", &"scanners", &"power_weapon", &"destroy_keys"]

const DEFS: Dictionary = {
	&"nav_check": ["Проверить навигацию на мостике", "Подойдите к навигационному пульту и удерживайте «Использовать»."],
	&"eat": ["Подкрепиться в жилом отсеке", "Найдите космическую еду и съешьте её."],
	&"airlock": ["Проверить давление шлюза", "Проверьте показания на панели шлюза."],
	&"scanners": ["Откалибровать сканеры перед Юпитером", "Удерживайте «Использовать» у пульта сканеров."],
	&"power_weapon": ["Включить аварийный свет и забрать оружие", "Доберитесь до электрощитовой"],
	&"destroy_keys": ["Уничтожить все аномальные ключи", "Осталось: 70"],
}

var _missions: Array[Dictionary] = []


func _init() -> void:
	reset()


## Recreates all missions as LOCKED (no signals).
func reset() -> void:
	_missions.clear()
	for id in ORDER:
		var d: Array = DEFS[id]
		_missions.append({"id": id, "title": String(d[0]), "description": String(d[1]), "state": LOCKED})


## Marks every mission before `id` as completed silently (start-at-phase).
func preset_completed_before(id: StringName) -> void:
	for m in _missions:
		if m["id"] == id:
			return
		m["state"] = COMPLETED


## Marks `id` ACTIVE without signals (so missions_initialized already shows it).
func preset_active(id: StringName) -> void:
	var m := _find(id)
	if not m.is_empty():
		m["state"] = ACTIVE


## Emits the activation signals for an already ACTIVE mission (HUD banner).
func announce(id: StringName) -> void:
	var m := _find(id)
	if m.is_empty() or int(m["state"]) != ACTIVE:
		return
	Events.mission_state_changed.emit(id, ACTIVE)
	Events.mission_activated.emit(id, String(m["title"]))


## Emits Events.missions_initialized with a copy of the list.
func publish() -> void:
	Events.missions_initialized.emit(get_missions())


func get_missions() -> Array:
	var out: Array = []
	for m in _missions:
		out.append(m.duplicate())
	return out


func _find(id: StringName) -> Dictionary:
	for m in _missions:
		if m["id"] == id:
			return m
	return {}


func get_state(id: StringName) -> int:
	var m := _find(id)
	return int(m.get("state", LOCKED))


func get_title(id: StringName) -> String:
	return String(_find(id).get("title", ""))


func get_description(id: StringName) -> String:
	return String(_find(id).get("description", ""))


func is_active(id: StringName) -> bool:
	return get_state(id) == ACTIVE


func is_completed(id: StringName) -> bool:
	return get_state(id) == COMPLETED


## First ACTIVE mission id (or &"").
func get_active_id() -> StringName:
	for m in _missions:
		if int(m["state"]) == ACTIVE:
			return m["id"]
	return &""


func activate(id: StringName) -> void:
	var m := _find(id)
	if m.is_empty() or int(m["state"]) == ACTIVE:
		return
	m["state"] = ACTIVE
	Events.mission_state_changed.emit(id, ACTIVE)
	Events.mission_activated.emit(id, String(m["title"]))


func complete(id: StringName) -> void:
	var m := _find(id)
	if m.is_empty() or int(m["state"]) == COMPLETED:
		return
	m["state"] = COMPLETED
	Events.mission_state_changed.emit(id, COMPLETED)
	Events.mission_completed.emit(id, String(m["title"]))
	var all_done := true
	for x in _missions:
		if int(x["state"]) != COMPLETED:
			all_done = false
			break
	if all_done:
		Events.all_missions_completed.emit()


func set_description(id: StringName, description: String) -> void:
	var m := _find(id)
	if m.is_empty() or String(m["description"]) == description:
		return
	m["description"] = description
	Events.mission_text_changed.emit(id, String(m["title"]), description)
