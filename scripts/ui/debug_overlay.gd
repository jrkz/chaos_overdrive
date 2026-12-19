extends Label
## Small on-screen readout for testing. F3 toggles it.
## Shows frame rate, enemy count, simulation cost, kills and pile height.

const REFRESH_SECONDS := 0.25

@export var enemy_manager_path: NodePath
@export var heap_path: NodePath

var _timer: float = 0.0
var _enemies: EnemyManager
var _heap: HeapField


func _ready() -> void:
	_enemies = get_node_or_null(enemy_manager_path) as EnemyManager
	_heap = get_node_or_null(heap_path) as HeapField


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = REFRESH_SECONDS

	var lines := "FPS %d" % Engine.get_frames_per_second()
	if _enemies:
		lines += "\nEnemies %d  (sim %.1f ms)" % [_enemies.count, _enemies.last_tick_ms]
		lines += "\nKills %d" % _enemies.kills
	if _heap:
		lines += "   Pile %.1f m   Map #%d" % [_heap.highest, _heap.seed_used]
	lines += "\nF4: +100 enemies   F6: skip to boss"
	text = lines


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F3:
		visible = not visible
