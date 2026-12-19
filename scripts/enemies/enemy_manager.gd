class_name EnemyManager
extends Node3D
## Simulates and draws EVERY enemy at once: positions live in plain arrays and all
## enemies are drawn by a single MultiMesh. One node per enemy would be far too slow
## in GDScript once we reach hundreds; this way 500+ stays cheap.
##
## Three kinds share the same arrays: normal Scraplings, big ELITES, and the BOSS.
## A kind only changes numbers (size, health, speed, damage, drops), not code paths.
##
## Other systems talk to enemies through: find_nearest(), find_hit(), damage(), blast(),
## spawn_special(), spawn_near(), position_of(), find_kind(), and the `enemy_killed` signal.
##
## Debug: press F4 to add 100 more enemies (for performance testing).

## Fired once per death, with where it died and its kind (the pile and XP listen to this).
signal enemy_killed(where: Vector2, kind: int)
## Same moment, with what the effects need: 3D spot, body color and size (debris listens).
signal enemy_died_fx(where: Vector3, color: Color, size: float)

enum Kind { NORMAL, ELITE, BOSS }

@export var player_path: NodePath
@export var heap_path: NodePath
@export var flow_path: NodePath

@export_group("Spawning")
## Enemies alive right at the start.
@export var start_count: int = 50
## The horde target grows by this many enemies per second.
@export var growth_per_second: float = 6.0
## Normal ceiling for the horde size (F4 can push past it, up to hard_cap).
@export var max_alive: int = 400
## Absolute maximum; arrays are sized for this once, up front.
@export var hard_cap: int = 1200
## Distance from the player where new enemies appear (just off screen).
@export var spawn_radius: float = 22.0
@export var max_spawns_per_second: float = 40.0

@export_group("Combat")
@export var max_health: float = 2.0
## How long an enemy flashes white after being hit (seconds).
@export var hit_flash_seconds: float = 0.08
## Damage to the player when enemies touch them (the player then gets a short safety window).
@export var contact_damage: float = 10.0
## Enemies this far below the player can't reach them: the high ground keeps you safe.
@export var reach_height: float = 0.9

@export_group("Movement")
@export var base_speed: float = 3.2
## Each enemy gets a random speed within ±this fraction, so the horde doesn't move as one block.
@export var speed_variation: float = 0.25
@export var body_radius: float = 0.45
## How hard enemies push away from each other.
@export var separation_strength: float = 6.0
## How much climbing the pile slows enemies (higher than the player's, so climbing is your escape).
@export var uphill_penalty: float = 1.3
## Tallest single step an enemy can climb (meters). Natural piles are gentler than this;
## scrap walls built by weapons are steeper, so enemies must go around them.
@export var max_climb: float = 0.6
## Enemies can't get closer than this to the player's center.
@export var player_radius: float = 0.8
@export var arena_half_size: float = 29.5

@export_group("Elite")
@export var elite_scale: float = 1.7
@export var elite_health: float = 25.0
@export var elite_speed: float = 0.85  # fraction of base speed
@export var elite_contact_damage: float = 15.0

@export_group("Boss")
@export var boss_scale: float = 3.6
@export var boss_health: float = 1500.0
@export var boss_speed: float = 0.65  # fraction of base speed
@export var boss_contact_damage: float = 25.0
## The boss steps over scrap walls that stop everyone else.
@export var boss_max_climb: float = 3.0

@export_group("Look")
@export var hop_height: float = 0.25
@export var hop_frequency: float = 9.0
@export var spawn_pop_seconds: float = 0.3

## Spatial hash: the arena is split into 1 m cells so each enemy only checks nearby enemies.
const CELL_SIZE := 1.0
const GRID_HALF := 32
const GRID_DIM := GRID_HALF * 2
## MultiMesh buffer layout per instance: 12 floats of transform + 4 floats of color.
const FLOATS_PER_INSTANCE := 16

