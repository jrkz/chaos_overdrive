class_name XpGems
extends Node3D
## XP crystals dropped by dead enemies. Same data-first setup as enemies and projectiles.
## Pile twist: gems ROLL DOWNHILL, so they collect in the valleys between scrap mounds.
## Standing high gives range; standing low gathers XP. That's the trade-off.

@export var enemies_path: NodePath
@export var player_path: NodePath
@export var heap_path: NodePath
@export var progression_path: NodePath

@export var max_gems: int = 800
## Gems inside this radius fly to the player (upgrades can grow it).
@export var pickup_radius: float = 3.0
@export var collect_radius: float = 0.7
@export var magnet_acceleration: float = 60.0
## How strongly slopes pull gems downhill.
@export var roll_acceleration: float = 14.0
@export var friction: float = 3.0

const FLOATS_PER_INSTANCE := 12

var count: int = 0

var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _value := PackedInt32Array()
var _magnetized := PackedByteArray()
var _fresh := PackedByteArray()

var _buffer := PackedFloat32Array()
var _prev_buffer := PackedFloat32Array()
var _multimesh: MultiMesh
var _time: float = 0.0
## Picking gems up quickly in a row raises the pickup sound's pitch (a little "combo" reward).
var _combo_pitch: float = 1.0
var _combo_timer: float = 0.0

var _player: Player
var _heap: HeapField
var _progression: Progression


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player
	_heap = get_node_or_null(heap_path) as HeapField
	_progression = get_node_or_null(progression_path) as Progression
	var enemies := get_node_or_null(enemies_path) as EnemyManager
	if _player == null or _progression == null or enemies == null:
		push_error("XpGems: player_path, progression_path and enemies_path must be set.")
		set_physics_process(false)
		return
	enemies.enemy_killed.connect(_on_enemy_killed)

	_pos.resize(max_gems)
	_vel.resize(max_gems)
	_value.resize(max_gems)
	_magnetized.resize(max_gems)
	_fresh.resize(max_gems)
	_buffer.resize(max_gems * FLOATS_PER_INSTANCE)
	_prev_buffer.resize(max_gems * FLOATS_PER_INSTANCE)

	# A 4-sided sphere with one ring is a low-poly diamond.
	var gem := SphereMesh.new()
	gem.radius = 0.2
	gem.height = 0.5
	gem.radial_segments = 4
	gem.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.85, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.2, 0.7, 1.0)
	mat.emission_energy_multiplier = 1.4
	gem.material = mat

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = gem
	_multimesh.instance_count = max_gems
	_multimesh.visible_instance_count = 0

	var drawer := MultiMeshInstance3D.new()
	drawer.name = "GemDrawer"
	drawer.multimesh = _multimesh
	drawer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawer.custom_aabb = AABB(Vector3(-40, -2, -40), Vector3(80, 20, 80))
	add_child(drawer)


func _on_enemy_killed(where: Vector2, kind: int) -> void:
	var value := 6 if kind == EnemyManager.Kind.ELITE else 1
	if kind == EnemyManager.Kind.BOSS:
		return  # killing the boss wins the run
	if count >= max_gems:
		_value[randi() % count] += value  # full: make an existing gem worth more instead
		return
	var i := count
	_pos[i] = where
	_vel[i] = Vector2.from_angle(randf() * TAU) * 1.5  # small pop outward
	_value[i] = value
	_magnetized[i] = 0
	_fresh[i] = 1
	count += 1


func _play_pickup_sound() -> void:
	Sfx.play(&"gem", _combo_pitch, -5.0, 0.0)
	_combo_pitch = minf(_combo_pitch + 0.04, 2.0)
	_combo_timer = 0.6


func _physics_process(delta: float) -> void:
	_time += delta
	_combo_timer -= delta
	if _combo_timer <= 0.0:
		_combo_pitch = 1.0
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	var radius_sq := pickup_radius * pickup_radius
	var collect_sq := collect_radius * collect_radius

	var i := 0
	while i < count:
		var p := _pos[i]
		var v := _vel[i]
		var to_player := player_xz - p
		var d_sq := to_player.length_squared()

		if d_sq < collect_sq:
			_progression.add_xp(_value[i])
			_play_pickup_sound()
			_remove(i)
			continue

		if _magnetized[i] == 0 and d_sq < radius_sq:
			_magnetized[i] = 1  # once grabbed, it keeps coming even if you walk away

		if _magnetized[i] == 1:
			v += to_player.normalized() * magnet_acceleration * delta
			v = v.limit_length(25.0)
		else:
			if _heap:
				v += _heap.downhill(p) * roll_acceleration * delta
			v -= v * minf(friction * delta, 1.0)

		p += v * delta
		_pos[i] = Vector2(clampf(p.x, -29.5, 29.5), clampf(p.y, -29.5, 29.5))
		_vel[i] = v
		i += 1

	_write_buffer()


func _remove(i: int) -> void:
	var last := count - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_value[i] = _value[last]
		_magnetized[i] = _magnetized[last]
		_fresh[i] = _fresh[last]
		var dst := i * FLOATS_PER_INSTANCE
		var src := last * FLOATS_PER_INSTANCE
		for k in FLOATS_PER_INSTANCE:
			_buffer[dst + k] = _buffer[src + k]
	count -= 1


func _write_buffer() -> void:
	_prev_buffer = _buffer.duplicate()
	var spin := _time * 3.0
	var s := sin(spin)
	var c := cos(spin)
	for i in count:
		var p := _pos[i]
		var ground := _heap.height_at(p) if _heap else 0.0
		var bob := sin(_time * 4.0 + p.x) * 0.08
		var size := 1.0 + minf(float(_value[i] - 1) * 0.15, 1.0)  # bigger gems are worth more
		var o := i * FLOATS_PER_INSTANCE
		_buffer[o + 0] = c * size
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = s * size
		_buffer[o + 3] = p.x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = size
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = ground + 0.35 + bob
		_buffer[o + 8] = -s * size
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = c * size
		_buffer[o + 11] = p.y
		if _fresh[i] == 1:
			_fresh[i] = 0
			for k in FLOATS_PER_INSTANCE:
				_prev_buffer[o + k] = _buffer[o + k]
	_multimesh.visible_instance_count = count
	_multimesh.set_buffer_interpolated(_buffer, _prev_buffer)
