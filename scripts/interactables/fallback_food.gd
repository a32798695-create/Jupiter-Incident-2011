class_name GPFallbackFood
extends Node3D
## Procedural stand-in for the Interior food props (used only when
## res://scenes/props/food/*.tscn is missing). Same API as the real props:
## origin = centre, label faces +Z, child Marker3D "MouthPoint", set_bites(0..3).

@export var food_id: StringName = &"food_tube"

var _bites := 0
var _body: MeshInstance3D
var _body_rest: Transform3D
var _extra: Array[MeshInstance3D] = []


func _ready() -> void:
	if get_child_count() == 0:
		_build()


func set_bites(n: int) -> void:
	_bites = clampi(n, 0, 3)
	if _body == null:
		return
	var t := float(_bites) / 3.0
	match food_id:
		&"food_tube":
			# Squeezed tube: flattens from the crimped end.
			_body.transform = _body_rest * Transform3D(Basis.from_scale(Vector3(1.0, 1.0 - 0.45 * t, 1.0 - 0.62 * t)), Vector3.ZERO)
		&"food_ration":
			_body.transform = _body_rest.translated(Vector3(0.0, -0.008 * t, 0.0)) * Transform3D(Basis.from_scale(Vector3(1.0 - 0.75 * t, 1.0 - 0.5 * t, 1.0 - 0.3 * t)), Vector3.ZERO)
			_body.visible = _bites < 3
		&"food_bar":
			# Bitten from the +X (mouth) end, the -X end stays put.
			var sx := 1.0 - 0.8 * t
			_body.transform = Transform3D(_body_rest.basis * Basis.from_scale(Vector3(sx, 1.0, 1.0)), _body_rest.origin + Vector3(-0.06 * (1.0 - sx), 0.0, 0.0))
		&"food_juice":
			_body.transform = _body_rest * Transform3D(Basis.from_scale(Vector3(1.0 - 0.15 * t, 1.0 - 0.1 * t, 1.0 - 0.7 * t)), Vector3.ZERO)


func get_bites() -> int:
	return _bites


func _mat(color: Color, metallic: float = 0.0, roughness: float = 0.6, emission: Color = Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission != Color.BLACK:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = 0.6
	return m


func _mesh(mesh: Mesh, mat: Material, xf: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	add_child(mi)
	return mi


func _build() -> void:
	var mouth := Marker3D.new()
	mouth.name = "MouthPoint"
	var x_axis := Basis(Vector3(0, 0, 1), -PI * 0.5) # cylinder Y -> X
	match food_id:
		&"food_tube":
			var body := CylinderMesh.new()
			body.top_radius = 0.021
			body.bottom_radius = 0.021
			body.height = 0.125
			body.radial_segments = 16
			_body = _mesh(body, _mat(Color(0.86, 0.87, 0.88), 0.85, 0.28), Transform3D(x_axis, Vector3(-0.005, 0, 0)))
			var label := CylinderMesh.new()
			label.top_radius = 0.0216
			label.bottom_radius = 0.0216
			label.height = 0.06
			label.radial_segments = 16
			_extra.append(_mesh(label, _mat(Color(0.72, 0.08, 0.06), 0.1, 0.5), Transform3D(x_axis, Vector3(-0.01, 0, 0))))
			var crimp := BoxMesh.new()
			crimp.size = Vector3(0.016, 0.046, 0.006)
			_extra.append(_mesh(crimp, _mat(Color(0.8, 0.8, 0.82), 0.9, 0.3), Transform3D(Basis(), Vector3(-0.075, 0, 0))))
			var neck := CylinderMesh.new()
			neck.top_radius = 0.008
			neck.bottom_radius = 0.018
			neck.height = 0.014
			_extra.append(_mesh(neck, _mat(Color(0.86, 0.87, 0.88), 0.85, 0.28), Transform3D(x_axis, Vector3(0.064, 0, 0))))
			var cap := CylinderMesh.new()
			cap.top_radius = 0.009
			cap.bottom_radius = 0.009
			cap.height = 0.016
			_extra.append(_mesh(cap, _mat(Color(0.85, 0.12, 0.1), 0.0, 0.45), Transform3D(x_axis, Vector3(0.078, 0, 0))))
			mouth.position = Vector3(0.088, 0, 0)
		&"food_ration":
			var tray := BoxMesh.new()
			tray.size = Vector3(0.16, 0.032, 0.11)
			_extra.append(_mesh(tray, _mat(Color(0.42, 0.45, 0.36), 0.2, 0.7), Transform3D(Basis(), Vector3(0, -0.004, 0))))
			var food := BoxMesh.new()
			food.size = Vector3(0.14, 0.012, 0.09)
			_body = _mesh(food, _mat(Color(0.62, 0.36, 0.18), 0.0, 0.85), Transform3D(Basis(), Vector3(0, 0.014, 0)))
			var film := BoxMesh.new()
			film.size = Vector3(0.05, 0.002, 0.04)
			_extra.append(_mesh(film, _mat(Color(0.95, 0.9, 0.7), 0.0, 0.4, Color(0.4, 0.35, 0.2)), Transform3D(Basis(), Vector3(-0.045, 0.0125, 0.025))))
			mouth.position = Vector3(0.08, 0.016, 0)
		&"food_bar":
			var bar := BoxMesh.new()
			bar.size = Vector3(0.12, 0.018, 0.036)
			_body = _mesh(bar, _mat(Color(0.78, 0.66, 0.32), 0.9, 0.22), Transform3D())
			var band := BoxMesh.new()
			band.size = Vector3(0.045, 0.0186, 0.0366)
			_extra.append(_mesh(band, _mat(Color(0.1, 0.2, 0.55), 0.3, 0.4), Transform3D(Basis(), Vector3(-0.025, 0, 0))))
			mouth.position = Vector3(0.062, 0, 0)
		_:
			var pouch := BoxMesh.new()
			pouch.size = Vector3(0.085, 0.115, 0.026)
			_body = _mesh(pouch, _mat(Color(0.95, 0.55, 0.08), 0.15, 0.35), Transform3D(Basis(), Vector3(0, -0.01, 0)))
			var lbl := BoxMesh.new()
			lbl.size = Vector3(0.06, 0.05, 0.0275)
			_extra.append(_mesh(lbl, _mat(Color(0.25, 0.7, 0.2), 0.0, 0.5), Transform3D(Basis(), Vector3(0, -0.012, 0))))
			var straw := CylinderMesh.new()
			straw.top_radius = 0.0035
			straw.bottom_radius = 0.0035
			straw.height = 0.06
			_extra.append(_mesh(straw, _mat(Color(0.95, 0.95, 0.95), 0.0, 0.3), Transform3D(Basis(Vector3(0, 0, 1), 0.25), Vector3(0.018, 0.07, 0))))
			mouth.position = Vector3(0.026, 0.1, 0)
	_body_rest = _body.transform
	add_child(mouth)
	set_bites(_bites)