## Number of enemies alive. Enemies 0..count-1 are alive; arrays are packed with no gaps.
var count: int = 0
## Total enemies killed this run.
var kills: int = 0
## How long the last simulation tick took, in milliseconds (shown in the debug overlay).
var last_tick_ms: float = 0.0
## Set by the RunDirector as the run gets harder; applied to enemies as they spawn.
var health_multiplier: float = 1.0
var speed_multiplier: float = 1.0
## How hard enemies hit (the RunDirector raises it over time).
var damage_multiplier: float = 1.0
## When false, the normal horde stops growing (the director uses this during the boss).
var horde_spawning: bool = true

var _pos := PackedVector2Array()       # x/z position on the arena floor
var _facing := PackedVector2Array()    # direction the enemy looks (normalized)
var _speed := PackedFloat32Array()
var _phase := PackedFloat32Array()     # offsets the hop animation per enemy
var _age := PackedFloat32Array()
var _health := PackedFloat32Array()
var _max_hp := PackedFloat32Array()
var _flash := PackedFloat32Array()     # seconds of white hit-flash left
var _ground := PackedFloat32Array()    # smoothed height of the pile under the enemy
var _kind := PackedByteArray()
var _scale := PackedFloat32Array()
var _radius := PackedFloat32Array()
var _tint := PackedColorArray()
var _fresh := PackedByteArray()        # 1 = appeared this tick, has no previous frame yet

var _cell_head := PackedInt32Array()   # first enemy in each cell, or -1
var _cell_next := PackedInt32Array()   # next enemy in the same cell, or -1
var _big := PackedInt32Array()         # elites + boss: too wide for the 3x3 cell checks, so checked directly

var _buffer := PackedFloat32Array()
var _prev_buffer := PackedFloat32Array()
var _multimesh: MultiMesh

var _time: float = 0.0
var _spawn_budget: float = 0.0
var _extra_target: int = 0
var _player: Player
var _heap: HeapField
var _flow: FlowField


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player
	_heap = get_node_or_null(heap_path) as HeapField
	_flow = get_node_or_null(flow_path) as FlowField
	if _player == null:
		push_error("EnemyManager: player_path is not set.")
		set_physics_process(false)
		return

	_pos.resize(hard_cap)
	_facing.resize(hard_cap)
	_speed.resize(hard_cap)
	_phase.resize(hard_cap)
	_age.resize(hard_cap)
	_health.resize(hard_cap)
	_max_hp.resize(hard_cap)
	_flash.resize(hard_cap)
	_ground.resize(hard_cap)
	_kind.resize(hard_cap)
	_scale.resize(hard_cap)
	_radius.resize(hard_cap)
	_tint.resize(hard_cap)
	_fresh.resize(hard_cap)
	_cell_next.resize(hard_cap)
	_cell_head.resize(GRID_DIM * GRID_DIM)
	_cell_head.fill(-1)
	_buffer.resize(hard_cap * FLOATS_PER_INSTANCE)
	_prev_buffer.resize(hard_cap * FLOATS_PER_INSTANCE)

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = _build_enemy_mesh()
	_multimesh.instance_count = hard_cap
	_multimesh.visible_instance_count = 0

	var drawer := MultiMeshInstance3D.new()
	drawer.name = "EnemyDrawer"
	drawer.multimesh = _multimesh
	# Fixed bounds covering the whole arena, so the engine never has to recompute them.
	drawer.custom_aabb = AABB(Vector3(-40, -2, -40), Vector3(80, 20, 80))
	add_child(drawer)

	_spawn_budget = start_count


func _physics_process(delta: float) -> void:
	var started := Time.get_ticks_usec()
	_time += delta
	_remove_dead()
	_spawn(delta)
	_simulate(delta)
	_write_buffer()
	last_tick_ms = (Time.get_ticks_usec() - started) / 1000.0


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F4:
		_extra_target += 100
		_spawn_budget += 100.0


# --- Queries other systems use ------------------------------------------------

func position_of(index: int) -> Vector2:
	return _pos[index]


func health_of(index: int) -> float:
	return _health[index]


