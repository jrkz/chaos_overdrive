class_name Upgrades
extends RefCounted
## Every upgrade the level-up screen can offer, in one list.
## To add one: copy an entry, give it a new id, write what it does in `apply`.
##   id        unique name (used to count how many times it was taken)
##   title     big text on the card
##   text      one line explaining the effect
##   max_rank  how many times it can be taken in one run
##   apply     the code that changes the game when picked
##   requires  (optional) id of an upgrade you must own first, e.g. a weapon
##   endless   (optional) true = no limit; only offered when the normal ones run out


static func build(player: Player, blaster: AutoBlaster, gems: XpGems,
		cannon: ScrapCannon, slam: ShovelSlam, progression: Progression) -> Array[Dictionary]:
	return [
		# --- New weapons (level 1 unlocks, later levels improve) ----------------
		{
			id = &"scrap_cannon", title = "Scrap Cannon", max_rank = 3,
			text = "WEAPON: scoops scrap from the pile near you and fires it as huge piercing chunks.",
			apply = cannon.level_up,
		},
		{
			id = &"shovel_slam", title = "Shovel Slam", max_rank = 3,
			text = "WEAPON: shockwave throws enemies back and sweeps scrap into a wall around you.",
			apply = slam.level_up,
		},
		# --- Blaster -----------------------------------------------------------
		{
			id = &"rapid_rivets", title = "Rapid Rivets", max_rank = 5,
			text = "Blaster fires 15% faster.",
			apply = func(): blaster.fire_interval *= 0.85,
		},
		{
			id = &"heavy_bolts", title = "Heavy Bolts", max_rank = 5,
			text = "Bolts deal +50% damage.",
			apply = func(): blaster.damage *= 1.5,
		},
		{
			id = &"double_tap", title = "Double Tap", max_rank = 4,
			text = "+1 bolt per shot, fanned out.",
			apply = func(): blaster.bolts_per_shot += 1,
		},
		{
			id = &"punch_through", title = "Punch Through", max_rank = 3,
			text = "Bolts pierce 1 more enemy.",
			apply = func(): blaster.pierce += 1,
		},
		{
			id = &"long_barrel", title = "Long Barrel", max_rank = 3,
			text = "+3 m range, faster bolts.",
			apply = _long_barrel.bind(blaster),
		},
		# --- Body --------------------------------------------------------------
		{
			id = &"turbo_legs", title = "Turbo Legs", max_rank = 4,
			text = "Move 10% faster.",
			apply = func(): player.max_speed *= 1.1,
		},
		{
			id = &"scrap_plating", title = "Scrap Plating", max_rank = 5,
			text = "+25 max health, and heal 25.",
			apply = func(): player.add_max_health(25.0),
		},
		{
			id = &"magnet_coil", title = "Magnet Coil", max_rank = 4,
			text = "Grab XP from 40% farther away.",
			apply = func(): gems.pickup_radius *= 1.4,
		},
		# --- Pile --------------------------------------------------------------
		{
			id = &"mountain_goat", title = "Mountain Goat", max_rank = 2,
			text = "Climbing the pile barely slows you.",
			apply = func(): player.uphill_penalty *= 0.4,
		},
		{
			id = &"king_of_the_hill", title = "King of the Hill", max_rank = 3,
			text = "High ground gives +60% more range.",
			apply = _king_of_the_hill.bind(blaster),
		},
		# --- Scrap Cannon (only after you have it) ------------------------------
		{
			id = &"overpressure", title = "Overpressure", max_rank = 4, requires = &"scrap_cannon",
			text = "Scrap Cannon deals +40% damage.",
			apply = func(): cannon.damage_multiplier *= 1.4,
		},
		{
			id = &"auto_loader", title = "Auto Loader", max_rank = 3, requires = &"scrap_cannon",
			text = "Scrap Cannon fires 20% faster.",
			apply = func(): cannon.interval_multiplier *= 0.8,
		},
		{
			id = &"junk_boulders", title = "Junk Boulders", max_rank = 3, requires = &"scrap_cannon",
			text = "Bigger chunks that smash through 3 more enemies.",
			apply = _junk_boulders.bind(cannon),
		},
		# --- Shovel Slam (only after you have it) -------------------------------
		{
			id = &"aftershock", title = "Aftershock", max_rank = 4, requires = &"shovel_slam",
			text = "Shovel Slam deals +50% damage.",
			apply = func(): slam.damage_multiplier *= 1.5,
		},
		{
			id = &"short_fuse", title = "Short Fuse", max_rank = 3, requires = &"shovel_slam",
			text = "Shovel Slam triggers 15% more often.",
			apply = func(): slam.interval_multiplier *= 0.85,
		},
		{
			id = &"wide_swing", title = "Wide Swing", max_rank = 3, requires = &"shovel_slam",
			text = "Shovel Slam hits +0.75 m wider (and builds a bigger fort).",
			apply = func(): slam.radius_bonus += 0.75,
		},
		# --- Survival ----------------------------------------------------------
		{
			id = &"auto_repair", title = "Auto-Repair", max_rank = 5,
			text = "Regenerate 1 health per second.",
			apply = func(): player.regen_per_second += 1.0,
		},
		{
			id = &"scrap_armor", title = "Scrap Armor", max_rank = 4,
			text = "Take 12% less damage.",
			apply = func(): player.damage_taken_multiplier *= 0.88,
		},
		{
			id = &"tasty_crystals", title = "Tasty Crystals", max_rank = 3,
			text = "Each XP crystal you grab heals 0.5 health.",
			apply = func(): progression.heal_per_gem += 0.5,
		},
		{
			id = &"big_brain", title = "Big Brain", max_rank = 3,
			text = "+20% XP from every crystal.",
			apply = func(): progression.xp_multiplier += 0.2,
		},
		# --- Endless: offered only when everything else is maxed ----------------
		{
			id = &"overcharge", title = "Overcharge", max_rank = 0, endless = true,
			text = "ALL weapons deal +10% damage. No limit.",
			apply = _overcharge.bind(blaster, cannon, slam),
		},
		{
			id = &"field_repairs", title = "Field Repairs", max_rank = 0, endless = true,
			text = "+10 max health and heal 40. No limit.",
			apply = _field_repairs.bind(player),
		},
		{
			id = &"hair_trigger", title = "Hair Trigger", max_rank = 0, endless = true,
			text = "Blaster fires 5% faster. No limit.",
			apply = func(): blaster.fire_interval = maxf(blaster.fire_interval * 0.95, 0.02),
		},
	]


static func _junk_boulders(cannon: ScrapCannon) -> void:
	cannon.chunk_size *= 1.25
	cannon.chunk_pierce += 3


static func _overcharge(blaster: AutoBlaster, cannon: ScrapCannon, slam: ShovelSlam) -> void:
	blaster.damage *= 1.1
	cannon.damage_multiplier *= 1.1
	slam.damage_multiplier *= 1.1


static func _field_repairs(player: Player) -> void:
	player.add_max_health(10.0)
	player.heal(30.0)  # add_max_health already healed 10


static func _long_barrel(blaster: AutoBlaster) -> void:
	blaster.max_range += 3.0
	blaster.bolt_speed *= 1.15


static func _king_of_the_hill(blaster: AutoBlaster) -> void:
	blaster.range_per_meter_height *= 1.6
	blaster.max_height_bonus += 4.0
