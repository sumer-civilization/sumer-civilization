extends Node3D
## Sun, sky and weather. PLACEHOLDER: one directional light and a flat ambient colour.


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.shadow_enabled = true
	sun.light_color = Color("#FFE2B0")
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#E9D2A6")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#B7A68A")
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)


## Binds to the simulation so weather can follow acts and events.
func setup(_sim) -> void:
	pass
