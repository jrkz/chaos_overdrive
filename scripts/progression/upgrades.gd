class_name Upgrades
extends RefCounted
## Every upgrade the level-up screen can offer, in one list.
## To add one: copy an entry, give it a new id, write what it does in `apply`.
##   id        unique name (used to count how many times it was taken)
##   title     big text on the card
##   text      one line explaining the effect
##   max_rank  how many times it can be taken in one run
##   apply     the code that changes the game when picked


static func build(player: Player, blaster: AutoBlaster, gems: XpGems,
		cannon: ScrapCannon, slam: ShovelSlam) -> Array[Dictionary]:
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
	]


static func _long_barrel(blaster: AutoBlaster) -> void:
	blaster.max_range += 3.0
	blaster.bolt_speed *= 1.15


static func _king_of_the_hill(blaster: AutoBlaster) -> void:
	blaster.range_per_meter_height *= 1.6
	blaster.max_height_bonus += 4.0
