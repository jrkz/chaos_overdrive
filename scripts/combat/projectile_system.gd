class_name ProjectileSystem
extends Node3D
## Moves and draws every projectile, the same data-first way as enemies:
## arrays for state, one MultiMesh for drawing. Weapons just call fire().
## Each projectile can have its own size and color (blaster bolts vs. scrap chunks).

@export var enemies_path: NodePath
## Optional: lets projectiles fly over hills instead of through them.
@export var heap_path: NodePath
@export var max_projectiles: int = 600
## How high above the ground projectiles like to fly (meters).
@export var fly_height: float = 0.6
## Default lifetime (seconds) when a weapon doesn't give one.
@export var lifetime: float = 1.0
## Collision radius of a size-1 projectile (meters); bigger projectiles hit wider.
@export var hit_radius: float = 0.25
## How far a hit shoves the enemy (meters), scaled by projectile size.
@export var knockback: float = 0.3

const FLOATS_PER_INSTANCE := 16  # 12 transform + 4 color
const BOLT_COLOR := Color(1.0, 0.92, 0.45)

var count: int = 0

var _pos := PackedVector2Array()
var _height := PackedFloat32Array()
var _dir := PackedVector2Array()
var _speed := PackedFloat32Array()
var _damage := PackedFloat32Array()
var _life := PackedFloat32Array()
var _pierce := PackedInt32Array()          # enemies it can still pass through
var _hit_cooldown := PackedFloat32Array()  # after piercing, ignore hits briefly so it can't hit the same enemy twice
var _size := PackedFloat32Array()
var _color := PackedColorArray()
var _fresh := PackedByteArray()

var _buffer := PackedFloat32Array()
var _prev_buffer := PackedFloat32Array()
var _multimesh: MultiMesh
var _enemies: EnemyManager
var _heap: HeapField


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_heap = get_node_or_null(heap_path) as HeapField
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
	_size.resize(max_projectiles)
	_color.resize(max_projectiles)
	_fresh.resize(max_projectiles)
	_buffer.resize(max_projectiles * FLOATS_PER_INSTANCE)
	_prev_buffer.resize(max_projectiles * FLOATS_PER_INSTANCE)

	var bolt := BoxMesh.new()
	bolt.size = Vector3(0.14, 0.14, 0.7)
	var bolt_mat := StandardMaterial3D.new()
	bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt_mat.vertex_color_use_as_albedo = true
	bolt_mat.vertex_color_is_srgb = true
	bolt.material = bolt_mat

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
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
## `size` scales its look, hit width and knockback; `life` < 0 uses the default lifetime.
func fire(origin: Vector3, direction: Vector2, speed: float, damage: float, pierce: int = 0,
		size: float = 1.0, color: Color = BOLT_COLOR, life: float = -1.0) -> void:
	if count >= max_projectiles:
		return
	var i := count
	_pos[i] = Vector2(origin.x, origin.z)
	_height[i] = origin.y
	_dir[i] = direction.normalized()
	_speed[i] = speed
	_damage[i] = damage
	_life[i] = life if life > 0.0 else lifetime
	_pierce[i] = pierce
	_hit_cooldown[i] = 0.0
	_size[i] = size
	_color[i] = color
	_fresh[i] = 1
	count += 1


func _physics_process(delta: float) -> void:
	var i := 0
	while i < count:
		var p := _pos[i] + _dir[i] * _speed[i] * delta
		_pos[i] = p
		if _heap:
			# Glide smoothly toward fly_height above the ground, but never dip into a hill.
			var ground := _heap.height_at(p)
			var follow := lerpf(_height[i], ground + fly_height, minf(8.0 * delta, 1.0))
			_height[i] = maxf(follow, ground + 0.3)
		_life[i] -= delta
		_hit_cooldown[i] -= delta

		var hit := _enemies.find_hit(p, hit_radius * _size[i]) if _hit_cooldown[i] <= 0.0 else -1
		if hit != -1:
			_enemies.damage(hit, _damage[i], _dir[i] * knockback * _size[i])
			Sfx.play(&"hit", 1.0 / sqrt(_size[i]), -8.0)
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
		_size[i] = _size[last]
		_color[i] = _color[last]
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
		var w := _size[i]                 # width/height scale
		var l := minf(_size[i], 1.3)      # big chunks are chunky, not long spears
		var col := _color[i]
		var o := i * FLOATS_PER_INSTANCE
		_buffer[o + 0] = c * w
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = s * l
		_buffer[o + 3] = p.x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = w
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = _height[i]
		_buffer[o + 8] = -s * w
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = c * l
		_buffer[o + 11] = p.y
		_buffer[o + 12] = col.r
		_buffer[o + 13] = col.g
		_buffer[o + 14] = col.b
		_buffer[o + 15] = 1.0
		if _fresh[i] == 1:
			_fresh[i] = 0
			for k in FLOATS_PER_INSTANCE:
				_prev_buffer[o + k] = _buffer[o + k]

	_multimesh.visible_instance_count = count
	_multimesh.set_buffer_interpolated(_buffer, _prev_buffer)
