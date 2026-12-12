extends Node
## ============================================================================
##  Events — global event bus (autoload "Events").
##  OWNER: Lead Architect. FROZEN CONTRACT: only signals, no state, no logic.
##  Subagents must NOT edit this file. If you need an extra signal, declare it
##  locally in your own script, or report it to the lead in your final summary.
##
##  Emit:    Events.stat_changed.emit(&"health", 75.0, 100.0)
##  Listen:  Events.stat_changed.connect(_on_stat_changed)
##
##  StringName ids used in signals are listed in docs/ARCHITECTURE.md.
## ============================================================================

# warning-ignore-all:unused_signal

# --- Game flow -----------------------------------------------------------------
## GameState.Phase value. Emitted by GameState.set_phase().
signal game_phase_changed(phase: int)
## Cutscene ids: &"launch", &"jupiter_arrival", &"finale".
signal cutscene_started(cutscene_id: StringName)
signal cutscene_finished(cutscene_id: StringName)
signal game_paused(paused: bool)
## Death reasons: &"suffocation", &"keys", &"starvation", &"generic".
signal game_over(reason: StringName)
signal game_won()

# --- Player & survival stats ---------------------------------------------------
## stat ids: &"health", &"hunger", &"oxygen", &"energy". Emitted on every change.
signal stat_changed(stat: StringName, value: float, max_value: float)
## Emitted when a stat crosses its critical threshold (e.g. < 25%) in either direction.
signal stat_critical(stat: StringName, is_critical: bool)
## kind: &"key", &"suffocation", &"starvation", &"fall", &"generic".
signal player_damaged(amount: float, source_position: Vector3, kind: StringName)
signal player_healed(amount: float)
signal player_died(reason: StringName)
signal player_spawned(player: Node3D)
## room_id e.g. &"bridge"; room_name is the localized display name ("Мостик").
signal player_room_changed(room_id: StringName, room_name: String)

# --- Interaction & food -------------------------------------------------------
## Show the context "USE" button / prompt. icon ids: &"use", &"eat", &"pickup", &"switch", &"console".
signal interaction_available(prompt: String, icon: StringName)
signal interaction_unavailable()
## Hold-to-interact progress 0..1. Negative value hides the progress ring.
signal interaction_progress(progress: float)
signal eating_started(food_id: StringName)
signal eating_finished(food_id: StringName)
signal food_eaten(food_id: StringName, hunger_restored: float)

# --- Missions -----------------------------------------------------------------
## missions: Array of Dictionary {id: StringName, title: String, description: String, state: int}
## state: 0 = locked, 1 = active, 2 = completed.
signal missions_initialized(missions: Array)
signal mission_state_changed(mission_id: StringName, state: int)
signal mission_activated(mission_id: StringName, title: String)
signal mission_completed(mission_id: StringName, title: String)
## Live text update of a mission (e.g. "Уничтожить все аномальные ключи" / "Осталось: 23").
signal mission_text_changed(mission_id: StringName, title: String, description: String)
signal all_missions_completed()
## The next mission (still locked) appears in `seconds`: missions follow each
## other with a pause and the HUD counts it down on the mission's row.
signal mission_pending(mission_id: StringName, seconds: float)

# --- Navigation guide ---------------------------------------------------------
## target == null hides the guide (HUD arrow + glowing floor path).
signal nav_target_changed(target: Node3D, label: String)

# --- Ship systems / blackout --------------------------------------------------
## Lighting modes: &"normal", &"alarm", &"blackout", &"restored".
signal lighting_mode_changed(mode: StringName)
## Space view modes (what is visible through windows): &"cruise", &"orbit", &"departure".
signal space_view_mode_changed(mode: StringName)
signal blackout_started()
signal power_restored()
signal alarm_changed(active: bool)
signal breaker_minigame_opened()
signal breaker_minigame_closed(success: bool)

# --- Weapon -------------------------------------------------------------------
signal weapon_equipped(weapon_id: StringName)
signal weapon_fired(weapon_id: StringName)
## reserve == -1 means infinite reserve.
signal weapon_ammo_changed(in_mag: int, mag_size: int, reserve: int)
signal weapon_reload_started(duration: float)
signal weapon_reload_finished()
## For hit markers. target may be null for world hits (then not emitted).
signal weapon_hit(target: Node, killed: bool)

# --- Enemies & waves ----------------------------------------------------------
## Gameplay -> WaveSpawner: start the wave timeline NOW (t = 0 s).
signal enemy_attack_started()
## wave_index is 1-based.
signal wave_started(wave_index: int, wave_total: int, spawn_count: int)
signal enemy_spawned(enemy: Node3D)
signal enemy_killed(enemy: Node3D, position: Vector3)
signal enemy_count_changed(alive: int, killed: int, total: int)
signal all_waves_spawned()
## Emitted once: every wave spawned AND no enemy alive. Triggers the finale.
signal all_enemies_defeated()

# --- Feedback / UI ------------------------------------------------------------
## kind: &"info", &"success", &"warning", &"danger".
signal notify(text: String, kind: StringName)
## Ship computer announcement: subtitle text + optional voice sound id (may be &"").
signal ship_announcement(text: String, voice_id: StringName)
signal camera_shake_requested(strength: float, duration: float)
signal haptic_requested(duration_ms: int, amplitude: float)
signal hud_visibility_requested(visible: bool)
signal touch_controls_visibility_requested(visible: bool)

# --- Settings -----------------------------------------------------------------
signal settings_changed()
## Settings.Quality value (0 LOW, 1 MEDIUM, 2 ULTRA).
signal quality_changed(level: int)

# --- Debug --------------------------------------------------------------------
signal debug_kill_all_enemies()
