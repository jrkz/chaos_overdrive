class_name HeapField
extends Node3D
## THE PILE. The arena floor is a grid of square cells, each with a scrap height.
## Every enemy death drops scrap into the cell where it died. If a cell would get too
## much taller than a neighbor, the scrap slides down to that neighbor instead, so
## piles grow into natural mounds rather than thin towers.
##
## Each cell with scrap is drawn as one column in a single MultiMesh.
## Anyone can ask height_at(x/z) to stand on top of the pile.
##
## Under the scrap is the TERRAIN: random hills made fresh every run (a new noise seed).
## Each cell keeps two numbers: ground height (never changes during a run) and scrap height
## (weapons scoop and build with it). Standing height = ground + scrap.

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

@export_group("Terrain")
## Tallest hills (meters).
@export var terrain_height: float = 3.5
## Smaller = wider, gentler hills. Bigger = more, smaller bumps.
@export var terrain_frequency: float = 0.045
## Steepest allowed rise between neighboring cells, so every slope stays walkable.
@export var max_terrain_step: float = 0.28
## Flat ground around the starting point (meters), so a run never starts on a cliff.
@export var flat_start_radius: float = 6.0
## 0 = a new random map every run. Any other number always makes the same map.
@export var terrain_seed: int = 0
@export var terrain_material: Material

const FLOATS_PER_INSTANCE := 16
const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## Tallest point of the pile so far (for the debug overlay).
var highest: float = 0.0
## Goes up by one every time the pile changes shape (the flow field watches it).
var revision: int = 0

## The seed that made this run's terrain (shown in the debug overlay).
var seed_used: int = 0

var _dim: int = 0
var _height := PackedFloat32Array()    # scrap only
var _ground := PackedFloat32Array()    # terrain only
var _surface := PackedFloat32Array()   # ground + scrap: what everyone stands on
var _active := PackedInt32Array()      # cells that have any scrap, in the order they got it
var _is_active := PackedByteArray()
var _dirty: bool = false
var _redraw_timer: float = 0.0

var _buffer := PackedFloat32Array()
var _multimesh: MultiMesh


func _ready() -> void:
	_dim = int(ceil(half_extent * 2.0 / cell_size))
	_height.resize(_dim * _dim)
	_ground.resize(_dim * _dim)
	_is_active.resize(_dim * _dim)
	_buffer.resize(_dim * _dim * FLOATS_PER_INSTANCE)
	_generate_terrain()
	_surface = _ground.duplicate()
	_build_terrain_mesh()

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
	drawer.custom_aabb = AABB(Vector3(-half_extent, -1, -half_extent), Vector3(half_extent * 2, terrain_height + max_height + 2, half_extent * 2))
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


## Standing height at a world x/z point: terrain plus any scrap on it.
func height_at(point: Vector2) -> float:
	var cx := int(floor((point.x + half_extent) / cell_size))
	var cz := int(floor((point.y + half_extent) / cell_size))
	if cx < 0 or cz < 0 or cx >= _dim or cz >= _dim:
		return 0.0
	return _surface[cz * _dim + cx]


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
		var here := _surface[cell.y * _dim + cell.x] + amount
		var lowest := cell
		var lowest_h := here
		var start := randi() % 4  # random order so slides don't all favor one direction
		for n in 4:
			var next := cell + NEIGHBORS[(start + n) % 4]
			if next.x < 0 or next.y < 0 or next.x >= _dim or next.y >= _dim:
				continue
			var h := _surface[next.y * _dim + next.x]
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


## Standing-height grid, terrain + scrap (row-major, dim() x dim()). Read-only use, please.
func heights() -> PackedFloat32Array:
	return _surface


## Sets a cell's SCRAP height (terrain stays as it is).
func _set_height(index: int, value: float) -> void:
	_height[index] = clampf(value, 0.0, max_height)
	_surface[index] = _ground[index] + _height[index]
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
		# Column runs from a bit below the ground (so it never floats on a slope) up to the scrap top.
		var bottom := _ground[index] - 0.3
		var top := _ground[index] + h
		var o := k * FLOATS_PER_INSTANCE
		_buffer[o + 0] = cell_size
		_buffer[o + 1] = 0.0
		_buffer[o + 2] = 0.0
		_buffer[o + 3] = x
		_buffer[o + 4] = 0.0
		_buffer[o + 5] = top - bottom
		_buffer[o + 6] = 0.0
		_buffer[o + 7] = (top + bottom) * 0.5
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


## Builds this run's hills from smooth random noise.
func _generate_terrain() -> void:
	seed_used = terrain_seed if terrain_seed != 0 else randi_range(1, 999999)
	var noise := FastNoiseLite.new()
	noise.seed = seed_used
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = terrain_frequency
	noise.fractal_octaves = 3

	for index in _dim * _dim:
		var p := _cell_center(index)
		var n := noise.get_noise_2dv(p)  # roughly -0.7..0.7
		# Stretched and clipped: low ground stays flat, hills get flat tops (good places to stand).
		var h := clampf((n + 0.05) * 2.2, 0.0, 1.0) * terrain_height
		# Flat where the run starts, and fading to flat at the arena edge.
		h *= smoothstep(flat_start_radius, flat_start_radius + 6.0, p.length())
		h *= smoothstep(0.0, 3.0, half_extent - maxf(absf(p.x), absf(p.y)))
		_ground[index] = h

	# Shave anything steeper than max_terrain_step so every slope is walkable.
	# A forward sweep then a backward sweep is enough to cap every neighbor-to-neighbor rise.
	for z in _dim:
		for x in _dim:
			var i := z * _dim + x
			if x > 0: _ground[i] = minf(_ground[i], _ground[i - 1] + max_terrain_step)
			if z > 0: _ground[i] = minf(_ground[i], _ground[i - _dim] + max_terrain_step)
	for z in range(_dim - 1, -1, -1):
		for x in range(_dim - 1, -1, -1):
			var i := z * _dim + x
			if x < _dim - 1: _ground[i] = minf(_ground[i], _ground[i + 1] + max_terrain_step)
			if z < _dim - 1: _ground[i] = minf(_ground[i], _ground[i + _dim] + max_terrain_step)


## One smooth mesh for the ground. Corner heights are the average of the cells around them.
func _build_terrain_mesh() -> void:
	var corners := _dim + 1
	var corner_h := PackedFloat32Array()
	corner_h.resize(corners * corners)
	for z in corners:
		for x in corners:
			var total := 0.0
			var n := 0
			for dz in [-1, 0]:
				for dx in [-1, 0]:
					var cx: int = x + dx
					var cz: int = z + dz
					if cx >= 0 and cz >= 0 and cx < _dim and cz < _dim:
						total += _ground[cz * _dim + cx]
						n += 1
			corner_h[z * corners + x] = total / n

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in corners:
		for x in corners:
			st.add_vertex(Vector3(-half_extent + x * cell_size, corner_h[z * corners + x], -half_extent + z * cell_size))
	for z in _dim:
		for x in _dim:
			var a := z * corners + x
			var b := a + 1
			var c := a + corners
			var d := c + 1
			st.add_index(a); st.add_index(b); st.add_index(c)
			st.add_index(b); st.add_index(d); st.add_index(c)
	st.generate_normals()

	var ground_mesh := MeshInstance3D.new()
	ground_mesh.name = "Terrain"
	ground_mesh.mesh = st.commit()
	ground_mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if terrain_material:
		ground_mesh.material_override = terrain_material
	add_child(ground_mesh)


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