func max_health_of(index: int) -> float:
	return _max_hp[index]


## Index of the first living enemy of `kind`, or -1. (Cheap enough for a boss check each tick.)
func find_kind(kind: int) -> int:
	for b in _big:
		if b < count and _kind[b] == kind and _health[b] > 0.0:
			return b
	return -1


## Index of the closest living enemy within max_range, or -1.
func find_nearest(from: Vector2, max_range: float) -> int:
	var best := -1
	var best_sq := max_range * max_range
	for i in count:
		if _health[i] <= 0.0:
			continue
		var d_sq := from.distance_squared_to(_pos[i])
		if d_sq < best_sq:
			best_sq = d_sq
			best = i
	return best


## Index of a living enemy whose body overlaps a circle at `point`, or -1.
## Uses the spatial hash for normal enemies, plus a direct check of the few big ones.
func find_hit(point: Vector2, radius: float) -> int:
	for b in _big:
		if b < count and _health[b] > 0.0:
			var reach_big := radius + _radius[b]
			if point.distance_squared_to(_pos[b]) < reach_big * reach_big:
				return b

	var reach := radius + body_radius
	var reach_sq := reach * reach
	var cx := _cell_coord(point.x)
	var cz := _cell_coord(point.y)
	for oz in range(maxi(cz - 1, 0), mini(cz + 2, GRID_DIM)):
		for ox in range(maxi(cx - 1, 0), mini(cx + 2, GRID_DIM)):
			var j := _cell_head[oz * GRID_DIM + ox]
			while j != -1:
				if j < count and _health[j] > 0.0 and point.distance_squared_to(_pos[j]) < reach_sq:
					return j
				j = _cell_next[j]
	return -1


## Hurts an enemy and shoves it by `push` meters (big ones barely budge).
## It is removed at the start of the next tick.
func damage(index: int, amount: float, push: Vector2) -> void:
	if _health[index] <= 0.0:
		return
	_health[index] -= amount
	_flash[index] = hit_flash_seconds
	_pos[index] = _clamp_to_arena(_pos[index] + push / (_scale[index] * _scale[index]))
	if _health[index] <= 0.0:
		kills += 1
		var size := _scale[index]
		enemy_killed.emit(_pos[index], _kind[index])
		enemy_died_fx.emit(Vector3(_pos[index].x, _ground[index] + 0.4 * size, _pos[index].y), _tint[index], size)
		# Every enemy goes out with a fart; the bigger, the longer.
		match _kind[index]:
			Kind.BOSS: Sfx.play(&"fart_epic", 1.0, 6.0, 0.0)
			Kind.ELITE: Sfx.play(&"fart_long", 1.0, 0.0, 0.15)
			_: Sfx.play(&"fart", 1.0, -4.0, 0.2)


## Shockwave: damages every enemy within `radius` and throws it out to `throw_to` meters away.
## The boss takes the damage but can't be thrown.
func blast(center: Vector2, radius: float, amount: float, throw_to: float) -> void:
	var radius_sq := radius * radius
	for i in count:
		var away := _pos[i] - center
		if away.length_squared() > radius_sq or _health[i] <= 0.0:
			continue
		damage(i, amount, Vector2.ZERO)
		if _kind[i] == Kind.BOSS:
			continue
		var out_dir := away.normalized() if away.length_squared() > 0.0001 else Vector2.from_angle(randf() * TAU)
		_pos[i] = _clamp_to_arena(center + out_dir * throw_to)


## Spawns an elite or the boss at the usual spawn distance from the player.
func spawn_special(kind: int) -> void:
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	var p := player_xz + Vector2.from_angle(randf() * TAU) * spawn_radius
	_spawn_at(p, kind)


## Spawns `amount` normal enemies in a ring around `center` (used by the boss to summon).
func spawn_near(center: Vector2, amount: int, ring_radius: float) -> void:
	for n in amount:
		_spawn_at(center + Vector2.from_angle(TAU * n / amount) * ring_radius, Kind.NORMAL)


