class_name ScrapCannon
extends Node
## Pile weapon #1, the EATER. Scoops scrap from the pile around you and fires it as big,
## slow, piercing chunks. No scrap nearby = no shot, so it rewards fighting near your mounds
## (and it digs them down while you use it).
## Starts locked (level 0); a level-up card unlocks and improves it.

@export var enemies_path: NodePath
@export var projectiles_path: NodePath
@export var heap_path: NodePath

## 0 = not owned yet. Each level uses the next entry in the tables below.
@export var level: int = 0
@export var fire_interval_by_level: Array[float] = [1.4, 1.0, 0.7]
@export var damage_by_level: Array[float] = [5.0, 7.0, 10.0]

@export var max_range: float = 16.0
@export var chunk_speed: float = 15.0
@export var chunk_size: float = 2.2
@export var chunk_pierce: int = 5
@export var chunk_life: float = 1.4
## Scrap height scooped per shot, from cells within scoop_radius of you.
@export var scrap_per_shot: float = 0.4
@export var scoop_radius: float = 3.5

const CHUNK_COLOR := Color(0.78, 0.52, 0.36)

var _cooldown: float = 0.0
var _enemies: EnemyManager
var _projectiles: ProjectileSystem
var _heap: HeapField
var _shooter: Node3D


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_projectiles = get_node_or_null(projectiles_path) as ProjectileSystem
	_heap = get_node_or_null(heap_path) as HeapField
	_shooter = get_parent() as Node3D
	if _enemies == null or _projectiles == null or _heap == null or _shooter == null:
		push_error("ScrapCannon: needs a Node3D parent plus enemies, projectiles and heap paths.")
		set_physics_process(false)


## Upgrades multiply these on top of the per-level numbers.
var damage_multiplier: float = 1.0
var interval_multiplier: float = 1.0


func level_up() -> void:
	level = mini(level + 1, fire_interval_by_level.size())


func _physics_process(delta: float) -> void:
	if level == 0:
		return
	_cooldown -= delta
	if _cooldown > 0.0:
		return

	var from := Vector2(_shooter.global_position.x, _shooter.global_position.z)
	var target := _enemies.find_nearest(from, max_range)
	if target == -1:
		_cooldown = 0.0
		return

	var scooped := _heap.take_from_area(from, scoop_radius, scrap_per_shot)
	if scooped < scrap_per_shot * 0.5:
		_cooldown = 0.3  # not enough scrap around; look again shortly
		return

	_cooldown = fire_interval_by_level[level - 1] * interval_multiplier
	var aim := (_enemies.position_of(target) - from).normalized()
	var origin := _shooter.global_position + Vector3(0.0, 0.8, 0.0)
	var damage := damage_by_level[level - 1] * damage_multiplier * (scooped / scrap_per_shot)
	_projectiles.fire(origin, aim, chunk_speed, damage, chunk_pierce, chunk_size, CHUNK_COLOR, chunk_life)
	Sfx.play(&"cannon")
