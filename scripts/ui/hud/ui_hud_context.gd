class_name UIHudContext
extends RefCounted
## Cross-domain lookups for the HUD (duck typed, never references other
## domains' classes): the active camera and the player node.


## Player camera via GameState.player.get_camera() if available, else the
## viewport's current Camera3D. May return null (no 3D / no player).
static func get_camera(from: Node) -> Camera3D:
	var player: Node = GameState.player
	if player != null and is_instance_valid(player) and player.has_method(&"get_camera"):
		var cam := player.call(&"get_camera") as Camera3D
		if cam != null and cam.is_inside_tree():
			return cam
	if from != null and from.is_inside_tree():
		return from.get_viewport().get_camera_3d()
	return null


static func get_player() -> Node3D:
	var player: Node3D = GameState.player
	if player != null and is_instance_valid(player) and player.is_inside_tree():
		return player
	return null
