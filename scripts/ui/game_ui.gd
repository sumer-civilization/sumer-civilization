extends CanvasLayer
## HUD, build dock, tooltips and tool input. PLACEHOLDER: a single status label.

var world
var _label: Label


## `world` is the WorldRoot node (scripts/world/world_root.gd).
func setup(p_world) -> void:
	world = p_world
	_label = Label.new()
	_label.position = Vector2(12, 8)
	add_child(_label)


func _process(_delta: float) -> void:
	if world == null or world.sim == null:
		return
	var sim = world.sim
	_label.text = "Year %d  Day %d  Act %d   Barley %d  Mudbrick %d   Pop %d   %s" % [
		sim.year(), sim.day_of_year() + 1, sim.act(), sim.resource(&"barley"), sim.resource(&"mudbrick"),
		sim.population, "PAUSED" if SimClock.paused else "%dx" % SimClock.speed,
	]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"sim_pause"):
		SimClock.toggle_paused()
