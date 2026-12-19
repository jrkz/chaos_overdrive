class_name ProjectileSystem
extends Node3D
## Moves and draws every projectile, the same data-first way as enemies:
## arrays for state, one MultiMesh for drawing. Weapons just call fire().

@export var enemies_path: NodePath
@export var max_projectiles: int = 600
@export var lifetime: float = 1.0
## Collision radius of a projectile (meters).
@export var hit_radius: float = 0.25
## How far a hit shoves the enemy (meters).
@export var knockback: float = 0.3

const FLOATS_PER_INSTANCE := 12

var count: int = 0

var _pos := PackedVector2Array()
var _height := PackedFloat32Array()
var _dir := PackedVector2Array()
var _speed := PackedFloat32Array()
var _damage := PackedFloat32Array()
var _life := PackedFloat32Array()
var _pierce := PackedInt32Array()          # enemies it can still pass through
var _hit_cooldown := PackedFloat32Array()  # after piercing, ignore hits briefly so it can't hit the same enemy twice
var _fresh := PackedByteArray()

var _buffer := PackedFloat32Array()
var _prev_buffer := PackedFloat32Array()
var _multimesh: MultiMesh
var _enemies: EnemyManager


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	if _enemies == null:
		push_error("ProjectileSystem: enemies_path is not set.")
		set_physics_process(false)
		return

	_pos.resize(max_projectiles)
	_height.resize(max_projectiles)
	_dir.resize(max_projectiles)
	_speed.resize(max_projectiles)
	_damage.resize(max_projectiles)
	_life.resize(max_projectiles)
	_pierce.resize(max_projectiles)
	_hit_cooldown.resize(max_projectiles)
	_fresh.resize(max_projectiles)
	_buffer.resize(max_projectiles * FLOATS_PER_INSTANCE)
	_prev_buffer.resize(max_projectiles * FLOATS_PER_INSTANCE)

	var bolt := BoxMesh.new()
	bolt.size = Vector3(0.14, 0.14, 0.7)
	var bolt_mat := StandardMaterial3D.new()
	bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt_mat.albedo_color = Color(1.0, 0.92, 0.45)
	bolt.material = bolt_mat

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = bolt
	_multimesh.instance_count = max_projectiles
	_multimesh.visible_instance_count = 0

	var drawer := MultiMeshInstance3D.new()
	drawer.name = "ProjectileDrawer"
	drawer.multimesh = _multimesh
	drawer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawer.custom_aabb = AABB(Vector3(-40, -2, -40), Vector3(80, 20, 80))
	add_child(drawer)


## Launches a projectile from `origin` along the x/z direction `direction`.
func fire(origin: Vector3, direction: Vector2, speed: float, damage: float, pierce: int = 0) -> void:
	if count >= max_projectiles:
		return
	var i := count
	_pos[i] = Vector2(origin.x, origin.z)
	_height[i] = origin.y
	_dir[i] = direction.normalized()
	_speed[i] = speed
	_damage[i] = damage
	_life[i] = lifetime
	_pierce[i] = pierce
	_hit_cooldown[i] = 0.0
	_fresh[i] = 1
	count += 1


func _physics_process(delta: float) -> void:
	var i := 0
	while i < count:
		var p := _pos[i] + _dir[i] * _speed[i] * delta
		_pos[i] = p
		_life[i] -= delta
		_hit_cooldown[i] -= delta

		var hit := _enemies.find_hit(p, hit_radius) if _hit_cooldown[i] <= 0.0 else -1
		if hit != -1:
			_enemies.damage(hit, _damage[i], _dir[i] * knockback)
			if _pierce[i] <= 0:
				_remove(i)
				continue
			_pierce[i] -= 1
			_hit_cooldown[i] = 0.07
		if _life[i] <= 0.0:
			_remove(i)
			continue
		i += 1

	_write_buffer()


func _remove(i: int) -> void:
	var last := count - 1
	if i != last:
		_pos[i] = _pos[last]
		_height[i] = _height[last]
		_dir[i] = _dir[last]
		_speed[i] = _speed[last]
		_damage[i] = _damage[last]
		_life[i] = _life[last]
		_pierce[i] = _pierce[last]
		_hit_cooldown[i] = _hit_cooldown[last]
		_fresh[i] = _fresh[last]
		var dst := i * FLOATS_PER_INSTANCE
		var src := last * FLOATS_PER_INSTANCE
		for k in FLOATS_PER_INSTANCE:
			_buffer[dst + k] = _buffer[src + k]
	count -= 1


func _write_buffer() -> void:
	_prev_buffer = _buffer.duplicate()
	for i in count:
		var d := _dir[i]
		var s := -d.x
		var c := -d.y
		var p := _pos[i]
		var o := i * FLOATS_PER_INSTANCE
		_buffer[o + 0] = c
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = s
		_buffer[o + 3] = p.x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = 1.0
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = _height[i]
		_buffer[o + 8] = -s
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = c
		_buffer[o + 11] = p.y
		if _fresh[i] == 1:
			_fresh[i] = 0
			for k in FLOATS_PER_INSTANCE:
				_prev_buffer[o + k] = _buffer[o + k]

	_multimesh.visible_instance_count = count
	_multimesh.set_buffer_interpolated(_buffer, _prev_buffer)
