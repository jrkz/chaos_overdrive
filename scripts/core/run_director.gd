class_name RunDirector
extends Node
## Runs the shape of one run: things get tougher every minute, elite waves arrive on a
## schedule, and at the end the Scrap King (boss) shows up. Kill it to win.
##
## Debug: F6 jumps the clock to just before the boss.

## Big center-screen messages for the HUD ("ELITE WAVE", ...).
signal announcement(text: String)
## The boss died: the run is won.
signal run_won

@export var enemies_path: NodePath

@export_group("Pacing")
## When the boss arrives (seconds). 480 = 8 minutes.
@export var boss_time: float = 480.0
@export var first_elite_time: float = 60.0
@export var elite_interval: float = 45.0

@export_group("Difficulty ramp (per minute)")
## Enemy health grows by this fraction every minute (0.35 = +35%/min).
@export var health_growth: float = 0.35
@export var speed_growth: float = 0.04
@export var max_speed_multiplier: float = 1.4
## How many enemies can be alive at once: starts here and grows each minute.
@export var horde_size_start: int = 250
@export var horde_size_growth: int = 45
@export var horde_size_max: int = 600

## Seconds since the run started.
var elapsed: float = 0.0
var boss_spawned: bool = false
var won: bool = false

var _enemies: EnemyManager
var _next_elite_time: float = 0.0
var _boss_warning_given: bool = false


func _ready() -> void:
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	if _enemies == null:
		push_error("RunDirector: enemies_path is not set.")
		set_physics_process(false)
		return
	_enemies.enemy_killed.connect(_on_enemy_killed)
	_next_elite_time = first_elite_time


func _physics_process(delta: float) -> void:
	if won:
		return
	elapsed += delta
	var minutes := elapsed / 60.0

	_enemies.health_multiplier = 1.0 + minutes * health_growth
	_enemies.speed_multiplier = minf(1.0 + minutes * speed_growth, max_speed_multiplier)
	_enemies.max_alive = mini(horde_size_start + int(minutes * horde_size_growth), horde_size_max)

	if not boss_spawned and elapsed >= _next_elite_time:
		var wave_size := 1 + int(minutes / 2.0)
		for n in wave_size:
			_enemies.spawn_special(EnemyManager.Kind.ELITE)
		announcement.emit("ELITE WAVE" if wave_size == 1 else "ELITE WAVE  x%d" % wave_size)
		Sfx.play(&"alert", 1.0, 0.0, 0.0)
		_next_elite_time += elite_interval

	if not _boss_warning_given and elapsed >= boss_time - 60.0:
		_boss_warning_given = true
		announcement.emit("The ground is shaking... 1 minute")
		Sfx.play(&"alert", 0.7, 0.0, 0.0)

	if not boss_spawned and elapsed >= boss_time:
		boss_spawned = true
		_enemies.spawn_special(EnemyManager.Kind.BOSS)
		announcement.emit("THE SCRAP KING AWAKENS")
		Sfx.play(&"boss_roar", 1.0, 3.0, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F6 and not boss_spawned:
		elapsed = maxf(elapsed, boss_time - 5.0)
		_boss_warning_given = true


func _on_enemy_killed(_where: Vector2, kind: int) -> void:
	if kind == EnemyManager.Kind.BOSS and not won:
		won = true
		run_won.emit()
