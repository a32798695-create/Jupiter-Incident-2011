extends Node3D
## Fake ShipInterior for AI tests (duck-typed get_anchor / get_anchors).


func get_anchor(id: StringName) -> Node3D:
	return get_node_or_null(NodePath(String(id))) as Node3D


func get_anchors(group: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c in get_children():
		if c is Node3D and c.is_in_group(group):
			out.append(c)
	return out
