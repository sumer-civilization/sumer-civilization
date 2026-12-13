extends Node
## Autoload "DevCapture": development screenshot hook, inert unless launched with user args:
##   godot <scene> -- --shot=/abs/out.png [--frames=40] [--speed=4] [--days=120]
## --frames  frames to render before capturing (default 40)
## --speed   unpause the SimClock at this speed while waiting
## --days    step the simulation this many days instantly before the first frame
## --ruler   let the scripted test ruler (tests/test_economy_town.gd) build a town during --days
## See tools/shot.sh.

var _shot_path := ""
var _frames_left := 40


func _ready() -> void:
	var speed := 0
	var days := 0
	var use_ruler := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			_shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--frames="):
			_frames_left = int(arg.trim_prefix("--frames="))
		elif arg.begins_with("--speed="):
			speed = int(arg.trim_prefix("--speed="))
		elif arg.begins_with("--days="):
			days = int(arg.trim_prefix("--days="))
		elif arg == "--ruler":
			use_ruler = true
	if _shot_path == "":
		set_process(false)
		return
	# Capture runs must not overwrite the player's autosave slot.
	SaveManager.autosave_enabled = false
	await get_tree().process_frame
	var sim = CampaignState.sim
	var ruler = null
	if use_ruler and sim != null:
		ruler = load("res://tests/test_economy_town.gd").new(sim)
	for i in days:
		if sim == null:
			break
		if ruler != null:
			ruler.play_day()
		else:
			sim.step_day()
	if speed > 0:
		SimClock.set_speed(speed)


func _process(_delta: float) -> void:
	_frames_left -= 1
	if _frames_left > 0:
		return
	set_process(false)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(_shot_path)
	if err != OK:
		push_error("DevCapture: could not save %s (error %d)" % [_shot_path, err])
	else:
		print("DevCapture: saved ", _shot_path, " ", image.get_size())
	get_tree().quit(0 if err == OK else 1)
