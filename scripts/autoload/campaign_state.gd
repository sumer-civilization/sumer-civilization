extends Node
## Autoload "CampaignState": owns the running GameSim and drives it from SimClock.
## Everything gameplay-related lives in `sim` (pure logic, scripts/sim/game_sim.gd);
## this node only wires the clock to it and announces when the campaign is replaced.

const GameSim := preload("res://scripts/sim/game_sim.gd")

## Emitted after `sim` has been replaced (new campaign or loaded save). Views must rebind.
signal campaign_started(sim: GameSim)

var sim: GameSim


func _ready() -> void:
	SimClock.day_elapsed.connect(_on_day_elapsed)


func new_campaign(seed_value: int = 0, deity_id: StringName = &"enki", map_id: StringName = &"bend_of_uruk") -> GameSim:
	var new_sim := GameSim.new()
	new_sim.new_campaign(seed_value, deity_id, map_id)
	_install(new_sim)
	return sim


func load_from_dict(data: Dictionary) -> GameSim:
	var new_sim := GameSim.new()
	new_sim.from_dict(data)
	_install(new_sim)
	return sim


func _install(new_sim: GameSim) -> void:
	sim = new_sim
	SimClock.reset()
	campaign_started.emit(sim)


func _on_day_elapsed() -> void:
	if sim != null and sim.outcome == &"":
		sim.step_day()
