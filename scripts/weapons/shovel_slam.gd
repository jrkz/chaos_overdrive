class_name ShovelSlam
extends Node3D
## Pile weapon #2, the SHAPER. Every few seconds: a shockwave hurts nearby enemies and throws
## them back, then sweeps the scrap around you into a steep ring WALL. Enemies can't climb
## the wall, so they have to go around it (or pile up against it); you can hop over it.
## Starts locked (level 0); a level-up card unlocks and improves it.

@export var enemies_path: NodePath
@export var heap_path: NodePath

## 0 = not owned yet. Each level uses the next entry in the tables below.
@export var level: int = 0
@export var interval_by_level: Array[float] = [4.0, 3.2, 2.5]
@export var blast_radius_by_level: Array[float] = [3.0, 3.5, 4.0]
@export var damage_by_level: Array[float] = [3.0, 4.0, 6.0]

## The wall is built this far outside the blast radius.
@export var wall_gap: float = 0.6
@export var wall_width: float = 0.8
## Scrap is swept in from up to this far outside the wall.
@export var sweep_reach: float = 4.0
## Share of each swept cell's scrap that goes into the wall.
@export var sweep_fraction: float = 0.6

var _cooldown: float = 1.0
var _enemies: EnemyManager
var _heap: HeapField
var _shooter: Node3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_heap = get_node_or_null(heap_path) as HeapField
	_shooter = get_parent() as Node3D
	if _enemies == null or _heap == null or _shooter == null:
		push_error("ShovelSlam: needs a Node3D parent plus enemies and heap paths.")
		set_physics_process(false)
		return
	_build_ring_effect()


## Upgrades change these on top of the per-level numbers.
var damage_multiplier: float = 1.0
var interval_multiplier: float = 1.0
var radius_bonus: float = 0.0


func level_up() -> void:
	level = mini(level + 1, interval_by_level.size())


func _physics_process(delta: float) -> void:
	if level == 0:
		return
	_cooldown -= delta
	if _cooldown > 0.0:
		return
	_cooldown = interval_by_level[level - 1] * interval_multiplier
	_slam()


func _slam() -> void:
	var center := Vector2(_shooter.global_position.x, _shooter.global_position.z)
	var blast_radius: float = blast_radius_by_level[level - 1] + radius_bonus
	var wall_radius := blast_radius + wall_gap

	_enemies.blast(center, blast_radius, damage_by_level[level - 1] * damage_multiplier, wall_radius + 1.0)
	_heap.build_ring_wall(center, wall_radius, wall_width, wall_radius + sweep_reach, sweep_fraction)

	var camera := get_viewport().get_camera_3d()
	if camera and camera.has_method("shake"):
		camera.shake(0.3)
	_play_ring_effect(blast_radius)
	Sfx.play(&"slam")


# --- Visual: a flash ring that expands to the blast radius and fades ---------

func _build_ring_effect() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.85
	torus.outer_radius = 1.0
	torus.rings = 48
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(1.0, 0.75, 0.3, 0.0)
	torus.material = _ring_mat
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.top_level = true
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _play_ring_effect(radius: float) -> void:
	_ring.global_position = _shooter.global_position + Vector3(0.0, 0.2, 0.0)
	_ring.scale = Vector3.ONE * 0.3
	_ring.visible = true
	_ring_mat.albedo_color.a = 0.9
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_ring, "scale", Vector3(radius, 1.0, radius), 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(_ring_mat, "albedo_color:a", 0.0, 0.35)
	tween.chain().tween_callback(func(): _ring.visible = false)
