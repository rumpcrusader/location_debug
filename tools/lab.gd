extends Node
## Location Debug manual lab. Run with ./lab.sh; the session is written to last-run.log.
## Skips the opening, moves Anon to the Horseville spawn, turns the overlay on, prints the
## location/AI readout, and saves a screenshot to user://location_debug_lab.png.

const WORLD_WAIT_MS := 180000
const PONY_WAIT_MS := 45000
const CLOCK_HOUR := 9.5

var game: Node
var _settings: Node
var _old_opening := ""
var _opening_saved := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_settings = get_node_or_null("/root/Settings")
	if _settings != null:
		_old_opening = str(_settings.get_value("world/opening"))
		_opening_saved = true
		_settings.set_value("world/opening", "skip")
	_run.call_deferred()


func _exit_tree() -> void:
	if _opening_saved and is_instance_valid(_settings):
		_settings.set_value("world/opening", _old_opening)


func _run() -> void:
	if not await _wait_for_world():
		return
	await _skip_arrival()
	_pin_clock()
	await _place_at_spawn()
	await _wait_for_ponies()
	_enable_debug()
	await _wait(1.0)
	_report()
	await _capture()
	print("[location-debug-lab] overlay stays on; turn off with console `locdebug false`.")


func _wait_for_world() -> bool:
	var deadline := Time.get_ticks_msec() + WORLD_WAIT_MS
	while Time.get_ticks_msec() < deadline:
		if not is_instance_valid(game):
			var scene := get_tree().current_scene
			if scene != null and scene.get("world_context") != null:
				game = scene
		if is_instance_valid(game):
			var loading: bool = game.get("title_active") == true or game.get_node_or_null("LoadingCover") != null
			if not loading and is_instance_valid(game.get("player")) and is_instance_valid(game.get("world_context")):
				return true
		await get_tree().process_frame
	print("[location-debug-lab] the world did not become ready")
	return false


func _skip_arrival() -> void:
	var arrival: Variant = game.get("arrival")
	if arrival == null or not is_instance_valid(arrival) or not arrival.has_method("stage"):
		return
	var stage := str(arrival.call("stage"))
	if stage not in ["wake", "tutorial", "found"]:
		return
	print("[location-debug-lab] skipping the arrival stage ", stage)
	if arrival.has_method("skip_to_free_home"):
		await arrival.call("skip_to_free_home")
	elif arrival.has_method("end_opening"):
		arrival.call("end_opening")


func _pin_clock() -> void:
	var clock: Node = get_node_or_null("/root/TimeOfDay")
	if clock == null:
		return
	clock.set("hours", CLOCK_HOUR)
	clock.set("paused", true)
	print("[location-debug-lab] clock pinned at 09:30")


func _place_at_spawn() -> void:
	var arrival: Variant = game.get("arrival")
	var spawn: Variant = game.get("spawn")
	if arrival == null or not is_instance_valid(arrival) or not arrival.has_method("place_player"):
		return
	if not spawn is Node3D or not is_instance_valid(spawn):
		return
	arrival.call("place_player", (spawn as Node3D).global_position, Vector3(0.0, 0.0, -1.0))
	await _wait(1.5)


func _wait_for_ponies() -> void:
	var deadline := Time.get_ticks_msec() + PONY_WAIT_MS
	var seen := 0
	while Time.get_ticks_msec() < deadline:
		seen = get_tree().get_nodes_in_group("sim_ponies").size()
		if seen > 0:
			break
		await get_tree().process_frame
	print("[location-debug-lab] loaded ponies: %d" % seen)


func _enable_debug() -> void:
	var entry: Node = get_node_or_null("/root/Mods/location_debug")
	if entry == null or not entry.has_method("command"):
		print("[location-debug-lab] Location Debug entry is not running (is the mod loaded?)")
		return
	print("[location-debug-lab] ", str(entry.call("command", "true")))


func _report() -> void:
	var entry: Node = get_node_or_null("/root/Mods/location_debug")
	if entry == null or not entry.has_method("command"):
		return
	print("[location-debug-lab] ", str(entry.call("command", "")))
	print("[location-debug-lab] ----- dump -----")
	print(str(entry.call("command", "dump")))
	print("[location-debug-lab] ----------------")


func _capture() -> void:
	await _wait(0.5)
	var image := get_viewport().get_texture().get_image() if get_viewport() != null else null
	if image == null:
		print("[location-debug-lab] no screenshot (no viewport image)")
		return
	var path := "user://location_debug_lab.png"
	if image.save_png(path) == OK:
		print("[location-debug-lab] screenshot: ", ProjectSettings.globalize_path(path))
	else:
		print("[location-debug-lab] could not save screenshot ", path)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, false).timeout
