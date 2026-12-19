class_name HeapField
extends Node3D
## THE PILE. The arena floor is a grid of square cells, each with a scrap height.
## Every enemy death drops scrap into the cell where it died. If a cell would get too
## much taller than a neighbor, the scrap slides down to that neighbor instead, so
## piles grow into natural mounds rather than thin towers.
##
## Each cell with scrap is drawn as one column in a single MultiMesh.
## Anyone can ask height_at(x/z) to stand on top of the pile.

@export var enemies_path: NodePath

## Width of one cell (meters). Smaller = smoother piles but more columns to draw.
@export var cell_size: float = 0.5
## The grid covers -half_extent..+half_extent on both axes.
@export var half_extent: float = 30.0
## Scrap height one kill adds (meters).
@export var scrap_per_kill: float = 0.22
## Max height difference between neighboring cells before scrap slides down.
@export var max_step: float = 0.45
@export var max_height: float = 8.0
## How often the drawing is refreshed when the pile changed (seconds).
@export var redraw_interval: float = 0.05

const FLOATS_PER_INSTANCE := 16
const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## Tallest point of the pile so far (for the debug overlay).
var highest: float = 0.0
## Goes up by one every time the pile changes shape (the flow field watches it).
var revision: int = 0

var _dim: int = 0
var _height := PackedFloat32Array()
var _active := PackedInt32Array()      # cells that have any scrap, in the order they got it
var _is_active := PackedByteArray()
var _dirty: bool = false
var _redraw_timer: float = 0.0

var _buffer := PackedFloat32Array()
var _multimesh: MultiMesh


func _ready() -> void:
	_dim = int(ceil(half_extent * 2.0 / cell_size))
	_height.resize(_dim * _dim)
	_is_active.resize(_dim * _dim)
	_buffer.resize(_dim * _dim * FLOATS_PER_INSTANCE)

	var column := BoxMesh.new()
	column.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	column.material = mat

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = column
	_multimesh.instance_count = _dim * _dim
	_multimesh.visible_instance_count = 0

	var drawer := MultiMeshInstance3D.new()
	drawer.name = "PileDrawer"
	drawer.multimesh = _multimesh
	drawer.custom_aabb = AABB(Vector3(-half_extent, -1, -half_extent), Vector3(half_extent * 2, max_height + 2, half_extent * 2))
	# The pile doesn't move, so it must not be smoothed between physics ticks.
	drawer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(drawer)

	var enemies := get_node_or_null(enemies_path) as EnemyManager
	if enemies:
		enemies.enemy_killed.connect(_on_enemy_killed)


func _physics_process(delta: float) -> void:
	_redraw_timer -= delta
	if _dirty and _redraw_timer <= 0.0:
		_redraw()
		_dirty = false
		_redraw_timer = redraw_interval


## Height of the pile at a world x/z point (0 = bare floor).
func height_at(point: Vector2) -> float:
	var cx := int(floor((point.x + half_extent) / cell_size))
	var cz := int(floor((point.y + half_extent) / cell_size))
	if cx < 0 or cz < 0 or cx >= _dim or cz >= _dim:
		return 0.0
	return _height[cz * _dim + cx]


## Speed multiplier for moving from `point` along `direction` (normalized):
## below 1 going uphill, above 1 going downhill. `uphill_penalty` = how much each
## meter of rise (over half a meter of travel) slows you down.
func slope_factor(point: Vector2, direction: Vector2, uphill_penalty: float) -> float:
	if direction == Vector2.ZERO:
		return 1.0
	var rise := height_at(point + direction * 0.5) - height_at(point)
	return clampf(1.0 - rise * uphill_penalty, 0.35, 1.3)


## Which way is "downhill" at a point, scaled by how steep it is (zero on flat ground).
func downhill(point: Vector2) -> Vector2:
	var d := cell_size
	var dx := height_at(point - Vector2(d, 0)) - height_at(point + Vector2(d, 0))
	var dz := height_at(point - Vector2(0, d)) - height_at(point + Vector2(0, d))
	return Vector2(dx, dz) / (2.0 * d)


## Drops `amount` meters of scrap at a world x/z point; it slides downhill if too steep.
func deposit(point: Vector2, amount: float) -> void:
	var cell := Vector2i(
		clampi(int(floor((point.x + half_extent) / cell_size)), 0, _dim - 1),
		clampi(int(floor((point.y + half_extent) / cell_size)), 0, _dim - 1))

	# Roll downhill a few cells at most, to the lowest neighbor each time.
	for _step in 12:
		var here := _height[cell.y * _dim + cell.x] + amount
		var lowest := cell
		var lowest_h := here
		var start := randi() % 4  # random order so slides don't all favor one direction
		for n in 4:
			var next := cell + NEIGHBORS[(start + n) % 4]
			if next.x < 0 or next.y < 0 or next.x >= _dim or next.y >= _dim:
				continue
			var h := _height[next.y * _dim + next.x]
			if h < lowest_h:
				lowest_h = h
				lowest = next
		if here - lowest_h > max_step:
			cell = lowest
		else:
			break

	var index := cell.y * _dim + cell.x
	_set_height(index, _height[index] + amount)


## Scoops up to `amount` meters of scrap from the tallest cells within `radius`.
## Returns how much was actually taken (less if the area is nearly bare).
func take_from_area(center: Vector2, radius: float, amount: float) -> float:
	var cells := _cells_in_disc(center, 0.0, radius)
	var taken := 0.0
	# Shave the tallest cells first, a slice at a time.
	while taken < amount:
		var best := -1
		var best_h := 0.05
		for index in cells:
			if _height[index] > best_h:
				best_h = _height[index]
				best = index
		if best == -1:
			break
		var slice := minf(minf(0.2, best_h), amount - taken)
		_set_height(best, best_h - slice)
		taken += slice
	return taken


