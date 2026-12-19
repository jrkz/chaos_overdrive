class_name AutoBlaster
extends Node
## First weapon. Put it as a child of the player: it fires bolts at the nearest enemy in range,
## on its own, every `fire_interval` seconds.

@export var enemies_path: NodePath
@export var projectiles_path: NodePath

@export var fire_interval: float = 0.16
@export var damage: float = 1.0
@export var max_range: float = 14.0
## High ground: extra range for every meter the shooter stands above the floor.
@export var range_per_meter_height: float = 2.5
## Cap on the high-ground range bonus (meters).
@export var max_height_bonus: float = 8.0
@export var bolt_speed: float = 26.0
## Small random aim error, so a stream of bolts looks lively instead of laser-straight.
@export var spread_degrees: float = 3.0
## Height above the player's feet where bolts come out.
@export var muzzle_height: float = 0.6
## Bolts per shot; extra bolts fan out evenly around the aim direction.
@export var bolts_per_shot: int = 1
@export var fan_degrees: float = 9.0
## How many enemies each bolt passes through before it stops (0 = stops at first hit).
@export var pierce: int = 0

var _cooldown: float = 0.0
var _enemies: EnemyManager
var _projectiles: ProjectileSystem
var _shooter: Node3D


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_projectiles = get_node_or_null(projectiles_path) as ProjectileSystem
	_shooter = get_parent() as Node3D
	if _enemies == null or _projectiles == null or _shooter == null:
		push_error("AutoBlaster: needs a Node3D parent plus enemies_path and projectiles_path.")
		set_physics_process(false)


## Range right now, including the high-ground bonus.
func current_range() -> float:
	var bonus := minf(maxf(_shooter.global_position.y, 0.0) * range_per_meter_height, max_height_bonus)
	return max_range + bonus


func _physics_process(delta: float) -> void:
	_cooldown -= delta
	if _cooldown > 0.0:
		return

	var from := Vector2(_shooter.global_position.x, _shooter.global_position.z)
	var target := _enemies.find_nearest(from, current_range())
	if target == -1:
		_cooldown = 0.0  # ready to fire the moment something comes into range
		return

	_cooldown += fire_interval
	var aim := (_enemies.position_of(target) - from).normalized()
	aim = aim.rotated(deg_to_rad(randf_range(-spread_degrees, spread_degrees)))
	var origin := _shooter.global_position + Vector3(0.0, muzzle_height, 0.0)
	for n in bolts_per_shot:
		var fan_offset := (n - (bolts_per_shot - 1) * 0.5) * fan_degrees
		_projectiles.fire(origin, aim.rotated(deg_to_rad(fan_offset)), bolt_speed, damage, pierce)
	Sfx.play(&"shoot", 1.0, -4.0)
