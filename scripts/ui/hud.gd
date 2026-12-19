extends CanvasLayer
## Run HUD: health bar (bottom), XP bar + level (top), run timer and boss countdown,
## boss health bar, big announcements, and the end-of-run screen (defeat or victory).
## Built in code so it is easy to read and tweak in one place.
## Keeps running while the game is paused, so the restart key works on the end screen.

@export var player_path: NodePath
@export var enemies_path: NodePath
@export var progression_path: NodePath
@export var director_path: NodePath
@export var boss_path: NodePath

const ANNOUNCE_SECONDS := 2.8

var _player: Player
var _enemies: EnemyManager
var _progression: Progression
var _director: RunDirector
var _boss: BossBrain
var _run_over: bool = false

var _health_bar: ProgressBar
var _xp_bar: ProgressBar
var _level_label: Label
var _timer_label: Label
var _boss_countdown: Label
var _boss_bar: ProgressBar
var _boss_name: Label
var _announce: Label
var _announce_left: float = 0.0
var _end_screen: Control
var _end_title: Label
var _end_stats: Label
## Red full-screen flash when the player gets hurt.
var _hurt_flash: ColorRect
var _last_health: float = -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = get_node_or_null(player_path) as Player
	_enemies = get_node_or_null(enemies_path) as EnemyManager
	_progression = get_node_or_null(progression_path) as Progression
	_director = get_node_or_null(director_path) as RunDirector
	_boss = get_node_or_null(boss_path) as BossBrain

	_hurt_flash = ColorRect.new()
	_hurt_flash.color = Color(1.0, 0.1, 0.15, 0.0)
	_hurt_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hurt_flash)
	_build_health_bar()
	_build_xp_bar()
	_build_timer()
	_build_boss_bar()
	_build_announcement()
	_build_end_screen()

	if _progression:
		_progression.xp_changed.connect(_on_xp_changed)
		_on_xp_changed(_progression.xp, _progression.xp_needed(), _progression.level)
	if _player:
		_player.health_changed.connect(_on_health_changed)
		_player.died.connect(_on_player_died)
		_on_health_changed(_player.health, _player.max_health)
	if _director:
		_director.announcement.connect(_on_announcement)
		_director.run_won.connect(_on_run_won)


func _process(delta: float) -> void:
	_hurt_flash.color.a = maxf(_hurt_flash.color.a - delta * 1.2, 0.0)
	if _run_over:
		return
	var elapsed := _director.elapsed if _director else 0.0
	_timer_label.text = _format_time(elapsed)
	if _director and not _director.boss_spawned:
		_boss_countdown.text = "Scrap King in %s" % _format_time(maxf(_director.boss_time - elapsed, 0.0))
	else:
		_boss_countdown.text = ""

	var boss_ratio := _boss.boss_health_ratio() if _boss else -1.0
	_boss_bar.visible = boss_ratio >= 0.0
	_boss_name.visible = _boss_bar.visible
	if _boss_bar.visible:
		_boss_bar.value = boss_ratio

	if _announce_left > 0.0 and not get_tree().paused:
		_announce_left -= delta
		_announce.modulate.a = clampf(_announce_left / 0.6, 0.0, 1.0)
		_announce.visible = _announce_left > 0.0


func _unhandled_input(event: InputEvent) -> void:
	if not _run_over:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode in [KEY_R, KEY_SPACE, KEY_ENTER]:
		get_tree().paused = false
		get_tree().reload_current_scene()


func _on_health_changed(current: float, maximum: float) -> void:
	_health_bar.max_value = maximum
	_health_bar.value = current
	if _last_health >= 0.0 and current < _last_health:
		_hurt_flash.color.a = 0.28
	_last_health = current


func _on_xp_changed(xp: int, needed: int, level: int) -> void:
	_xp_bar.max_value = needed
	_xp_bar.value = xp
	_level_label.text = "LV %d" % level


func _on_announcement(text: String) -> void:
	_announce.text = text
	_announce.visible = true
	_announce.modulate.a = 1.0
	_announce_left = ANNOUNCE_SECONDS


