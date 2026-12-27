extends RefCounted
## Year warning, annual archive, restore, and campaign ending. Combat stays independent.

const Combat = preload("res://domain/combat/battle.gd")
const Blueprints = preload("res://domain/world/blueprints.gd")
const Gifts = preload("res://domain/campaign/gifts.gd")


static func lock_hero_lineup(state: Dictionary, rules: Dictionary) -> void:
	if state.month < int(rules.globals.WARNING_MONTH) or not state.hero_lineup.is_empty():
		return
	var year := str(state.year)
	if not rules.has("wave_pools"):
		state.hero_lineup = Combat.lineup_for({"year": state.year}, rules).duplicate(true)
		return
	var pool: Array = rules.wave_pools.get(year, [])
	if pool.is_empty():
		return
	# Isolate invasion draws from map generation, player actions and other years.
	var rng := RandomNumberGenerator.new()
	rng.seed = ("invasion:%s:%d:%d" % [rules.get("version", ""), state.seed, state.year]).hash()
	state.hero_lineup = pool[rng.randi_range(0, pool.size() - 1)].duplicate(true)


static func archive_year(state: Dictionary, rules: Dictionary, outcome: Dictionary) -> void:
	var totals := {"income": 0, "upkeep": 0, "build": 0, "recruit": 0, "cancel": 0, "cancel_recruit": 0, "demolish": 0}
	for entry in state.ledger:
		if entry.year == state.year:
			totals[entry.kind] = totals.get(entry.kind, 0) + entry.amount
	state.ending = "defeat"
	if outcome.won:
		state.ending = "victory" if state.year >= int(rules.globals.WIN_YEARS) else "continue"
	state.history.append({
		"year": state.year, "won": outcome.won, "gold": state.gold,
		"totals": totals, "remaining": outcome.remaining, "workers": state.units.size(),
		"hero_lineup": outcome.hero_lineup.duplicate(true),
	})


static func begin_next_year(state: Dictionary, rules: Dictionary) -> void:
	# Damage belongs only to the combat snapshots. The roster stays intact.
	state.year += 1
	state.month = 1
	state.hero_lineup = {}
	lock_hero_lineup(state, rules)
	state.phase = "manage"
	state.result = {}
	state.ending = ""
	state.last = {}
	if rules.has("relics"):
		Gifts.apply_loan_repayment(state, rules)
	if rules.has("blueprints"):
		Blueprints.open_year_offer(state, rules)


static func after_settlement(state: Dictionary, rules: Dictionary) -> void:
	if state.month == int(rules.globals.MONTHS_YEAR):
		state.phase = "prepare"
	else:
		state.month += 1
		lock_hero_lineup(state, rules)
