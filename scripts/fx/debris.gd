class_name Debris
extends Node3D
## Death "pop": when an enemy dies it bursts into little cubes of its own color that fly out,
## bounce on the pile and shrink away. Same data-first setup as everything else (one MultiMesh).

@export var enemies_path: NodePath
@export var heap_path: NodePath

@export var max_pieces: int = 1500
## Pieces for a normal enemy; bigger enemies throw more (scaled by size squared).
@export var pieces_per_death: int = 6
@export var gravity: float = 22.0
@export var min_life: float = 0.45
@export var max_life: float = 0.8
@export var piece_size: float = 0.2
## Green fart cloud: a few puffy blocks that drift up instead of falling.
@export var puffs_per_death: int = 3
@export var puff_color: Color = Color(0.82, 0.78, 0.32)  # sickly mustard, so it doesn't look like an enemy

const FLOATS_PER_INSTANCE := 16

var count: int = 0

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _life := PackedFloat32Array()
var _max_life := PackedFloat32Array()
var _size := PackedFloat32Array()
var _grav := PackedFloat32Array()  # per piece: debris falls, fart puffs float up
var _yaw := PackedVector2Array()   # (sin, cos) of a fixed random spin, so pieces don't all line up
var _color := PackedColorArray()
var _fresh := PackedByteArray()

var _buffer := PackedFloat32Array()
var _prev_buffer := PackedFloat32Array()
var _multimesh: MultiMesh
var _heap: HeapField


func _ready() -> void:
	_heap = get_node_or_null(heap_path) as HeapField
	var enemies := get_node_or_null(enemies_path) as EnemyManager
	if enemies == null:
		push_error("Debris: enemies_path is not set.")
		set_physics_process(false)
		return
	enemies.enemy_died_fx.connect(_on_enemy_died)

	_pos.resize(max_pieces)
	_vel.resize(max_pieces)
	_life.resize(max_pieces)
	_max_life.resize(max_pieces)
	_size.resize(max_pieces)
	_grav.resize(max_pieces)
	_yaw.resize(max_pieces)
	_color.resize(max_pieces)
	_fresh.resize(max_pieces)
	_buffer.resize(max_pieces * FLOATS_PER_INSTANCE)
	_prev_buffer.resize(max_pieces * FLOATS_PER_INSTANCE)

	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.8
	cube.material = mat

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = cube
	_multimesh.instance_count = max_pieces
	_multimesh.visible_instance_count = 0

	var drawer := MultiMeshInstance3D.new()
	drawer.name = "DebrisDrawer"
	drawer.multimesh = _multimesh
	drawer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawer.custom_aabb = AABB(Vector3(-40, -2, -40), Vector3(80, 30, 80))
	add_child(drawer)


func _on_enemy_died(where: Vector3, color: Color, size: float) -> void:
	var power := sqrt(size)
	for n in int(pieces_per_death * size * size):
		var out := Vector2.from_angle(randf() * TAU) * randf_range(2.0, 6.0) * power
		_add_piece(where + Vector3(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2), randf_range(-0.2, 0.2)) * size,
			Vector3(out.x, randf_range(4.0, 8.0) * power, out.y), gravity,
			randf_range(min_life, max_life) * power, piece_size * randf_range(0.7, 1.3) * power,
			color * randf_range(0.7, 1.05))
	for n in int(puffs_per_death * size * size):
		var drift := Vector2.from_angle(randf() * TAU) * randf_range(0.3, 1.2) * power
		_add_piece(where + Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.2), randf_range(-0.3, 0.3)) * size,
			Vector3(drift.x, randf_range(0.6, 1.6), drift.y), -0.6,
			randf_range(0.9, 1.4) * power, piece_size * randf_range(1.6, 2.4) * power,
			puff_color * randf_range(0.85, 1.1))


func _add_piece(pos: Vector3, vel: Vector3, grav: float, life: float, piece: float, color: Color) -> void:
	if count >= max_pieces:
		return
	var i := count
	_pos[i] = pos
	_vel[i] = vel
	_grav[i] = grav
	_max_life[i] = life
	_life[i] = life
	_size[i] = piece
	var spin := randf() * TAU
	_yaw[i] = Vector2(sin(spin), cos(spin))
	_color[i] = color
	_fresh[i] = 1
	count += 1


func _physics_process(delta: float) -> void:
	var i := 0
	while i < count:
		_life[i] -= delta
		if _life[i] <= 0.0:
			_remove(i)
			continue
		var v := _vel[i]
		v.y -= _grav[i] * delta
		var p := _pos[i] + v * delta
		var ground := _heap.height_at(Vector2(p.x, p.z)) if _heap else 0.0
		if p.y < ground:
			p.y = ground
			v = Vector3(v.x * 0.55, -v.y * 0.35, v.z * 0.55)  # bounce and lose energy
		_pos[i] = p
		_vel[i] = v
		i += 1
	_write_buffer()


func _remove(i: int) -> void:
	var last := count - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_life[i] = _life[last]
		_max_life[i] = _max_life[last]
		_size[i] = _size[last]
		_grav[i] = _grav[last]
		_yaw[i] = _yaw[last]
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
		# Full size most of its life, then shrinks to nothing at the end.
		var shrink := clampf(_life[i] / (_max_life[i] * 0.4), 0.0, 1.0)
		var w := _size[i] * shrink
		var s := _yaw[i].x * w
		var c := _yaw[i].y * w
		var p := _pos[i]
		var col := _color[i]
		var o := i * FLOATS_PER_INSTANCE
		_buffer[o + 0] = c
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = s
		_buffer[o + 3] = p.x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = w
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = p.y + w * 0.5
		_buffer[o + 8] = -s
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = c
		_buffer[o + 11] = p.z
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
