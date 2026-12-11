class_name UIDamageIndicator
extends Control
## Directional damage arcs around the screen centre. The angle is computed
## from the damage source position relative to the current camera (player's
## get_camera() via duck typing, else the viewport camera); it keeps tracking
## the source while it fades, so turning towards it moves the arc to the top.

const RADIUS := 150.0
const ARC_HALF := 0.36
const LIFETIME := 1.4
const MAX_ARCS := 6

var _arcs: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(false)


func add_hit(source_position: Vector3, amount: float) -> void:
	if source_position == Vector3.INF:
		return
	if _arcs.size() >= MAX_ARCS:
		_arcs.pop_front()
	_arcs.append({"pos": source_position, "life": LIFETIME, "strength": clampf(amount / 25.0, 0.45, 1.0)})
	set_process(true)


func clear() -> void:
	_arcs.clear()
	queue_redraw()


func _process(delta: float) -> void:
	for arc in _arcs:
		arc["life"] = float(arc["life"]) - delta
	_arcs = _arcs.filter(func(a: Dictionary) -> bool: return float(a["life"]) > 0.0)
	queue_redraw()
	if _arcs.is_empty():
		set_process(false)


func _draw() -> void:
	var cam := UIHudContext.get_camera(self)
	if cam == null:
		return
	var c := size * 0.5
	var inv := cam.global_transform.affine_inverse()
	for arc in _arcs:
		var local: Vector3 = inv * (arc["pos"] as Vector3)
		var ang := atan2(local.x, -local.z) - PI * 0.5   # 0 = up on screen
		var life := float(arc["life"]) / LIFETIME
		var a := clampf(life * 1.6, 0.0, 1.0) * float(arc["strength"])
		var r := RADIUS + (1.0 - life) * 12.0
		var outer := UIDraw.ring_sector(c, r, r + 16.0, ang - ARC_HALF, ang + ARC_HALF, 20)
		var cols := PackedColorArray()
		var n := outer.size() / 2
		for i in outer.size():
			var t := float(i % n) / maxf(n - 1, 1)
			var edge := 1.0 - absf(t - 0.5) * 2.0
			cols.append(Color(1.0, 0.12, 0.08, a * (0.25 + 0.75 * edge) * (1.0 if i < n else 0.35)))
		draw_polygon(outer, cols)
		var tip := c + Vector2(cos(ang), sin(ang)) * (r + 26.0)
		var side := Vector2(cos(ang + PI * 0.5), sin(ang + PI * 0.5)) * 9.0
		draw_colored_polygon(PackedVector2Array([tip, c + Vector2(cos(ang), sin(ang)) * (r + 17.0) + side, c + Vector2(cos(ang), sin(ang)) * (r + 17.0) - side]), Color(1.0, 0.3, 0.2, a))
