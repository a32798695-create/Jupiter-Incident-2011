extends Node
## ============================================================================
##  VFX — pooled visual effects (autoload "VFX").
##  OWNER: Subagent_3D_Interior_Assets (implements + builds effect scenes in
##  res://scenes/vfx/). API below is a CONTRACT: keep names & signatures.
##  Effect ids are listed in docs/ARCHITECTURE.md ("VFX ids"). Unknown ids must
##  never crash: warn once and return null. Effects free/recycle themselves.
##  All particle nodes should join group "quality_particles".
## ============================================================================

## Spawns a one-shot effect at a world position, oriented so its local +Y
## follows `normal`. parent == null -> added to the current scene root.
func spawn(_id: StringName, _position: Vector3, _normal: Vector3 = Vector3.UP, _parent: Node = null) -> Node3D:
	return null


## Short glowing laser bolt/tracer travelling from -> to (blaster shots).
func spawn_tracer(_from: Vector3, _to: Vector3, _color: Color = Color(0.35, 0.9, 1.0)) -> void:
	pass


## Persistent scorch/impact decal on a surface (auto-fades, capped count).
func spawn_decal(_id: StringName, _position: Vector3, _normal: Vector3) -> void:
	pass


func has_effect(_id: StringName) -> bool:
	return false
