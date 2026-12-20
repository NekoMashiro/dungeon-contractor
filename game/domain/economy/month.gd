extends RefCounted


# Runs against completed facilities only. The session commits completions afterwards.
static func resolve(state: Dictionary, rules: Dictionary) -> Dictionary:
    var labor := 0
    var population := 0
    var upkeep := 0
    for type in state.roster:
        var unit: Dictionary = rules.monsters[type]
        var count: int = state.roster[type]
        population += int(unit.population) * count
        labor += int(unit.labor) * count
        upkeep += int(unit.maintenance) * count

    var capacity := 0
    var recruit := 0
    var remaining := labor
    var income := 0
    var assigned := {}
    # The session appends buildings by month of completion, then by original ID.
    for building in state.buildings:
        var definition: Dictionary = rules.buildings[building.type]
        capacity += int(definition.capacity)
        recruit += int(definition.recruit)
        var work := mini(remaining, int(definition.labor))
        assigned[building.id] = work
        remaining -= work
        income += int(definition.income) + work * int(definition.yield_per_work)

    var available := remaining
    var completed: Array = []
    for order in state.orders:
        var work := mini(remaining, order.work - order.progress)
        assigned[order.id] = work
        remaining -= work
        if order.progress + work == order.work:
            completed.append(order.id)

    # Recruiting uses station capacity, independently of mining and construction labor.
    var recruit_left := recruit
    var recruited: Array = []
    for order in state.recruits:
        var progress := mini(recruit_left, order.work - order.progress)
        assigned[order.id] = progress
        recruit_left -= progress
        if order.progress + progress == order.work:
            recruited.append(order.id)

    return {
        "year": state.year, "month": state.month, "income": income, "upkeep": upkeep,
        "net": income - upkeep, "balance": state.gold + income - upkeep,
        "production": labor - available, "available": available, "spent": available - remaining,
        "completed": completed, "assigned": assigned, "population": population,
        "capacity": capacity, "labor": labor, "recruit": recruit, "recruited": recruited
    }
