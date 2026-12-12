# Jupiter Incident 2011 — Architecture & Contracts

> Single source of truth for the 4 subagents and the lead architect.
> Engine: **Godot 4.7 stable**, renderer **Mobile** (Vulkan, auto-fallback to
> Compatibility), target **Android, landscape**, base viewport 1280×720,
> stretch `canvas_items` / `expand`. All player-facing text is **Russian**.

---

## 1. Game overview

First-person sci-fi survival shooter on a spaceship flying to Jupiter.
The enemies are flying cursed brass **keys with a human face** on the bow
(user model `key.glb`) that chant *"Keys, keys, keys… o algo, o algo"*.

### 1.1 Flow (phases = `GameState.Phase`)

| # | Phase | What happens | Owner of the logic |
|---|-------|--------------|--------------------|
| 0 | `MENU` | Main menu (3D Jupiter background). «ИГРАТЬ» → launch cutscene | UI |
| 1 | `CUTSCENE_LAUNCH` | **Cutscene 1**: rocket on the launch pad, on-screen **«3… 2… 1… GO!»** synced to the user's voice file, ignition, smoke/fire, lift-off, leaves the atmosphere, Earth model below, open space. Ends → `SceneLoader.change_scene(SceneLoader.GAME)` | AI/Cutscenes |
| 2 | `CRUISE` | First person inside the ship, autopilot to Jupiter. Missions 1–4 | Gameplay |
| 3 | `CUTSCENE_ARRIVAL` | **Cutscene 2** (overlay): exterior shot, ship (rocket model) arrives at Jupiter and enters orbit (does NOT land) | AI/Cutscenes (scene), Gameplay (trigger) |
| 4 | `ORBIT` | Back inside. Jupiter is huge in the windows, slowly drifting (orbit). ~10 s of calm (`GPGameFlow.orbit_calm_duration`) | Gameplay + Interior (view) |
| 5 | `BLACKOUT` | Red siren, all lights die (only the player's dim flashlight + red emergency lamps), sparks/smoke. **Oxygen & Energy drain**. Run to the electrical room, do the breaker mini-task, or die of suffocation | Gameplay |
| 6 | `INVASION` | Power restored → keys break in (`Events.enemy_attack_started`, wave timeline t = 0). Glowing guide path to the **armory**, pick up the blaster (equip animation), fight 6 timed waves | Gameplay + AI |
| 7 | `CUTSCENE_FINALE` | **Cutscene 3**: when the last key is destroyed: exterior — ship turns away from Jupiter and flies back to Earth; big beautiful text **«ИГРА ПРОЙДЕНА»** + run stats + «В ГЛАВНОЕ МЕНЮ» | AI/Cutscenes |
| — | `GAME_OVER` | Death screen (reason), «ПОВТОРИТЬ» (from checkpoint) / «ГЛАВНОЕ МЕНЮ» | UI |

Checkpoints: `GameState.checkpoint_phase` = `CRUISE` at game start, set to
`BLACKOUT` when the blackout begins. Retry = `GameState.start_phase_override =
GameState.checkpoint_phase` then `SceneLoader.change_scene(SceneLoader.GAME)`.
The game scene must support starting directly at `CRUISE`, `ORBIT`,
`BLACKOUT`, `INVASION` (earlier missions auto-completed; for `INVASION` the
player gets the blaster immediately and waves start after 2 s). Command line:
`godot --path . res://scenes/game/game.tscn -- --start-phase=blackout`.

### 1.2 Missions (ids are StringName, strictly sequential)

The first mission is given at once; every next one appears **10 s after the
previous one is completed** (`GPGameFlow.mission_chain_delay` / `mission6_delay`).
Meanwhile it stays locked and the HUD mission list counts down on its row
(«Откроется через N с», `Events.mission_pending(id, seconds)`). 4 → 5 is bridged by
the arrival cutscene and ~10 s of calm in orbit; mission 5 starts with the blackout.

| # | id | Title (RU) | Completion |
|---|----|-----------|-----------|
| 1 | `&"nav_check"` | Проверить навигацию на мостике | hold-interact ~2 s at the nav console (`Anchor_NavConsole`) |
| 2 | `&"eat"` | Подкрепиться в жилом отсеке | eat any space food (guide → nearest food in the living quarters) |
| 3 | `&"airlock"` | Проверить давление шлюза | hold-interact ~2 s at the airlock panel (`Anchor_AirlockPanel`) |
| 4 | `&"scanners"` | Откалибровать сканеры перед Юпитером | hold-interact ~3 s at the scanner console (`Anchor_ScannerConsole`) → arrival cutscene |
| 5 | `&"power_weapon"` | Включить аварийный свет и забрать оружие | (a) breaker mini-task at `Anchor_Breaker` → power restored, attack starts; (b) pick up the blaster at `Anchor_WeaponPickup` |
| 6 | `&"destroy_keys"` | Уничтожить все аномальные ключи | `Events.all_enemies_defeated` (description shows "Осталось: N") |

### 1.3 Survival rules (Gameplay)
* **Health** 100. Key hit = **−4 HP** (+ ~0.8 s invulnerability, so 25 hits kill). 0 → death.
* **Hunger** starts at **100**, **−1 every 3 s**. Food restores it (+15…+40). At 0 → health drains slowly (death reason `&"starvation"`).
* **Oxygen** 100, stable; during `BLACKOUT` drains so that the player has **~70 s** (`GPSurvival.oxygen_blackout_duration`) to restore power; regenerates after power is restored. 0 → `&"suffocation"` death.
* **Energy** 100; drains during `BLACKOUT` (flashlight dims when low); regenerates after.

### 1.4 Wave timeline (AI, strict, measured from `Events.enemy_attack_started`)

| t (s) | spawn | total so far |
|------:|------:|-------------:|
| 0  | 5  | 5  |
| 5  | 5  | 10 |
| 15 | 10 | 20 |
| 25 | 15 | 35 |
| 30 | 15 | 50 |
| 40 | 20 (final) | 70 |

Waves are time-based (they do not wait for kills). Finale when **all 70** are
spawned and none is alive → `Events.all_enemies_defeated` (once).

### 1.5 Countdown voice (user file)
`res://assets/audio/voice/countdown_3_2_1_go.mp3` (ElevenLabs "Jessica", 3.40 s, mono 44.1 kHz).
Measured word onsets: **"3" 0.08 s · "2" 0.94 s · "1" 1.78 s · "GO!" 2.76 s** (each ~0.5 s).
The on-screen countdown must switch exactly at these times (start the audio and the text timer together).

---

## 2. Domains & file ownership (STRICT)

A subagent may create/modify files **only** inside its own paths. Everything
else is read-only for it. Lead-owned files are frozen contracts.

| Domain | Owns (create/modify) |
|--------|----------------------|
| **Lead Architect** | `project.godot`, `export_presets.cfg`, `.gitignore`, `.gitattributes`, `icon.svg`, `README.md`, `CREDITS.md`, `docs/**`, `autoload/events.gd`, `default_bus_layout.tres` (initial), `scripts/util/**`, `shaders/common/**`, `resources/sky/**`, `assets/textures/sky/**`, `assets/models/external/**`, `assets/audio/voice/countdown_3_2_1_go.mp3`, `tools/sky/**`, `tests/lead/**` |
| **Subagent_Architect_UI** | `autoload/settings.gd`, `autoload/input_hub.gd`, `autoload/scene_loader.gd`, `scenes/main/**`, `scenes/ui/**`, `scripts/ui/**`, `ui/**` (theme, fonts, icons), `assets/textures/ui/**`, `tests/ui/**`, `tools/ui/**`, `assets/icons/**` (launcher icons) |
| **Subagent_3D_Interior_Assets** | `autoload/vfx.gd`, `scenes/ship/**`, `scenes/props/**`, `scenes/vfx/**`, `scripts/ship/**`, `scripts/props/**`, `scripts/vfx/**`, `materials/**`, `shaders/ship/**`, `shaders/props/**`, `shaders/vfx/**`, `assets/models/generated/**`, `assets/textures/ship/**`, `assets/textures/props/**`, `assets/textures/vfx/**`, `tools/asset_builder/**`, `tests/interior/**` |
| **Subagent_Gameplay_Systems** | `autoload/game_state.gd`, `scenes/game/**`, `scenes/player/**`, `scenes/interactables/**`, `scenes/minigames/**`, `scripts/gameplay/**`, `scripts/player/**`, `scripts/interactables/**`, `scripts/minigames/**`, `tests/gameplay/**` |
| **Subagent_AI_Cutscenes_Audio** | `autoload/audio_manager.gd`, `default_bus_layout.tres` (may add effects, must keep bus names), `scenes/enemies/**`, `scenes/cutscenes/**`, `scenes/space/**`, `scripts/ai/**`, `scripts/cutscenes/**`, `scripts/audio/**`, `shaders/cutscenes/**`, `assets/audio/**` (except the user's countdown file), `assets/textures/cutscenes/**`, `assets/models/cutscenes/**`, `tools/audio/**`, `tests/ai/**` |

Rules:
1. **Never reference another domain's `class_name`** in code (they may not exist
   yet in your worktree). Talk across domains only through: autoload APIs
   (`Events`, `Settings`, `InputHub`, `SceneLoader`, `AudioManager`, `VFX`,
   `GameState`), groups, node names listed here, duck typing (`has_method()`),
   and `load()` of the scene paths listed here (guard with `ResourceLoader.exists()`).
2. Every `class_name` you declare MUST start with your domain prefix:
   UI → `UI…` · Interior → `Ship…` · Gameplay → `GP…` · AI/Cutscenes/Audio → `AI…`.
   (Lead: `ModelUtil`.) Autoload names are reserved.
3. Autoload stubs in `autoload/` define the API. The owner implements them
   **keeping every public name & signature** (you may add members).
4. Do not edit `project.godot`. If you need a project setting / input action /
   layer, write it in your final report ("Requests for lead").
5. Test scenes go to `tests/<domain>/` (excluded from export).

---

## 3. Autoloads (see the files for full doc comments)

| Name | File | Owner | Purpose |
|------|------|-------|---------|
| `Events` | `autoload/events.gd` | Lead | Global signal bus (frozen) |
| `Settings` | `autoload/settings.gd` | UI | Quality presets, sensitivity, volumes, persistence; quality groups |
| `InputHub` | `autoload/input_hub.gd` | UI | Unified look/move input (touch joystick, swipe, mouse, gamepad) |
| `SceneLoader` | `autoload/scene_loader.gd` | UI | Fades, threaded loading screen, scene path constants, `play_overlay()` for cutscene 2 |
| `AudioManager` | `autoload/audio_manager.gd` | AI | All audio: sfx (2D/3D), loops, music cross-fade, voice, key chatter throttling. Also listens to `Events.ship_announcement` and plays its `voice_id` |
| `VFX` | `autoload/vfx.gd` | Interior | Pooled effects: `spawn()`, `spawn_tracer()`, `spawn_decal()` |
| `GameState` | `autoload/game_state.gd` | Gameplay | Phase enum, run stats, checkpoint, `player`/`ship` references, CLI `--start-phase=` parsing |

---

## 4. Scenes & cross-domain contracts

### 4.1 Scene paths (constants in `SceneLoader`)
| Path | Owner | Root |
|------|-------|------|
| `res://scenes/main/main_menu.tscn` (main scene) | UI | Control/Node |
| `res://scenes/cutscenes/cutscene_launch.tscn` | AI | Node3D |
| `res://scenes/game/game.tscn` | Gameplay | Node3D |
| `res://scenes/cutscenes/cutscene_jupiter_arrival.tscn` | AI | Node3D (works inside a SubViewport) |
| `res://scenes/cutscenes/cutscene_finale.tscn` | AI | Node3D |

### 4.2 Game scene composition (Gameplay)
`game.tscn` / `game.gd` instantiates at runtime (each guarded by `ResourceLoader.exists()`,
with a graceful fallback so every domain can be tested alone):

| Path | Owner | Notes |
|------|-------|-------|
| `res://scenes/ship/ship_interior.tscn` | Interior | The whole ship level (+ space view through windows) |
| `res://scenes/player/player.tscn` | Gameplay | Placed at anchor `Anchor_PlayerSpawn` |
| `res://scenes/enemies/wave_spawner.tscn` | AI | Waits for `Events.enemy_attack_started` |
| `res://scenes/ui/hud.tscn` | UI | CanvasLayer, listens to `Events` only |
| `res://scenes/ui/touch_controls.tscn` | UI | CanvasLayer, writes `InputHub` / `Input.action_press()` |
| `res://scenes/ui/pause_menu.tscn` | UI | CanvasLayer, `PROCESS_MODE_ALWAYS`, opens on action `pause` / Android back |
| `res://scenes/ui/game_over.tscn` | UI | CanvasLayer, shows itself on `Events.game_over` |
| `res://scenes/ui/nav_guide.tscn` | UI | Node3D: glowing animated floor path from player to the `Events.nav_target_changed` target (NavigationServer3D path on the ship navmesh, fallback straight line) |
| `res://scenes/minigames/breaker_minigame.tscn` | Gameplay | Breaker mini-task UI (opened on demand) |

### 4.3 ShipInterior (Interior → everyone)
`res://scenes/ship/ship_interior.tscn`, root `Node3D` in group `"ship_interior"`, sets
`GameState.ship = self` in `_ready()`. Public methods:
* `get_anchor(id: StringName) -> Node3D` — Marker3D by name (null if missing).
* `get_anchors(group: StringName) -> Array[Node3D]` — markers in a group.

It listens to `Events.lighting_mode_changed` (`&"normal"`, `&"alarm"`, `&"blackout"`,
`&"restored"`) and `Events.space_view_mode_changed` (`&"cruise"`, `&"orbit"`)
and does all lighting/emissive/beacon/window changes itself (sparks bursts at
`spark_point` anchors when the blackout hits). It detects the player in room
zones and emits `Events.player_room_changed(room_id, room_name)`.

**Required anchors** (Marker3D, exact names; −Z axis = the direction the player faces when using it,
i.e. the marker's −Z points from the player position *towards* the device):

| Name | Group | Where |
|------|-------|-------|
| `Anchor_PlayerSpawn` | `anchor` | Bridge, standing, facing the main window |
| `Anchor_NavConsole` | `anchor` | Bridge, navigation console (front of its screen) |
| `Anchor_ScannerConsole` | `anchor` | Bridge or sensor bay, scanner console |
| `Anchor_AirlockPanel` | `anchor` | Airlock, pressure panel |
| `Anchor_Breaker` | `anchor` | Electrical room, main breaker panel |
| `Anchor_WeaponPickup` | `anchor` | Armory, empty slot on the weapon rack/pedestal where the blaster is placed (marker = blaster centre) |
| `Anchor_Food_01…N` (N ≥ 10) | `food_spawn` | Food spots: ≥ 4 in the living quarters, ≥ 3 in the food storage, rest in corridors/bridge. Marker = resting position of the item on a surface |
| `EnemySpawn_01…N` (N ≥ 8) | `enemy_spawn` | Hull breaches / vents spread through the ship, at 1.2–2.2 m height, inside navigable space |
| `SparkPoint_01…N` (N ≥ 6) | `spark_point` | Panels/cables that burst into sparks during the blackout |

Room zones: `Area3D` in group `"room_zone"`, collision mask = layer 2 (player), with
metadata `room_id: StringName` and `room_name: String`:
`bridge` «Мостик», `quarters` «Жилой отсек», `food_storage` «Склад еды»,
`airlock` «Шлюз», `armory` «Оружейная», `electrical` «Электрощитовая»,
`corridor` «Коридор» (+ optional `engine` «Машинное отделение»).

Navigation: a `NavigationRegion3D` named `NavRegion` (group `"ship_navmesh"`) with a
baked `NavigationMesh` covering every walkable floor (agent radius 0.35 m, height 1.8 m,
max climb 0.3 m), cell size 0.1. Doors must never block navigation (open doorways or
auto doors that open for both the player and enemies).

Layout constraints: the **armory must be within ~10 m walking distance of the breaker**
(the invasion starts the moment power is restored); total walk from bridge to the far
end ≤ ~45 m; corridors ≥ 2.2 m wide and ≥ 2.6 m high (keys fly in them).

### 4.4 Prop visuals (Interior → Gameplay)
Visual-only scenes (no collision/logic unless stated). Real-world scale, meters.

**Food** — `res://scenes/props/food/`: `food_tube.tscn` (id `&"food_tube"`, Soviet-style
space food tube, e.g. «БОРЩ»), `food_ration.tscn` (`&"food_ration"`, vacuum-sealed
ration tray), `food_bar.tscn` (`&"food_bar"`, energy bar in foil), `food_juice.tscn`
(`&"food_juice"`, juice pouch with a straw). Root `Node3D`, origin = centre, label
side faces **+Z**, child `Marker3D` **`MouthPoint`** (the end that goes to the mouth).
Method `set_bites(n: int)` — visual eating progress 0 (intact) … 3 (finished/empty).

**Blaster** — `res://scenes/props/weapons/blaster.tscn`: root `Node3D`, ~0.5 m long,
barrel along **−Z**, grip down (−Y), looks great at 20 cm from the camera. Children:
`Muzzle` (Marker3D at the barrel tip, −Z forward), `Grip` (Marker3D at the hand
position), `EnergyCell` (Node3D, removable power cell; its rest transform = inserted).
Methods: `set_glow(intensity: float)` (0..1 energy coils emission),
`play_muzzle_flash()` (brief flash light + sprite at `Muzzle`), `set_heat(t: float)` (0..1).
Must render on visual layer 2 (`viewmodel`) as well as 1 when used as a viewmodel —
Gameplay sets layers via `ModelUtil.set_layers_recursive()`.
Optional: `res://scenes/props/fp/glove_right.tscn` (space-suit glove gripping a pistol
handle) used by Gameplay if present.

**Breaker panel** — placed by Interior in the electrical room, root in group
`"breaker_panel"`: `set_lever_on(on: bool)` (animated knife switch), `set_fault(active: bool)`
(blinking red LEDs + periodic sparks), optional `set_breakers(states: Array)`.

**Consoles** — nav console (group `"console_nav"`), scanner console
(`"console_scanner"`), airlock panel (`"panel_airlock"`): `set_screen_state(state: StringName)`
with `&"idle"`, `&"active"`, `&"progress"`, `&"success"`, `&"alarm"`, `&"off"`, and
`set_progress(t: float)` (0..1, shown on the screen). Animated emissive screens.

### 4.5 Player (Gameplay → everyone)
`res://scenes/player/player.tscn`, root `CharacterBody3D`, group `"player"`, sets
`GameState.player = self`. Physics layer 2, mask 1. Eye height 1.65 m.
* `take_damage(amount: float, source_position: Vector3 = Vector3.INF, kind: StringName = &"generic") -> void`
* `heal(amount: float) -> void`
* `get_camera() -> Camera3D` (current camera; near 0.03, far 6000)
* `is_dead() -> bool`
* Flashlight `SpotLight3D` on the camera (auto on in blackout).
* Reacts to `Events.camera_shake_requested`.
Interactables are `Area3D` on physics layer 4 (`interactable`).

### 4.6 Enemies (AI → Gameplay)
`res://scenes/enemies/key_enemy.tscn`, root `CharacterBody3D` (flying, `MOTION_MODE_FLOATING`),
group `"enemy"`, physics layer 3, mask 1. Uses the user's key model
(`ModelUtil.instance_model(ModelUtil.KEY, 0.7)`), the face on the bow looks at the player.
* `take_damage(amount: float, hit_position: Vector3, hit_normal: Vector3) -> void`
* `is_dead() -> bool`; signal `died`.
* Design: dies from **2 blaster hits** (HP 30, blaster damage 18); attack = wind-up
  (glow + voice) then lunge; on contact `player.take_damage(4.0, global_position, &"key")`,
  then recoil + ≥ 1.5 s cooldown. Pathfinding on the ship navmesh (fly at 1.2–2.0 m)
  with avoidance; LOD/throttling so 70 keys run on mobile.

`res://scenes/enemies/wave_spawner.tscn` — `Node`; on `Events.enemy_attack_started`
runs the timeline (§1.4), spawns at `enemy_spawn` anchors ≥ 8 m from the player when
possible (fallback: around the player), plays `VFX.spawn(&"breach_burst", …)` and
`AudioManager.play_sfx(&"hull_breach", …)`; emits `wave_started`, `enemy_spawned`,
`enemy_count_changed`, `all_waves_spawned`, `all_enemies_defeated`; handles
`Events.debug_kill_all_enemies`. Updates `GameState.run_stats["keys_killed"]`.

### 4.7 Cutscenes (AI)
Root `Node3D` with `signal finished`, exports `cutscene_id: StringName` and
`next_scene: String`. On `_ready`: `Events.cutscene_started.emit(id)`; at the end:
`Events.cutscene_finished.emit(id)`, `finished.emit()`, then if `next_scene != ""`
→ `SceneLoader.change_scene(next_scene)`. A «ПРОПУСТИТЬ ›» button appears after ~1 s.
Loaded with `SceneLoader.change_scene()`, a cutscene is built in `_ready` (its
pipelines compile under the loading screen) but its timeline — cues, audio, fade-in —
starts only on `SceneLoader.transition_finished`, i.e. once the loading screen is gone;
the game flow (`GPGame`) waits for the same signal, and the tree stays paused until then.
One frame never advances a cutscene clock by more than 0.1 s, so hitches cannot skip cues.
Each cutscene brings its own `WorldEnvironment`, camera(s), lights and `CanvasLayer` UI.
The arrival cutscene is shown by `SceneLoader.play_overlay()` inside a SubViewport with
`own_world_3d` while the tree is paused → its root must run with
`process_mode = PROCESS_MODE_ALWAYS`, size its UI from `get_viewport().get_visible_rect()`,
and use non-positional audio. The finale sets `GameState.set_phase(VICTORY)`, emits
`Events.game_won`, shows «ИГРА ПРОЙДЕНА» + `GameState.run_stats`, and «В ГЛАВНОЕ МЕНЮ».

### 4.8 Space view (Interior)
Through the ship windows: deep-space sky (shared shader) + Jupiter (`ModelUtil.JUPITER`).
`&"cruise"`: Jupiter small and far ahead; `&"orbit"`: Jupiter huge, slowly drifting
past the windows (orbit motion), lit by a sun `DirectionalLight3D` whose `cull_mask`
is **only layer 20 (`space`)**; space objects are on visual layer 20 only, so the sun never
lights the interior. Keep everything outside within 4000 m of the ship origin.

---

## 5. Ids

### 5.1 Sound ids (AudioManager, generated by AI)
* UI: `ui_click`, `ui_hover`, `ui_back`, `ui_toggle`, `ui_open`, `mission_new`, `mission_complete`, `notify_info`, `notify_warning`
* Player: `footstep_metal`, `jump`, `land`, `hurt`, `death`, `heartbeat` (loop), `breath_low_oxygen` (loop), `gasp`
* Food: `food_pickup`, `eat_bite`, `eat_swallow`, `drink_sip`
* Devices: `console_beep`, `console_confirm`, `console_progress` (loop), `scanner_calibrate` (loop), `airlock_hiss`, `pickup_item`, `door_open`, `door_close`
* Power: `power_down`, `power_up`, `lever_pull`, `breaker_click`, `electric_buzz` (loop), `sparks`, `siren` (loop)
* Weapon: `blaster_equip`, `blaster_fire`, `blaster_reload`, `blaster_empty`, `laser_impact`
* Enemies: `key_voice`, `key_fly_loop` (loop), `key_attack`, `key_hit`, `key_death`, `hull_breach`
* Ambience/loops: `amb_ship_hum`, `amb_engine`, `amb_orbit`
* Cutscenes: `countdown` (= the user's MP3), `rocket_ignition`, `rocket_engine_loop` (loop), `liftoff_roar`, `rocket_rumble`, `sonic_whoosh`, `ship_engine_burn` (loop), `ship_thrusters`, `cinematic_hit`
* Music: `music_menu`, `music_launch`, `music_cruise`, `music_tension`, `music_combat`, `music_victory`
* Ship computer voice (RU): `vo_autopilot` «Автопилот активирован. Курс — Юпитер.», `vo_orbit` «Выход на орбиту Юпитера завершён.», `vo_power_failure` «Внимание! Критический сбой энергосистемы!», `vo_oxygen_low` «Уровень кислорода критический.», `vo_power_restored` «Питание восстановлено.», `vo_intruders` «Внимание! Обнаружено вторжение!», `vo_weapon` «Оружие получено.», `vo_all_clear` «Угроза устранена. Курс — Земля.»

### 5.2 VFX ids (VFX autoload, built by Interior)
`sparks`, `spark_shower`, `electric_arc`, `smoke_puff`, `smoke_vent`, `steam_burst`,
`muzzle_flash`, `laser_impact`, `key_hit`, `key_explosion`, `breach_burst`, `food_crumbs`.
Decals: `scorch`. Tracer: `VFX.spawn_tracer(from, to, color)`.

### 5.3 Groups
`player`, `enemy`, `ship_interior`, `ship_navmesh`, `anchor`, `food_spawn`, `enemy_spawn`,
`spark_point`, `room_zone`, `breaker_panel`, `console_nav`, `console_scanner`,
`panel_airlock`, `interactable`, quality groups (§6.2).

### 5.4 Layers
Physics: 1 `world`, 2 `player`, 3 `enemy`, 4 `interactable`, 5 `projectile`, 6 `pickup`, 7 `trigger`.
Visual: 1 `world`, 2 `viewmodel`, 3 `vfx`, 20 `space`.

---

## 6. Mobile performance & quality

### 6.1 Budgets (mid-range Android, 60 FPS target; LOW preset ≥ 30 FPS on low-end)
* Visible: ≤ 250 k triangles, ≤ 200 draw calls in the ship; cutscenes may use more (user models use import LODs).
* Real-time lights: ≤ 8 affecting any mesh (split level geometry per room), shadows only on a few lights via quality groups. Prefer emissive surfaces + unshadowed `OmniLight3D`s. No LightmapGI (cannot be baked headless) — bake AO into vertex colors/textures instead.
* No SDFGI/SSAO/SSR/volumetric fog (not in Mobile renderer). Glow + filmic/AgX tonemap + depth fog are fine.
* Textures VRAM-compressed (ETC2/ASTC enabled), ≤ 1024² for props, ≤ 2048² for large surfaces, mipmaps on.
* Particles: GPUParticles3D, small counts, unshaded additive/alpha billboards, join `quality_particles`.
* Use `visibility_range_end` on small props, `OccluderInstance3D` with box/quad occluders on walls.
* No runtime CSG in shipped scenes (bake CSG to meshes offline), no per-frame allocations in hot loops, no `SCREEN_TEXTURE`/`DEPTH_TEXTURE` reads.

### 6.2 Quality presets (Settings)
LOW / MEDIUM / ULTRA («Низкая / Средняя / Ультра»). Groups applied automatically:
`quality_shadow_light`, `quality_shadow_ultra`, `quality_particles`,
`quality_hide_on_low`, `quality_ultra_only`, `quality_environment` (see `autoload/settings.gd`).

---

## 7. Assets supplied by the user (`res://assets/models/external/`, CC-BY-4.0, credit required)

| File | Content | Facts |
|------|---------|-------|
| `rocket.glb` | White multi-stage rocket with boosters (by **Ret.ouchs**, Sketchfab). Used for the launch pad AND as the ship exterior in cutscenes 2 & 3 | 322 k tris, 11 meshes, 2048×4096 texture. Native height ≈ 26.9 units along +Y, but the file has a huge offset (~(1, −167, −393)) → **always** use `ModelUtil.instance_model(ModelUtil.ROCKET, height, ModelUtil.Align.BOTTOM)`. Nose = +Y. Has an emissive "exhausters" material at the nozzles (bottom) |
| `jupiter.glb` | Jupiter (by **SebastianSosnowski**) | Planet sphere radius 10 units + an almost invisible ring plane (radius 18, alpha 0.008). Fitting by AABB includes the ring: planet diameter = 0.556 × fitted size. 4K albedo + normal map (imported at 2048) |
| `earth.glb` | Earth with clouds + atmosphere shells (by **AirStudios**) | 600 k tris (3 UV spheres, import LODs on). Radius ≈ 0.98 × fitted half-size. Emissive night lights texture |
| `key.glb` | Brass key with a **human face** on the bow (by **Mango99990**) — the enemy | 42 k tris, PBR (albedo/ORM/normal, imported at 1024). Long axis = Y (bow/face at +Y, teeth at −Y), the face looks towards **+Z**, thin in Z. Native size ≈ 0.88 × 1.9 × 0.2 |
| `assets/audio/voice/countdown_3_2_1_go.mp3` | Countdown voice (ElevenLabs) | see §1.5 |

Shared look: `res://resources/sky/space_sky_material.tres` (shader
`res://shaders/common/space_sky.gdshader` + `res://assets/textures/sky/nebula_panorama.png`).
Use it as `Sky.sky_material` (duplicate it to tweak parameters). Rotate the sky with
`Environment.sky_rotation`.

---

## 8. Conventions
* GDScript 2.0 with static types, tabs, `snake_case.gd`, one class per file, signals past-tense.
* `@export` tunables, no magic numbers scattered; doc comments (`##`) on public API.
* No `print` spam in shipped code (`push_warning` for problems). Zero script errors.
* UTF-8 Russian strings for all UI/subtitles.
* Pause: gameplay nodes use `PROCESS_MODE_INHERIT` (paused with the tree); menus/overlays `PROCESS_MODE_ALWAYS`.
* Android: back button = `NOTIFICATION_WM_GO_BACK_REQUEST` → pause menu (UI).
* Desktop is supported for testing: WASD + mouse (captured), E interact, LMB fire, R reload, Shift sprint, Esc pause.

---

## 9. Testing (every subagent must self-test)
* Godot: `godot` on PATH = **4.7.stable**. ALSA/audio-driver errors are harmless (dummy driver).
* First run in a fresh checkout: `godot --headless --path . --import` (~40 s, imports the user models).
* Headless smoke run: `godot --headless --path . --quit-after 600 res://path/scene.tscn 2>&1 | grep -E "SCRIPT ERROR|ERROR|WARNING" `
* Rendered frames (software Vulkan, Mobile renderer):
  `xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method mobile --resolution 1280x720 --write-movie /ABS/SCRATCH/frames/f.png --fixed-fps 30 --quit-after 150 res://path/scene.tscn`
  → PNG frames you can open with the Read tool (downscale/crop with PIL first to save context).
  Movie mode is deterministic (fixed timestep) — ideal for checking cutscenes and animations.
* Write test output to your own absolute scratch folder, not to `user://` (shared between agents).