func _on_player_died() -> void:
	_show_end_screen("YOU GOT SCRAPPED", Color(1.0, 0.35, 0.45))
	Sfx.play(&"defeat", 1.0, 0.0, 0.0)


func _on_run_won() -> void:
	_show_end_screen("SCRAP KING DEFEATED!", Color(1.0, 0.85, 0.3))
	Sfx.play(&"victory", 1.0, 0.0, 0.0)


func _show_end_screen(title: String, color: Color) -> void:
	if _run_over:
		return
	_run_over = true
	var elapsed := _director.elapsed if _director else 0.0
	var kills := _enemies.kills if _enemies else 0
	var level := _progression.level if _progression else 1
	_end_title.text = title
	_end_title.add_theme_color_override("font_color", color)
	_end_stats.text = "Time %s   ·   %d scrapped   ·   Level %d" % [_format_time(elapsed), kills, level]
	_end_screen.visible = true
	get_tree().paused = true


func _format_time(seconds: float) -> String:
	var total := int(seconds)
	return "%02d:%02d" % [total / 60, total % 60]


# --- UI construction ---------------------------------------------------------

func _build_health_bar() -> void:
	_health_bar = _make_bar(Color(1.0, 0.3, 0.4))
	_health_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_health_bar.offset_left = -210
	_health_bar.offset_right = 210
	_health_bar.offset_top = -52
	_health_bar.offset_bottom = -30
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

	_level_label = _make_label("LV 1", 30, Color(0.45, 0.9, 1.0))
	_level_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_level_label.offset_left = -160
	_level_label.offset_right = -18
	_level_label.offset_top = 18
	_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_level_label)


func _build_timer() -> void:
	_timer_label = _make_label("00:00", 34, Color.WHITE)
	_timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_timer_label.offset_left = -150
	_timer_label.offset_right = 150
	_timer_label.offset_top = 20
	add_child(_timer_label)

	_boss_countdown = _make_label("", 18, Color(1.0, 0.6, 0.55))
	_boss_countdown.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_countdown.offset_left = -200
	_boss_countdown.offset_right = 200
	_boss_countdown.offset_top = 64
	add_child(_boss_countdown)


func _build_boss_bar() -> void:
	_boss_name = _make_label("THE SCRAP KING", 24, Color(1.0, 0.45, 0.35))
	_boss_name.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_name.offset_left = -350
	_boss_name.offset_right = 350
	_boss_name.offset_top = 66
	_boss_name.visible = false
	add_child(_boss_name)

	_boss_bar = _make_bar(Color(0.9, 0.2, 0.15))
	_boss_bar.max_value = 1.0
	_boss_bar.step = 0.0
	_boss_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_bar.offset_left = -350
	_boss_bar.offset_right = 350
	_boss_bar.offset_top = 100
	_boss_bar.offset_bottom = 122
	_boss_bar.visible = false
	add_child(_boss_bar)


func _build_announcement() -> void:
	_announce = _make_label("", 54, Color(1.0, 0.8, 0.35))
	_announce.set_anchors_preset(Control.PRESET_CENTER)
	_announce.offset_left = -600
	_announce.offset_right = 600
	_announce.offset_top = -200
	_announce.offset_bottom = -130
	_announce.visible = false
	add_child(_announce)


func _build_end_screen() -> void:
	_end_screen = ColorRect.new()
	(_end_screen as ColorRect).color = Color(0.05, 0.02, 0.08, 0.75)
	_end_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_screen.visible = false
	add_child(_end_screen)

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 18)
	_end_screen.add_child(column)

	_end_title = _make_label("", 72, Color.WHITE)
	column.add_child(_end_title)
	_end_stats = _make_label("", 30, Color.WHITE)
	column.add_child(_end_stats)
	column.add_child(_make_label("Press R to go again", 26, Color(0.8, 0.85, 1.0)))


func _make_bar(fill_color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.04, 0.1, 0.85)
	background.set_corner_radius_all(6)
	background.set_border_width_all(3)
	background.border_color = Color.BLACK
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 12)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	return label
