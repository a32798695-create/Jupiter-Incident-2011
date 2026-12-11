class_name ShipBlaster
extends Node3D
## «Галилей» plasma blaster visual (docs §4.4): ~0.5 m, barrel along -Z, grip down.
## Children: Muzzle (Marker3D, -Z forward), Grip (Marker3D, hand), EnergyCell (Node3D,
## rest transform = inserted). set_glow(0..1) drives the coils / cell / charge strip,
## set_heat(0..1) the barrel heat sinks, play_muzzle_flash() a short flash + light.
## Glow and heat are per-instance shader parameters, so pickup and viewmodel copies
## never share state. Built by tools/asset_builder/props/build_props.gd.

const FLASH_TIME := 0.075
const FLASH_ENERGY := 3.2
const COIL_LIGHT_ENERGY := 0.45

var _glow := 0.0
var _heat := 0.0
var _flash_t := 0.0
var _rng := RandomNumberGenerator.new()

@onready var _body := get_node_or_null(^"Body") as GeometryInstance3D
@onready var _cell := get_node_or_null(^"EnergyCell/Cell") as GeometryInstance3D
@onready var _flash := get_node_or_null(^"Muzzle/Flash") as GeometryInstance3D
@onready var _flash_light := get_node_or_null(^"Muzzle/FlashLight") as OmniLight3D
@onready var _coil_light := get_node_or_null(^"CoilLight") as OmniLight3D


func _ready() -> void:
	_rng.randomize()
	if _flash:
		_flash.visible = false
	if _flash_light:
		_flash_light.visible = false
	set_glow(_glow)
	set_heat(_heat)
	set_process(false)


func set_glow(intensity: float) -> void:
	_glow = clampf(intensity, 0.0, 1.0)
	if _body:
		_body.set_instance_shader_parameter(&"glow", _glow)
	if _cell:
		_cell.set_instance_shader_parameter(&"glow", _glow)
	if _coil_light:
		_coil_light.light_energy = COIL_LIGHT_ENERGY * _glow
		_coil_light.visible = _glow > 0.03


func set_heat(t: float) -> void:
	_heat = clampf(t, 0.0, 1.0)
	if _body:
		_body.set_instance_shader_parameter(&"heat", _heat)


func get_glow() -> float:
	return _glow


func get_heat() -> float:
	return _heat


func play_muzzle_flash() -> void:
	_flash_t = FLASH_TIME
	if _flash:
		_flash.visible = true
		var s := _rng.randf_range(0.8, 1.2)
		_flash.transform = Transform3D(Basis(Vector3.BACK, _rng.randf() * TAU).scaled(Vector3(s, s, s * _rng.randf_range(0.85, 1.35))), Vector3.ZERO)
	if _flash_light:
		_flash_light.visible = true
		_flash_light.light_energy = FLASH_ENERGY
	set_process(true)


func _process(delta: float) -> void:
	_flash_t -= delta
	var k := clampf(_flash_t / FLASH_TIME, 0.0, 1.0)
	if _flash_light:
		_flash_light.light_energy = FLASH_ENERGY * k * k
	if _flash:
		_flash.scale = _flash.scale.lerp(Vector3.ONE * 0.35, clampf(delta * 18.0, 0.0, 1.0))
	if _flash_t <= 0.0:
		if _flash:
			_flash.visible = false
		if _flash_light:
			_flash_light.visible = false
		set_process(false)
