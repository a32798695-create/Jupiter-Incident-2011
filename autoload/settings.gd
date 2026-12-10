extends Node
## ============================================================================
##  Settings — user settings + graphics quality (autoload "Settings").
##  OWNER: Subagent_Architect_UI (implements). API below is a CONTRACT:
##  keep every public member/method name & signature; you may add more.
##  Persisted to user://settings.cfg.
##
##  Quality groups (any domain may put nodes in these groups; Settings applies
##  them automatically on quality change AND when such a node enters the tree):
##    "quality_shadow_light"   Light3D: shadow_enabled = MEDIUM or ULTRA
##    "quality_shadow_ultra"   Light3D: shadow_enabled = ULTRA only
##    "quality_particles"      GPUParticles3D/CPUParticles3D/GPUParticles2D:
##                             amount_ratio = get_particle_scale()
##    "quality_hide_on_low"    Node3D/CanvasItem: visible = quality >= MEDIUM
##    "quality_ultra_only"     Node3D/CanvasItem: visible = quality == ULTRA
##    "quality_environment"    WorldEnvironment: apply_environment_quality()
## ============================================================================

signal changed

enum Quality { LOW = 0, MEDIUM = 1, ULTRA = 2 }

var quality: int = Quality.MEDIUM
## Look sensitivity multiplier (0.2 .. 3.0).
var look_sensitivity: float = 1.0
var invert_y: bool = false
## Linear volumes 0..1 applied to buses Master/Music/SFX/Voice.
var master_volume: float = 1.0
var music_volume: float = 0.8
var sfx_volume: float = 1.0
var voice_volume: float = 1.0
var show_fps: bool = false
var haptics_enabled: bool = true
var aim_assist: bool = true
## Touch controls opacity 0.2..1.0 and scale 0.7..1.4.
var touch_opacity: float = 0.65
var touch_scale: float = 1.0


func set_quality(level: int) -> void:
	quality = clampi(level, Quality.LOW, Quality.ULTRA)
	Events.quality_changed.emit(quality)
	changed.emit()
	Events.settings_changed.emit()


## Multiplier for particle amounts (LOW 0.35, MEDIUM 0.7, ULTRA 1.0).
func get_particle_scale() -> float:
	match quality:
		Quality.LOW:
			return 0.35
		Quality.MEDIUM:
			return 0.7
	return 1.0


func get_shadows_enabled() -> bool:
	return quality >= Quality.MEDIUM


## Applies render scale / MSAA / LOD settings to any Viewport (root or SubViewport).
func apply_viewport_quality(_vp: Viewport) -> void:
	pass


## Applies glow/fog/adjustment toggles for the current quality to an Environment.
func apply_environment_quality(_env: Environment) -> void:
	pass


func save_settings() -> void:
	pass


func load_settings() -> void:
	pass