# --- Spawning and removal --------------------------------------------------

func _spawn(delta: float) -> void:
	if not horde_spawning:
		return
	var target := mini(start_count + int(growth_per_second * _time), max_alive) + _extra_target
	target = mini(target, hard_cap)
	# Budget refills at a steady rate; bursts (the start wave, F4) are added on top of it.
	if _spawn_budget < max_spawns_per_second:
		_spawn_budget = minf(_spawn_budget + max_spawns_per_second * delta, max_spawns_per_second)

	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	while count < target and _spawn_budget >= 1.0:
		var p := player_xz + Vector2.from_angle(randf() * TAU) * spawn_radius * randf_range(1.0, 1.15)
		_spawn_at(p, Kind.NORMAL)
		_spawn_budget -= 1.0


func _spawn_at(where: Vector2, kind: int) -> void:
	if count >= hard_cap:
		return
	var i := count
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	_pos[i] = _clamp_to_arena(where)
	_facing[i] = (player_xz - _pos[i]).normalized()
	_phase[i] = randf() * TAU
	_age[i] = 0.0
	_flash[i] = 0.0
	_ground[i] = _heap.height_at(_pos[i]) if _heap else 0.0
	_kind[i] = kind
	_fresh[i] = 1
	var variation := 1.0 + randf_range(-speed_variation, speed_variation)

	match kind:
		Kind.ELITE:
			_scale[i] = elite_scale
			_max_hp[i] = elite_health * health_multiplier
			_speed[i] = base_speed * elite_speed * speed_multiplier
			_tint[i] = Color.from_hsv(0.82 + randf_range(-0.03, 0.03), 0.6, 0.85)   # purple
		Kind.BOSS:
			_scale[i] = boss_scale
			_max_hp[i] = boss_health * health_multiplier  # the stronger you got, the tougher he is
			_speed[i] = base_speed * boss_speed
			_tint[i] = Color(0.85, 0.2, 0.15)   # angry red
		_:
			_scale[i] = 1.0
			_max_hp[i] = max_health * health_multiplier
			_speed[i] = base_speed * variation * speed_multiplier
			_tint[i] = Color.from_hsv(0.31 + randf_range(-0.05, 0.05), 0.65, 0.75 + randf() * 0.2)

	_radius[i] = body_radius * _scale[i]
	_health[i] = _max_hp[i]
	count += 1


## Removes dead enemies by moving the last enemy into the gap (keeps arrays packed).
func _remove_dead() -> void:
	var i := 0
	while i < count:
		if _health[i] > 0.0:
			i += 1
			continue
		var last := count - 1
		if i != last:
			_pos[i] = _pos[last]
			_facing[i] = _facing[last]
			_speed[i] = _speed[last]
			_phase[i] = _phase[last]
			_age[i] = _age[last]
			_health[i] = _health[last]
			_max_hp[i] = _max_hp[last]
			_flash[i] = _flash[last]
			_ground[i] = _ground[last]
			_kind[i] = _kind[last]
			_scale[i] = _scale[last]
			_radius[i] = _radius[last]
			_tint[i] = _tint[last]
			_fresh[i] = _fresh[last]
			# Carry its last drawn frame too, so motion smoothing doesn't glitch.
			var dst := i * FLOATS_PER_INSTANCE
			var src := last * FLOATS_PER_INSTANCE
			for k in FLOATS_PER_INSTANCE:
				_buffer[dst + k] = _buffer[src + k]
		count -= 1


# --- Simulation -----------------------------------------------------------

