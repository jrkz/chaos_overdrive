extends CanvasLayer
## "LEVEL UP!" screen: pauses the game and offers 3 upgrade cards.
## Pick with the mouse or keys 1 / 2 / 3. Several level-ups in a row show one after another.

@export var progression_path: NodePath
@export var player_path: NodePath

## Ignore input for a moment after opening, so a click meant for the game can't pick by accident.
const INPUT_DELAY_MS := 350

var _progression: Progression
var _player: Player
var _root: Control
var _title: Label
var _cards: HBoxContainer
var _choices: Array[Dictionary] = []
var _opened_at_ms: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_progression = get_node_or_null(progression_path) as Progression
	_player = get_node_or_null(player_path) as Player
	_build()
	if _progression:
		_progression.level_up_ready.connect(_on_level_up_ready)


func _on_level_up_ready() -> void:
	if not _root.visible:
		_open()


func _open() -> void:
	if _player and _player.is_dead:
		return
	_choices = _progression.roll_choices(3)
	if _choices.is_empty():
		_progression.pending_picks = 0  # everything is maxed out
		return

	for child in _cards.get_children():
		child.queue_free()
	for n in _choices.size():
		_cards.add_child(_make_card(n, _choices[n]))

	_title.text = "LEVEL %d!" % _progression.level
	_root.visible = true
	Sfx.play(&"level_up", 1.0, 0.0, 0.0)
	_opened_at_ms = Time.get_ticks_msec()
	get_tree().paused = true


func _pick(index: int) -> void:
	if not _root.visible or index >= _choices.size():
		return
	if Time.get_ticks_msec() - _opened_at_ms < INPUT_DELAY_MS:
		return
	_progression.choose(_choices[index])
	Sfx.play(&"click")
	_root.visible = false
	if _progression.pending_picks > 0:
		_open()
	else:
		get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if not _root.visible:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_1: _pick(0)
			KEY_2: _pick(1)
			KEY_3: _pick(2)


# --- UI construction ---------------------------------------------------------

func _build() -> void:
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.04, 0.03, 0.1, 0.7)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 36)
	_root.add_child(column)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 64)
	_title.add_theme_color_override("font_color", Color(0.45, 0.9, 1.0))
	_title.add_theme_constant_override("outline_size", 14)
	_title.add_theme_color_override("font_outline_color", Color.BLACK)
	column.add_child(_title)

	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 28)
	column.add_child(_cards)

	var hint := Label.new()
	hint.text = "Click a card or press 1 / 2 / 3"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 22)
	hint.add_theme_color_override("font_color", Color(0.75, 0.78, 0.9))
	column.add_child(hint)


func _make_card(index: int, upgrade: Dictionary) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(300, 220)
	card.focus_mode = Control.FOCUS_NONE
	var rank := _progression.rank_of(upgrade.id)
	var level_text := "Level %d" % (rank + 1) if upgrade.get("endless", false) else "Level %d / %d" % [rank + 1, upgrade.max_rank]
	card.text = "%d\n\n%s\n\n%s\n\n%s" % [index + 1, upgrade.title, upgrade.text, level_text]
	card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_theme_font_size_override("font_size", 22)
	card.add_theme_color_override("font_color", Color.WHITE)
	card.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.6))

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.13, 0.12, 0.24)
	normal.set_corner_radius_all(14)
	normal.set_border_width_all(4)
	normal.border_color = Color(0.35, 0.8, 1.0)
	normal.set_content_margin_all(18)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.2, 0.18, 0.36)
	hover.border_color = Color(1.0, 0.85, 0.3)
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", hover)

	card.pressed.connect(_pick.bind(index))
	return card
