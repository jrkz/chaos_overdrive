extends CanvasLayer
## Run HUD: health bar (bottom), run timer (top), and the game-over screen.
## Built in code so it is easy to read and tweak in one place.
## Keeps running while the game is paused, so the restart key works on the game-over screen.

@export var player_path: NodePath
@export var enemies_path: NodePath
@export var progression_path: NodePath

var _player: Player
var _enemies: EnemyManager
var _progression: Progression
var _xp_bar: ProgressBar
var _level_label: Label
var _elapsed: float = 0.0
var _game_over: bool = false

var _health_bar: ProgressBar
var _timer_label: Label
var _game_over_screen: Control
var _stats_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = get_node_or_null(player_path) as Player
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_progression = get_node_or_null(progression_path) as Progression
	_build_health_bar()
	_build_xp_bar()
	_build_timer()
	_build_game_over_screen()

	if _progression:
		_progression.xp_changed.connect(_on_xp_changed)
		_on_xp_changed(_progression.xp, _progression.xp_needed(), _progression.level)

	if _player:
		_player.health_changed.connect(_on_health_changed)
		_player.died.connect(_on_player_died)
		_on_health_changed(_player.health, _player.max_health)


func _process(delta: float) -> void:
	if _game_over:
		return
	_elapsed += delta
	_timer_label.text = _format_time(_elapsed)


func _unhandled_input(event: InputEvent) -> void:
	if not _game_over:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode in [KEY_R, KEY_SPACE, KEY_ENTER]:
		get_tree().paused = false
		get_tree().reload_current_scene()


func _on_health_changed(current: float, maximum: float) -> void:
	_health_bar.max_value = maximum
	_health_bar.value = current


func _on_xp_changed(xp: int, needed: int, level: int) -> void:
	_xp_bar.max_value = needed
	_xp_bar.value = xp
	_level_label.text = "LV %d" % level


func _on_player_died() -> void:
	_game_over = true
	var kills := _enemies.kills if _enemies else 0
	_stats_label.text = "Survived %s   ·   %d scrapped" % [_format_time(_elapsed), kills]
	_game_over_screen.visible = true
	get_tree().paused = true


func _format_time(seconds: float) -> String:
	var total := int(seconds)
	return "%02d:%02d" % [total / 60, total % 60]


# --- UI construction ---------------------------------------------------------

func _build_health_bar() -> void:
	_health_bar = ProgressBar.new()
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(420, 22)
	_health_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_health_bar.offset_left = -210
	_health_bar.offset_right = 210
	_health_bar.offset_top = -52
	_health_bar.offset_bottom = -30

	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.04, 0.1, 0.85)
	background.set_corner_radius_all(6)
	background.set_border_width_all(3)
	background.border_color = Color(0.0, 0.0, 0.0, 1.0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.3, 0.4)
	fill.set_corner_radius_all(4)
	_health_bar.add_theme_stylebox_override("background", background)
	_health_bar.add_theme_stylebox_override("fill", fill)
	add_child(_health_bar)


func _build_xp_bar() -> void:
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_xp_bar.offset_bottom = 14
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.04, 0.1, 0.85)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.3, 0.85, 1.0)
	_xp_bar.add_theme_stylebox_override("background", background)
	_xp_bar.add_theme_stylebox_override("fill", fill)
	add_child(_xp_bar)

	_level_label = Label.new()
	_level_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_level_label.offset_left = -160
	_level_label.offset_right = -18
	_level_label.offset_top = 18
	_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_level_label.add_theme_font_size_override("font_size", 30)
	_level_label.add_theme_color_override("font_color", Color(0.45, 0.9, 1.0))
	_level_label.add_theme_constant_override("outline_size", 10)
	_level_label.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(_level_label)


func _build_timer() -> void:
	_timer_label = Label.new()
	_timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_timer_label.offset_left = -100
	_timer_label.offset_right = 100
	_timer_label.offset_top = 20
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 34)
	_timer_label.add_theme_constant_override("outline_size", 10)
	_timer_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_timer_label.text = "00:00"
	add_child(_timer_label)


func _build_game_over_screen() -> void:
	_game_over_screen = ColorRect.new()
	(_game_over_screen as ColorRect).color = Color(0.05, 0.02, 0.08, 0.75)
	_game_over_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_game_over_screen.visible = false
	add_child(_game_over_screen)

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 18)
	_game_over_screen.add_child(column)

	column.add_child(_make_label("YOU GOT SCRAPPED", 72, Color(1.0, 0.35, 0.45)))
	_stats_label = _make_label("", 30, Color.WHITE)
	column.add_child(_stats_label)
	column.add_child(_make_label("Press R to go again", 26, Color(0.8, 0.85, 1.0)))


func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 12)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	return label
