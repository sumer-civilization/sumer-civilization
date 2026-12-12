extends RefCounted
## Workforce allocation. Static functions operating on a GameSim (`sim` is typed loosely to
## avoid a cyclic preload).
##
## A share of the population works (soldiers excepted). Workers fill the job slots of operational buildings by
## job priority (3 first, 0 = closed) and then by building id; whoever is left over builds.
## While construction sites exist a small crew is held back from the jobs so building never
## stalls completely.

const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")


## Citizens of working age who are free to work: the working share of the population less
## everyone under arms (soldiers eat but hold no job).
static func total(sim) -> int:
	var workers := int(floor(float(sim.population) * float(sim.balance["workforce"]["share"])))
	return maxi(0, workers - soldiers(sim))


## Citizens serving in the army (0 while the military subsystem keeps no roster).
static func soldiers(sim) -> int:
	var military: Variant = sim.get("military")
	if military == null or not military.has_method(&"soldiers_total"):
		return 0
	return maxi(0, int(military.soldiers_total()))


## Priority (0..3) of a building type: the player's setting, else the data default.
static func priority(sim, type: StringName) -> int:
	if sim.job_priority.has(type):
		return int(sim.job_priority[type])
	return default_priority(sim, type)


static func default_priority(sim, type: StringName) -> int:
	var def: Dictionary = ContentDB.building(type)
	return int(def.get("job_priority", sim.balance["workforce"]["default_priority"]))


static func build_crew(sim, b: BuildingInstance) -> int:
	return maxi(1, int(b.definition().get("build_crew", sim.balance["workforce"]["default_build_crew"])))


## Recomputes b.workers / b.builders for every building plus the sim totals.
## Returns true when any assignment changed.
static func allocate(sim) -> bool:
	var bal: Dictionary = sim.balance["workforce"]
	var workforce := total(sim)
	var buckets: Array = [[], [], [], []]
	var sites: Array = []
	var crew_needed := 0
	var changed := false
	# sim.buildings keeps insertion order, which is ascending id.
	for b: BuildingInstance in sim.buildings.values():
		if b.is_construction_site() and not b.flooded:
			sites.append(b)
			crew_needed += build_crew(sim, b)
		elif b.builders != 0:
			b.builders = 0
			changed = true
		var prio := 0
		if b.is_operational() and b.job_slots() > 0:
			prio = clampi(priority(sim, b.type), 0, 3)
		if prio > 0:
			buckets[prio].append(b)
		elif b.workers != 0:
			b.workers = 0
			changed = true

	var reserve := 0
	if crew_needed > 0:
		reserve = maxi(int(bal["min_builders"]), int(floor(float(workforce) * float(bal["builder_reserve_share"]))))
		reserve = mini(reserve, mini(crew_needed, workforce))
	var pool := workforce - reserve
	var assigned := 0
	for prio in [3, 2, 1]:
		for b: BuildingInstance in buckets[prio]:
			var n := mini(b.job_slots(), pool)
			pool -= n
			assigned += n
			if b.workers != n:
				b.workers = n
				changed = true

	var builders_left := mini(crew_needed, reserve + pool)
	var builders := builders_left
	for b: BuildingInstance in sites:
		var n := mini(build_crew(sim, b), builders_left)
		builders_left -= n
		if b.builders != n:
			b.builders = n
			changed = true

	if sim.workers_assigned != assigned or sim.builders_active != builders:
		changed = true
	sim.workers_assigned = assigned
	sim.builders_active = builders
	return changed
