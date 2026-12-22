extends RefCounted

const Layout = preload("res://domain/world/layout.gd")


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

    var production := labor - remaining
    var lord := 1 if remaining == 0 else 0
    remaining += lord
    var available := remaining
    var completed: Array = []
    var blocked := -1
    var free := {}
    var roads: Dictionary = {}
    for order in state.orders:
        assigned[order.id] = 0
        if remaining == 0 or blocked != -1:
            continue
        if order.type == "DIG":
            if roads.is_empty():
                free = Layout.free_cells(state.dug, state.buildings, state.orders)
                roads = Layout.roads(state.dug, state.buildings, state.orders)
            if not Layout.adjacent(order.cells[0], roads):
                blocked = order.id
                continue
        var work := mini(remaining, order.work - order.progress)
        assigned[order.id] = work
        remaining -= work
        if order.progress + work == order.work:
            completed.append(order.id)
            if order.type == "DIG":
                Layout.expand_roads(order.cells[0], roads, free)

    var lord_hint := ""
    if lord > 0 and remaining == 0 and not state.lord_used:
        lord_hint = "所有人都去挖矿了，你只好亲自上工。本月仍可推进 1 点工程。"
        if labor == 0:
            lord_hint = "城主亲自上工，本月可推进 1 点工程。"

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
        "lord": lord, "lord_hint": lord_hint, "blocked": blocked,
        "production": production, "available": available, "spent": available - remaining,
        "completed": completed, "assigned": assigned, "population": population,
        "capacity": capacity, "labor": labor, "recruit": recruit, "recruited": recruited
    }
