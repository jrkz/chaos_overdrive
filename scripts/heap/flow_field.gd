class_name FlowField
extends Node
## Tells enemies which way to walk so they go AROUND scrap walls instead of into them.
##
## How it works: the arena is split into 1 m squares. Starting from the player's square,
## we flood outward step by step (a "breadth-first search"), skipping any step an enemy
## couldn't climb. Each square ends up knowing how many steps it is from the player,
## and an enemy just walks toward a neighboring square with a smaller number.
## If the player is walled in completely, there is no route: enemies walk straight at
## the player and pile up against the wall.

@export var heap_path: NodePath
@export var player_path: NodePath
## Fine pile cells per side of one flow square (pile cells are 0.5 m, so 2 = 1 m squares).
@export var cells_per_square: int = 2
## Biggest rise between neighboring squares that enemies can still climb (meters).
@export var max_climb: float = 1.2
## How often the routes are recalculated (seconds).
@export var refresh_interval: float = 0.2

const UNREACHED := -1
const OFFSETS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

var _heap: HeapField
var _player: Node3D
var _dim: int = 0
var _square_size: float = 1.0
var _half_extent: float = 30.0
var _square_height := PackedFloat32Array()
var _steps := PackedInt32Array()
var _queue := PackedInt32Array()

var _timer: float = 0.0
var _seen_revision: int = -1
var _seen_player_square: int = -1


func _ready() -> void:
	_heap = get_node_or_null(heap_path) as HeapField
	_player = get_node_or_null(player_path) as Node3D
	if _heap == null or _player == null:
		push_error("FlowField: heap_path and player_path must be set.")
		set_physics_process(false)
		return
	_dim = _heap.dim() / cells_per_square
	_square_size = _heap.cell_size * cells_per_square
	_half_extent = _heap.half_extent
	_square_height.resize(_dim * _dim)
	_steps.resize(_dim * _dim)
	_steps.fill(UNREACHED)
	_queue.resize(_dim * _dim)


func _physics_process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = refresh_interval

	var player_square := _square_index(Vector2(_player.global_position.x, _player.global_position.z))
	var pile_changed := _heap.revision != _seen_revision
	if pile_changed:
		_seen_revision = _heap.revision
		_rebuild_square_heights()
	if pile_changed or player_square != _seen_player_square:
		_seen_player_square = player_square
		_flood_from(player_square)


## Direction to walk from `from` along the route. Vector2.ZERO means "no route info here,
## just walk straight at the player" (close by, walled off, or on bare open ground).
func direction(from: Vector2) -> Vector2:
	var sx := clampi(int(floor((from.x + _half_extent) / _square_size)), 0, _dim - 1)
	var sz := clampi(int(floor((from.y + _half_extent) / _square_size)), 0, _dim - 1)
	var here := _steps[sz * _dim + sx]
	if here <= 1:
		return Vector2.ZERO

	var best := Vector2i(-1, -1)
	var best_steps := here
	for n in OFFSETS.size():
		var o := OFFSETS[n]
		var nx := sx + o.x
		var nz := sz + o.y
		if nx < 0 or nz < 0 or nx >= _dim or nz >= _dim:
			continue
		var s := _steps[nz * _dim + nx]
		if s == UNREACHED or s >= best_steps:
			continue
		# Diagonal moves only if both side squares are open too (no cutting wall corners).
		if n >= 4 and (_steps[sz * _dim + nx] == UNREACHED or _steps[nz * _dim + sx] == UNREACHED):
			continue
		best_steps = s
		best = Vector2i(nx, nz)

	if best.x == -1:
		return Vector2.ZERO
	var target := Vector2(-_half_extent + (best.x + 0.5) * _square_size, -_half_extent + (best.y + 0.5) * _square_size)
	return (target - from).normalized()


func _square_index(point: Vector2) -> int:
	var sx := clampi(int(floor((point.x + _half_extent) / _square_size)), 0, _dim - 1)
	var sz := clampi(int(floor((point.y + _half_extent) / _square_size)), 0, _dim - 1)
	return sz * _dim + sx


## Each square's height = its tallest pile cell (so thin walls aren't averaged away).
func _rebuild_square_heights() -> void:
	var heights := _heap.heights()
	var fine_dim := _heap.dim()
	for sz in _dim:
		for sx in _dim:
			var tallest := 0.0
			var fx := sx * cells_per_square
			var fz := sz * cells_per_square
			for dz in cells_per_square:
				for dx in cells_per_square:
					tallest = maxf(tallest, heights[(fz + dz) * fine_dim + fx + dx])
			_square_height[sz * _dim + sx] = tallest


func _flood_from(start: int) -> void:
	_steps.fill(UNREACHED)
	_steps[start] = 0
	_queue[0] = start
	var head := 0
	var tail := 1
	while head < tail:
		var current := _queue[head]
		head += 1
		var cx := current % _dim
		var cz := current / _dim
		var next_steps := _steps[current] + 1
		var current_h := _square_height[current]
		for n in 4:
			var o := OFFSETS[n]
			var nx := cx + o.x
			var nz := cz + o.y
			if nx < 0 or nz < 0 or nx >= _dim or nz >= _dim:
				continue
			var neighbor := nz * _dim + nx
			if _steps[neighbor] != UNREACHED:
				continue
			# An enemy would walk from `neighbor` INTO `current`: can it climb that?
			if current_h - _square_height[neighbor] > max_climb:
				continue
			_steps[neighbor] = next_steps
			_queue[tail] = neighbor
			tail += 1
