class_name ShipFood
extends Node3D
## Space food prop (docs §4.4): origin = centre, label faces +Z, child Marker3D
## "MouthPoint" (the end that goes to the mouth), set_bites(0..3) = eating progress.
## Built by tools/asset_builder/props/build_props.gd. Bite stages are data on the
## parts: meta "bite_vis" (bit n = visible at n bites) and "bite_xf" (4 transforms).
## When it rests in the world as a pickup (parent has get_hunger_restore()), the
## "Model" node takes its meta "rest_xf" so trays/bars lie flat with the label up.

@export var food_id: StringName = &"food_tube"

var _bites := 0
var _parts: Array[Node3D] = []
var _tween: Tween


func _ready() -> void:
	for n in find_children("*", "Node3D", true, false):
		if n.has_meta(&"bite_vis") or n.has_meta(&"bite_xf"):
			_parts.append(n as Node3D)
	var model := get_node_or_null(^"Model") as Node3D
	var p := get_parent()
	if model and model.has_meta(&"rest_xf") and p and p.has_method(&"get_hunger_restore"):
		model.transform = model.get_meta(&"rest_xf")
	_apply(true)


func set_bites(n: int) -> void:
	var b := clampi(n, 0, 3)
	if b == _bites:
		return
	_bites = b
	_apply(not is_inside_tree())


func get_bites() -> int:
	return _bites


func _apply(instant: bool) -> void:
	if _tween:
		_tween.kill()
		_tween = null
	for part in _parts:
		if part.has_meta(&"bite_vis"):
			part.visible = ((int(part.get_meta(&"bite_vis")) >> _bites) & 1) == 1
		if part.has_meta(&"bite_xf"):
			var xfs: Array = part.get_meta(&"bite_xf")
			var xf: Transform3D = xfs[_bites]
			if instant:
				part.transform = xf
			else:
				if _tween == null:
					_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				_tween.tween_property(part, ^"transform", xf, 0.16)