## Sweeps scrap from inside `gather_radius` into a steep ring wall at `wall_radius`.
## A fraction of each cell's scrap is moved; the ring is NOT smoothed, so it can be a real wall.
## Returns the wall height added.
func build_ring_wall(center: Vector2, wall_radius: float, wall_width: float, gather_radius: float, fraction: float) -> float:
	var inner := wall_radius - wall_width * 0.5
	var outer := wall_radius + wall_width * 0.5
	var collected := 0.0
	for index in _cells_in_disc(center, 0.0, gather_radius):
		var cell_center := _cell_center(index)
		var d := cell_center.distance_to(center)
		if d >= inner and d <= outer:
			continue  # don't scrape the wall itself
		var h := _height[index]
		if h > 0.0:
			collected += h * fraction
			_set_height(index, h * (1.0 - fraction))

	var ring := _cells_in_disc(center, inner, outer)
	if ring.is_empty() or collected <= 0.0:
		return 0.0
	# Scrap is measured per cell, so spreading it over the ring cells keeps the total the same.
	var per_cell := collected / ring.size()
	for index in ring:
		_set_height(index, _height[index] + per_cell)
	return per_cell


## Smashes everything within `radius` down to at most `keep_height` (the boss stomp uses this).
func flatten(center: Vector2, radius: float, keep_height: float) -> void:
	for index in _cells_in_disc(center, 0.0, radius):
		if _height[index] > keep_height:
			_set_height(index, keep_height)


func dim() -> int:
	return _dim


## Raw height grid (row-major, dim() x dim()). Read-only use, please.
func heights() -> PackedFloat32Array:
	return _height


func _set_height(index: int, value: float) -> void:
	_height[index] = clampf(value, 0.0, max_height)
	highest = maxf(highest, _height[index])
	if _is_active[index] == 0 and value > 0.0:
		_is_active[index] = 1
		_active.append(index)
	_dirty = true
	revision += 1


func _cell_center(index: int) -> Vector2:
	return Vector2(-half_extent + (index % _dim + 0.5) * cell_size, -half_extent + (index / _dim + 0.5) * cell_size)


## Indices of cells whose centers are between inner_radius and outer_radius of `center`.
func _cells_in_disc(center: Vector2, inner_radius: float, outer_radius: float) -> PackedInt32Array:
	var result := PackedInt32Array()
	var min_x := clampi(int(floor((center.x - outer_radius + half_extent) / cell_size)), 0, _dim - 1)
	var max_x := clampi(int(floor((center.x + outer_radius + half_extent) / cell_size)), 0, _dim - 1)
	var min_z := clampi(int(floor((center.y - outer_radius + half_extent) / cell_size)), 0, _dim - 1)
	var max_z := clampi(int(floor((center.y + outer_radius + half_extent) / cell_size)), 0, _dim - 1)
	var inner_sq := inner_radius * inner_radius
	var outer_sq := outer_radius * outer_radius
	for cz in range(min_z, max_z + 1):
		for cx in range(min_x, max_x + 1):
			var index := cz * _dim + cx
			var d_sq := _cell_center(index).distance_squared_to(center)
			if d_sq >= inner_sq and d_sq <= outer_sq:
				result.append(index)
	return result


func _on_enemy_killed(where: Vector2, kind: int) -> void:
	match kind:
		EnemyManager.Kind.ELITE:
			for n in 4:
				deposit(where + Vector2.from_angle(randf() * TAU) * 0.6, scrap_per_kill)
		EnemyManager.Kind.BOSS:
			# The boss leaves a whole hill behind.
			for n in 40:
				deposit(where + Vector2.from_angle(randf() * TAU) * randf_range(0.0, 2.5), scrap_per_kill * 2.0)
		_:
			deposit(where, scrap_per_kill)


func _redraw() -> void:
	var k := 0
	for index in _active:
		var h := _height[index]
		if h < 0.02:
			continue  # scraped bare by a weapon; nothing to draw
		var cx := index % _dim
		var cz := index / _dim
		var x := -half_extent + (cx + 0.5) * cell_size
		var z := -half_extent + (cz + 0.5) * cell_size
		var color := _scrap_color(cx, cz, h)
		var o := k * FLOATS_PER_INSTANCE
		_buffer[o + 0] = cell_size
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = 0.0
		_buffer[o + 3] = x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = h
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = h * 0.5
		_buffer[o + 8] = 0.0
		_buffer[o + 9] = 0.0
		_buffer[o + 10] = cell_size
		_buffer[o + 11] = z
		_buffer[o + 12] = color.r
		_buffer[o + 13] = color.g
		_buffer[o + 14] = color.b
		_buffer[o + 15] = 1.0
		k += 1
	_multimesh.buffer = _buffer
	_multimesh.visible_instance_count = k


## Muted, dusty colors on purpose: the pile must never be brighter than enemies or the player.
## Each cell gets a fixed pseudo-random shade (rust, steel, dull teal); higher scrap is lighter.
func _scrap_color(cx: int, cz: int, h: float) -> Color:
	var noise := ((cx * 73856093) ^ (cz * 19349663)) & 0xFFFF
	var pick := noise % 3
	var base: Color
	if pick == 0:
		base = Color(0.48, 0.36, 0.29)   # rust
	elif pick == 1:
		base = Color(0.44, 0.44, 0.47)   # steel
	else:
		base = Color(0.35, 0.42, 0.43)   # oxidized teal
	var shade := 0.8 + float(noise % 17) / 16.0 * 0.15 + minf(h / 4.0, 1.0) * 0.15
	return base * shade