func _simulate(delta: float) -> void:
	_rebuild_grid()

	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	var player_height := _player.global_position.y
	var ground_blend := 1.0 - exp(-15.0 * delta)
	var hit_player_for := 0.0

	for i in count:
		var p := _pos[i]
		var r := _radius[i]
		var to_player := player_xz - p
		var dist := to_player.length()
		var dir := to_player / dist if dist > 0.001 else Vector2.ZERO
		# Follow the route around walls, unless it already agrees with walking straight.
		if _flow and _kind[i] != Kind.BOSS:
			var route := _flow.direction(p)
			if route != Vector2.ZERO and route.dot(dir) < 0.7:
				dir = route

		# Push away from neighbors in the 3x3 cells around this enemy...
		var separation := Vector2.ZERO
		var cx := _cell_coord(p.x)
		var cz := _cell_coord(p.y)
		for oz in range(maxi(cz - 1, 0), mini(cz + 2, GRID_DIM)):
			for ox in range(maxi(cx - 1, 0), mini(cx + 2, GRID_DIM)):
				var j := _cell_head[oz * GRID_DIM + ox]
				while j != -1:
					if j != i:
						separation += _push_apart(p, r, j)
					j = _cell_next[j]
		# ...and from the few big ones, which can reach further than 3x3 cells.
		for b in _big:
			if b != i and b < count:
				separation += _push_apart(p, r, b)

		var slope := _heap.slope_factor(p, dir, uphill_penalty) if _heap else 1.0
		var step := (dir * _speed[i] * slope + separation * separation_strength) * delta
		var climb := boss_max_climb if _kind[i] == Kind.BOSS else max_climb
		p = _climb_limited_move(p, step, climb)

		# Never overlap the player; they crowd around instead.
		var keep_out := player_radius + r
		var from_player := p - player_xz
		var from_player_sq := from_player.length_squared()
		if from_player_sq < keep_out * keep_out and from_player_sq > 0.000001:
			p = player_xz + from_player.normalized() * keep_out
			from_player_sq = keep_out * keep_out

		p = _clamp_to_arena(p)
		_pos[i] = p
		if _heap:
			_ground[i] = lerpf(_ground[i], _heap.height_at(p), ground_blend)

		var touch := keep_out + 0.15
		if from_player_sq < touch * touch and player_height - _ground[i] < reach_height * _scale[i]:
			hit_player_for = maxf(hit_player_for, _contact_damage_of(i))
		if dir != Vector2.ZERO:
			_facing[i] = dir
		_age[i] += delta
		_flash[i] = maxf(_flash[i] - delta, 0.0)

	if hit_player_for > 0.0:
		_player.take_damage(hit_player_for)


func _push_apart(p: Vector2, r: float, j: int) -> Vector2:
	var away := p - _pos[j]
	var min_sep := r + _radius[j]
	var d_sq := away.length_squared()
	if d_sq >= min_sep * min_sep or d_sq < 0.000001:
		return Vector2.ZERO
	var d := sqrt(d_sq)
	# Small enemies get shoved by big ones; big ones barely notice small ones.
	var weight := _radius[j] / r
	return away / d * (min_sep - d) * clampf(weight, 0.1, 3.0)


func _contact_damage_of(i: int) -> float:
	match _kind[i]:
		Kind.ELITE:
			return elite_contact_damage * damage_multiplier
		Kind.BOSS:
			return boss_contact_damage * damage_multiplier
	return contact_damage * damage_multiplier


## Moves by `step`, but refuses to climb a step taller than `climb`.
## If the full move is blocked, slides along the wall on just one axis.
func _climb_limited_move(from: Vector2, step: Vector2, climb: float) -> Vector2:
	if _heap == null:
		return from + step
	var limit := _heap.height_at(from) + climb
	var to := from + step
	if _heap.height_at(to) <= limit:
		return to
	var along_x := from + Vector2(step.x, 0.0)
	if _heap.height_at(along_x) <= limit:
		return along_x
	var along_z := from + Vector2(0.0, step.y)
	if _heap.height_at(along_z) <= limit:
		return along_z
	return from


func _rebuild_grid() -> void:
	_cell_head.fill(-1)
	_big.clear()
	for i in count:
		if _kind[i] != Kind.NORMAL:
			_big.append(i)
			continue  # big ones are checked directly, not through cells
		var p := _pos[i]
		var cell := _cell_coord(p.y) * GRID_DIM + _cell_coord(p.x)
		_cell_next[i] = _cell_head[cell]
		_cell_head[cell] = i


