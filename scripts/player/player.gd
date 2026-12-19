class_name Player
extends Node3D
## The player avatar: top-down movement, health, and a bit of "juice".
## Deliberately not a physics body: we stand on the scrap pile by sampling its height,
## the same way enemies do.

## Sent every time health changes (for the HUD).
signal health_changed(current: float, maximum: float)
## Sent once, when health reaches zero.
signal died

## The scrap pile; the player walks on top of it.
@export var heap_path: NodePath
## Shaken when the player gets hurt.
@export var camera_path: NodePath

@export_group("Movement")
@export var max_speed: float = 8.0
@export var acceleration: float = 60.0
@export var deceleration: float = 45.0
@export var turn_sharpness: float = 14.0
## How much climbing the pile slows you (enemies are slowed more than you).
@export var uphill_penalty: float = 0.7

@export_group("Health")
@export var max_health: float = 100.0
## After a hit you can't be hurt again for this long (seconds).
@export var invulnerable_seconds: float = 0.4

@export_group("Arena")
## Player stays inside this square (half of the side length, in meters).
@export var arena_half_size: float = 29.0

@export_group("Juice")
## How far the body tips forward at full speed (radians).
@export var lean_amount: float = 0.18
## Squash-and-stretch bounce while running.
@export var bob_amount: float = 0.06
@export var bob_frequency: float = 16.0
## How quickly the player rises/sinks to the pile surface underneath.
@export var climb_sharpness: float = 18.0

## Current movement in meters per second. Other systems (camera, weapons) can read it.
var velocity: Vector3 = Vector3.ZERO
var health: float = 0.0
var is_dead: bool = false
## Set by upgrades: 0.9 = take 10% less damage.
var damage_taken_multiplier: float = 1.0
## Set by upgrades: health restored every second.
var regen_per_second: float = 0.0

var _bob_time: float = 0.0
var _invulnerable_left: float = 0.0
var _body_color: Color

@onready var _visual: Node3D = $Visual
@onready var _body_mat: StandardMaterial3D = ($Visual/Body as MeshInstance3D).get_surface_override_material(0)
@onready var _heap: HeapField = get_node_or_null(heap_path) as HeapField
@onready var _camera: Node = get_node_or_null(camera_path)


func _ready() -> void:
	health = max_health
	_body_color = _body_mat.albedo_color
	health_changed.emit(health, max_health)


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_move(delta)
	_face_movement(delta)
	_animate(delta)
	_update_hurt_flash(delta)
	if regen_per_second > 0.0 and health < max_health:
		heal(regen_per_second * delta)


## Called by enemies on contact. Ignored while briefly invulnerable after a hit.
func take_damage(amount: float) -> void:
	if is_dead or _invulnerable_left > 0.0:
		return
	health = maxf(health - amount * damage_taken_multiplier, 0.0)
	_invulnerable_left = invulnerable_seconds
	health_changed.emit(health, max_health)
	Sfx.play(&"hurt")
	if _camera and _camera.has_method("shake"):
		_camera.shake(0.35)
	if health <= 0.0:
		is_dead = true
		died.emit()


func heal(amount: float) -> void:
	if is_dead:
		return
	health = minf(health + amount, max_health)
	health_changed.emit(health, max_health)


## Raises max health and heals by the same amount (used by upgrades).
func add_max_health(amount: float) -> void:
	max_health += amount
	health = minf(health + amount, max_health)
	health_changed.emit(health, max_health)


func _move(delta: float) -> void:
	var input := Input.get_vector(GameInput.MOVE_LEFT, GameInput.MOVE_RIGHT, GameInput.MOVE_UP, GameInput.MOVE_DOWN)
	var wish := Vector3(input.x, 0.0, input.y) * max_speed
	var rate := acceleration if input != Vector2.ZERO else deceleration
	velocity = velocity.move_toward(wish, rate * delta)

	var here := Vector2(position.x, position.z)
	var slope := 1.0
	if _heap:
		slope = _heap.slope_factor(here, Vector2(velocity.x, velocity.z).normalized(), uphill_penalty)

	position += velocity * slope * delta
	position.x = clampf(position.x, -arena_half_size, arena_half_size)
	position.z = clampf(position.z, -arena_half_size, arena_half_size)

	if _heap:
		var ground := _heap.height_at(Vector2(position.x, position.z))
		position.y = lerpf(position.y, ground, 1.0 - exp(-climb_sharpness * delta))


func _face_movement(delta: float) -> void:
	if velocity.length_squared() < 0.01:
		return
	# Godot's "forward" is -Z, so this yaw points the front of the body along velocity.
	var target_yaw := atan2(-velocity.x, -velocity.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-turn_sharpness * delta))


func _animate(delta: float) -> void:
	var speed_ratio := clampf(velocity.length() / max_speed, 0.0, 1.0)
	_visual.rotation.x = -lean_amount * speed_ratio

	_bob_time += delta * bob_frequency * speed_ratio
	var squash := sin(_bob_time) * bob_amount * speed_ratio
	_visual.scale = Vector3(1.0 - squash * 0.5, 1.0 + squash, 1.0 - squash * 0.5)


## Body flashes hot red right after a hit, fading back to orange.
func _update_hurt_flash(delta: float) -> void:
	_invulnerable_left = maxf(_invulnerable_left - delta, 0.0)
	var t := _invulnerable_left / invulnerable_seconds
	_body_mat.albedo_color = _body_color.lerp(Color(1.0, 0.15, 0.2), t)
