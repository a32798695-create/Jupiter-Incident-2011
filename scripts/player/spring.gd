class_name GPSpring
extends RefCounted
## Damped spring on a Vector3 (semi-implicit Euler, fixed 240 Hz sub-steps so it
## behaves identically at 30, 60 or 120 FPS). Used for recoil, landing dips,
## damage flinches and camera punches.
##   var s := GPSpring.new(180.0, 18.0)
##   s.impulse(Vector3(0.0, 0.0, 0.05))
##   offset = s.step(delta)

const SUBSTEP: float = 1.0 / 240.0

var value: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var target: Vector3 = Vector3.ZERO
var stiffness: float = 120.0
var damping: float = 16.0
## Limits |value| per axis (0 = unlimited) so stacked impulses never explode.
var limit: float = 0.0


func _init(p_stiffness: float = 120.0, p_damping: float = 16.0, p_limit: float = 0.0) -> void:
	stiffness = p_stiffness
	damping = p_damping
	limit = p_limit


## Adds instantaneous velocity.
func impulse(v: Vector3) -> void:
	velocity += v


## Advances the simulation and returns the current value.
func step(delta: float) -> Vector3:
	var dt := clampf(delta, 0.0, 0.1)
	if dt <= 0.0:
		return value
	var steps := maxi(1, ceili(dt / SUBSTEP))
	var h := dt / float(steps)
	for i in steps:
		var acc := (target - value) * stiffness - velocity * damping
		velocity += acc * h
		value += velocity * h
	if limit > 0.0:
		value = value.clamp(Vector3.ONE * -limit, Vector3.ONE * limit)
	return value


func reset() -> void:
	value = target
	velocity = Vector3.ZERO