func _cell_coord(world: float) -> int:
	return clampi(int(floor(world / CELL_SIZE)) + GRID_HALF, 0, GRID_DIM - 1)


func _clamp_to_arena(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, -arena_half_size, arena_half_size), clampf(p.y, -arena_half_size, arena_half_size))


# --- Drawing --------------------------------------------------------------

## Packs every enemy's transform + color into one float array and hands it to the GPU.
## We also pass last tick's array so Godot can smooth motion on high-refresh monitors.
func _write_buffer() -> void:
	_prev_buffer = _buffer.duplicate()

	for i in count:
		var face := _facing[i]
		# Yaw that turns the enemy's front (-Z) toward `face`, without calling atan2.
		var s := -face.x
		var c := -face.y

		var size := _scale[i]
		var hop := absf(sin(_time * hop_frequency * (_speed[i] / base_speed) / sqrt(size) + _phase[i]))
		var pop := minf(_age[i] / spawn_pop_seconds, 1.0)
		pop = pop * pop * (3.0 - 2.0 * pop)
		var sx := (1.05 - hop * 0.1) * pop * size
		var sy := (0.9 + hop * 0.2) * pop * size

		var p := _pos[i]
		var ground := _ground[i]
		var tint := _tint[i].lerp(Color.WHITE, _flash[i] / hit_flash_seconds) if _flash[i] > 0.0 else _tint[i]
		var o := i * FLOATS_PER_INSTANCE
		_buffer[o + 0] = c * sx
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = s * sx
		_buffer[o + 3] = p.x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = sy
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = ground + hop * hop_height * size
		_buffer[o + 8] = -s * sx
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = c * sx
		_buffer[o + 11] = p.y
		_buffer[o + 12] = tint.r
		_buffer[o + 13] = tint.g
		_buffer[o + 14] = tint.b
		_buffer[o + 15] = tint.a

		# Freshly spawned enemies have no "previous" frame; copy current so they don't streak in.
		if _fresh[i] == 1:
			_fresh[i] = 0
			for k in FLOATS_PER_INSTANCE:
				_prev_buffer[o + k] = _buffer[o + k]

	_multimesh.visible_instance_count = count
	_multimesh.set_buffer_interpolated(_buffer, _prev_buffer)


## The "Scrapling": a chunky box with big goofy eyes. Built in code, so no art files needed.
## Surface 0 (body) takes each enemy's own color; the eyes stay white and black.
func _build_enemy_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()

	var body := BoxMesh.new()
	body.size = Vector3(0.8, 0.75, 0.7)
	var body_mat := StandardMaterial3D.new()
	body_mat.vertex_color_use_as_albedo = true
	body_mat.vertex_color_is_srgb = true
	body_mat.roughness = 0.75
	body_mat.rim_enabled = true
	body_mat.rim = 0.4
	_add_surface(mesh, [[body, Vector3(0, 0.38, 0)]], body_mat)

	var eye := BoxMesh.new()
	eye.size = Vector3(0.24, 0.28, 0.06)
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(0.97, 0.97, 0.92)
	_add_surface(mesh, [[eye, Vector3(-0.17, 0.52, -0.36)], [eye, Vector3(0.17, 0.52, -0.36)]], eye_mat)

	var pupil := BoxMesh.new()
	pupil.size = Vector3(0.1, 0.13, 0.04)
	var pupil_mat := StandardMaterial3D.new()
	pupil_mat.albedo_color = Color(0.05, 0.05, 0.08)
	_add_surface(mesh, [[pupil, Vector3(-0.15, 0.5, -0.4)], [pupil, Vector3(0.19, 0.55, -0.4)]], pupil_mat)

	return mesh


func _add_surface(mesh: ArrayMesh, parts: Array, material: Material) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		tool.append_from(part[0], 0, Transform3D(Basis.IDENTITY, part[1]))
	tool.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
