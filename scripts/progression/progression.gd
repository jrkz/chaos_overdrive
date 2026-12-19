class_name Progression
extends Node
## Tracks XP and level for the current run, and owns which upgrades you have.
## Every level gives one upgrade pick; picks queue up if you level several times at once.

## For the XP bar.
signal xp_changed(xp: int, needed: int, level: int)
## Fired when a level-up pick is waiting (the level-up screen listens to this).
signal level_up_ready

@export var player_path: NodePath
@export var blaster_path: NodePath
@export var gems_path: NodePath
@export var cannon_path: NodePath
@export var slam_path: NodePath

@export_group("XP curve")
## XP needed to go from level 1 to 2.
@export var first_level_xp: int = 5
## Each level after that needs this much more than the previous one.
@export var xp_growth_per_level: int = 4

var level: int = 1
var xp: int = 0
## Level-ups not yet spent on an upgrade.
var pending_picks: int = 0

## Set by upgrades: more XP per crystal, and healing per crystal picked up.
var xp_multiplier: float = 1.0
var heal_per_gem: float = 0.0

var _upgrades: Array[Dictionary] = []
var _ranks: Dictionary = {}  # upgrade id -> how many times taken
var _xp_leftover: float = 0.0  # fractions of XP from the multiplier, saved for later
var _player: Player


func _ready() -> void:
	var player := get_node_or_null(player_path) as Player
	var blaster := get_node_or_null(blaster_path) as AutoBlaster
	var gems := get_node_or_null(gems_path) as XpGems
	var cannon := get_node_or_null(cannon_path) as ScrapCannon
	var slam := get_node_or_null(slam_path) as ShovelSlam
	if player == null or blaster == null or gems == null or cannon == null or slam == null:
		push_error("Progression: player, blaster, gems, cannon and slam paths must be set.")
		return
	_player = player
	_upgrades = Upgrades.build(player, blaster, gems, cannon, slam, self)


func xp_needed() -> int:
	return first_level_xp + (level - 1) * xp_growth_per_level


func add_xp(amount: int) -> void:
	if heal_per_gem > 0.0 and _player:
		_player.heal(heal_per_gem)
	var total := amount * xp_multiplier + _xp_leftover
	_xp_leftover = total - floorf(total)
	xp += int(total)
	var gained := 0
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		gained += 1
	xp_changed.emit(xp, xp_needed(), level)
	if gained > 0:
		pending_picks += gained
		level_up_ready.emit()


## Up to `amount` different upgrades you can still take, in random order.
## Upgrades with `requires` only show up once you own that weapon.
## "Endless" upgrades (no max) only fill empty slots, so you never run out of picks.
func roll_choices(amount: int = 3) -> Array[Dictionary]:
	var available: Array[Dictionary] = []
	var endless: Array[Dictionary] = []
	for upgrade in _upgrades:
		if upgrade.has("requires") and rank_of(upgrade.requires) == 0:
			continue
		if upgrade.get("endless", false):
			endless.append(upgrade)
		elif rank_of(upgrade.id) < upgrade.max_rank:
			available.append(upgrade)
	available.shuffle()
	endless.shuffle()
	var picks := available.slice(0, amount)
	for upgrade in endless:
		if picks.size() >= amount:
			break
		picks.append(upgrade)
	return picks


func choose(upgrade: Dictionary) -> void:
	upgrade.apply.call()
	_ranks[upgrade.id] = rank_of(upgrade.id) + 1
	pending_picks = maxi(pending_picks - 1, 0)


func rank_of(id: StringName) -> int:
	return _ranks.get(id, 0)
