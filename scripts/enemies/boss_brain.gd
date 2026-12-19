class_name BossBrain
extends Node3D
## The Scrap King's special moves. The boss itself is a normal entry in EnemyManager
## (just huge); this node adds what makes it a boss:
##   STOMP:  a red ring warns you for a second, then everything inside gets hit, and any
##           scrap walls in the ring are smashed flat. Your fortress won't save you here.
##   SUMMON: every few seconds it calls a ring of Scraplings around itself.

@export var enemies_path: NodePath
@export var player_path: NodePath
@export var heap_path: NodePath

@export_group("Stomp")
@export var stomp_interval: float = 5.0
## The boss only starts a stomp when you're this close.
@export var stomp_trigger_range: float = 10.0
@export var stomp_radius: float = 5.0
@export var stomp_warning_seconds: float = 1.0
@export var stomp_damage: float = 30.0
## Scrap inside the stomp is smashed down to this height.
@export var smash_to_height: float = 0.25

@export_group("Summon")
@export var summon_interval: float = 8.0
@export var summon_count: int = 8

var _enemies: EnemyManager
var _player: Player
var _heap: HeapField

var _stomp_timer: float = 2.0
var _summon_timer: float = 4.0
var _warning_left: float = -1.0
var _stomp_center: Vector2

var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_player = get_node_or_null(player_path) as Player
	_heap = get_node_or_null(heap_path) as HeapField
	if _enemies == null or _player == null:
		push_error("BossBrain: enemies_path and player_path must be set.")
		set_physics_process(false)
		return
	_build_ring()


## 0..1 boss health for the HUD, or -1 when there is no boss.
func boss_health_ratio() -> float:
	var boss := _enemies.find_kind(EnemyManager.Kind.BOSS)
	if boss == -1:
		return -1.0
	return clampf(_enemies.health_of(boss) / _enemies.max_health_of(boss), 0.0, 1.0)


func _physics_process(delta: float) -> void:
	var boss := _enemies.find_kind(EnemyManager.Kind.BOSS)
	if boss == -1:
		_ring.visible = false
		_warning_left = -1.0
		return

	var boss_xz := _enemies.position_of(boss)
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)

	# Stomp: warn first, then hit.
	if _warning_left > 0.0:
		_warning_left -= delta
		var t := 1.0 - _warning_left / stomp_warning_seconds
		_ring_mat.albedo_color = Color(1.0, 0.15, 0.1, lerpf(0.25, 0.95, t))
		if _warning_left <= 0.0:
			_stomp_impact(player_xz)
	else:
		_stomp_timer -= delta
		if _stomp_timer <= 0.0 and boss_xz.distance_to(player_xz) < stomp_trigger_range:
			_stomp_timer = stomp_interval
			_begin_stomp(boss_xz)

	_summon_timer -= delta
	if _summon_timer <= 0.0:
		_summon_timer = summon_interval
		_enemies.spawn_near(boss_xz, summon_count, 3.5)
		Sfx.play(&"burp", 0.8, 2.0)  # he burps his minions out


func _begin_stomp(center: Vector2) -> void:
	_stomp_center = center
	_warning_left = stomp_warning_seconds
	var ground := _heap.height_at(center) if _heap else 0.0
	_ring.global_position = Vector3(center.x, ground + 0.15, center.y)
	_ring.scale = Vector3(stomp_radius, 1.0, stomp_radius)
	_ring.visible = true
	Sfx.play(&"stomp_warn", 1.0, 0.0, 0.0)


func _stomp_impact(player_xz: Vector2) -> void:
	_ring.visible = false
	if player_xz.distance_to(_stomp_center) <= stomp_radius:
		_player.take_damage(stomp_damage)
	if _heap:
		_heap.flatten(_stomp_center, stomp_radius, smash_to_height)
	var camera := get_viewport().get_camera_3d()
	if camera and camera.has_method("shake"):
		camera.shake(0.7)
	Sfx.play(&"stomp", 1.0, 2.0)


func _build_ring() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 64
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(1.0, 0.15, 0.1, 0.0)
	torus.material = _ring_mat
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.top_level = true
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
