extends SceneTree
## Headless checks for Location Debug helpers, overlay build and readout.
##   godot --headless --xr-mode off --path ../.. --script res://mods/location_debug/tests/test_main.gd

var _failures := 0


class FakeHouse extends Node3D:
	var floors: Array[Rect2] = [Rect2(-3.0, -2.0, 6.0, 4.0)]
	var floor_y := 0.0
	var _ceiling_y := 2.5
	func place_id() -> String: return "house:test_house"
	func label() -> String: return "Test House"
	func center() -> Vector3: return global_position
	func contains(_point: Vector3) -> bool: return false
	func _reach_squared() -> float: return 10000.0

class FakeNav extends Node:
	var command_owner := "day:test_pony"
	var state := 2
	var reason := ""
	var _has_target := true
	var target := Vector3(114, 0, -160)
	var _live_goal := Vector3(114, 0, -160)
	var _journey_goal := Vector3(114, 0, -160)
	var _spot := ""
	var house_travel: Variant = null

class FakePony extends Node3D:
	var identity: Resource = null

class FakeIdentity extends Resource:
	var id := "test_pony"
	var display_name := "Test Pony"

class FakeSchedule extends Node:
	var location_id := "test_spot"
	var activity := "Testing"

class FakeAwareness extends RefCounted:
	var _observations: Dictionary = {}

class FakeExecutor extends RefCounted:
	var movement: Dictionary = {}

class FakeActions extends Node:
	var executors: Dictionary = {}

class FakeDirector extends Node:
	var awareness: Variant = null
	var actions: Variant = null
	func _now() -> float: return 105.0

class FakeCore extends RefCounted:
	var state: Dictionary = {"residents": {}, "places": {}}
	func intent(_id: String) -> Dictionary:
		return {"kind": "stroll", "stage": "travelling", "place": "horseville:landmark:test_landmark", "target": Vector3(112, 0, -160), "members": ["test_pony"]}

class FakeLife extends Node:
	var core: Variant = null

class FakeRunner extends Node:
	var cards: Dictionary = {}
	func _text(step: Dictionary) -> String:
		return "Go to " + str(step.get("target", ""))

class FakeLayers extends RefCounted:
	var hot_spots: Array = [
		{"id": "test_spot", "pos": Vector2.ZERO, "radius": 3.0, "kind": "social"},
		{"id": "bench_01", "pos": Vector2(-40, -40), "radius": 1.5, "kind": "social"},
	]

class FakeService extends Node3D:
	var layers: Variant = null

class FakeGame extends Node3D:
	var player: Node3D = null
	var life: Variant = null
	var director: Variant = null
	var population: Variant = null

func _initialize() -> void:
	run.call_deferred()


func _same_color(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01 and absf(a.a - b.a) < 0.01


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[location-debug] PASS ", text)
	else:
		_failures += 1
		print("[location-debug] FAIL ", text)


func run() -> void:
	# Loaded at runtime: the entry names the Mods autoload, which a --script run has not
	# registered yet when its own script is compiled.
	var script: Script = load("res://mods/location_debug/main.gd")
	_check(script != null, "entry script compiles")
	if script == null:
		print("LOCATION_DEBUG_FAIL %d" % (_failures + 1))
		quit(1)
		return
	var entry: Node = script.new()
	_check(not entry.has_method("_unhandled_input"), "desktop hotkey handler is removed")
	var source: String = (script as GDScript).source_code
	_check(not source.contains("TYPING_GUARD") and not source.contains("Ctrl+Shift+V"), "hotkey handler and preload are gone from the entry script")
	_check(not entry.has_method("_apply_map_status") and not entry.has_method("_restore_map_status") and not source.contains("world_map_hud") and not source.contains("world_map_vr"), "map status override is completely removed")
	_check(entry._vec3([1, 2, 3]) == Vector3(1, 2, 3), "array converts to Vector3")
	_check(entry._vec3(Vector3(4, 5, 6)) == Vector3(4, 5, 6), "Vector3 passes through")
	_check(not entry._vec3(null).is_finite(), "missing position is INF")
	_check(entry._clip("hello world", 8) == "hello w…", "clip shortens")
	_check(entry._short_owner("day:blue_fast") == "day", "day owner is shortened")
	_check(entry._short_owner("life:blue_fast") == "life", "life owner is shortened")
	_check(entry._short_owner("") == "", "empty owner stays empty")
	var cube: AABB = entry._cube(Vector3(1, 2, 3), 0.5)
	_check(cube.position == Vector3(0.5, 1.5, 2.5) and cube.size == Vector3(1, 1, 1), "cube is centred")
	_check(entry._near_bounds(cube, Vector3(1, 2, 3), 1.0), "point inside bounds is near")
	_check(not entry._near_bounds(cube, Vector3(10, 2, 3), 1.0), "far point is not near")
	_check(entry._finite_box(cube), "valid box is finite")
	_check(not entry._finite_box(AABB()), "empty box is invalid")
	var big_box := AABB(Vector3(-5, -5, -5), Vector3(10, 10, 10))
	var mid_box := AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	var small_box := AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	var big_entry: Dictionary = entry._make_entry([entry._box_shape(Transform3D.IDENTITY, big_box)], Color.WHITE, "big", "test", 0, 100.0)
	var mid_entry: Dictionary = entry._make_entry([entry._box_shape(Transform3D.IDENTITY, mid_box)], Color.WHITE, "mid", "test", 0, 100.0)
	var small_entry: Dictionary = entry._make_entry([entry._box_shape(Transform3D.IDENTITY, small_box)], Color.WHITE, "small", "test", 0, 100.0)
	var test_boxes: Array = [big_entry, mid_entry, small_entry]
	_check(entry._current_box_index(test_boxes, Vector3.ZERO) == 2, "current-box helper picks the smallest containing box")
	_check(entry._current_box_index(test_boxes, Vector3(20, 0, 0)) == -1, "current-box helper returns -1 outside every box")
	var rotated_xf := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
	var rotated_local := AABB(Vector3(-2.0, -1.0, -0.5), Vector3(4.0, 2.0, 1.0))
	var rotated_shape: Dictionary = entry._box_shape(rotated_xf, rotated_local)
	var rotated_bounds: AABB = entry._shape_bounds(rotated_shape)
	_check(absf(rotated_bounds.size.x - 1.0) < 0.01 and absf(rotated_bounds.size.z - 4.0) < 0.01, "oriented box bounds rotate with its transform")
	_check(entry._shape_contains(rotated_shape, rotated_xf * Vector3(1.5, 0.0, 0.0)), "oriented box contains a point along its local long axis")
	_check(not entry._shape_contains(rotated_shape, rotated_xf * Vector3(0.0, 0.0, 1.5)), "oriented box rejects a point outside its local short axis")
	var ring_shape: Dictionary = entry._ring_shape(Vector3(0, 1, 0), 3.0, -0.4, 2.8)
	_check(entry._shape_contains(ring_shape, Vector3(2.5, 1.5, 0.0)), "ground ring contains a point inside its radius")
	_check(not entry._shape_contains(ring_shape, Vector3(0.0, 1.5, 3.5)), "ground ring rejects a point outside its radius")
	_check(not entry._shape_contains(ring_shape, Vector3(0.0, 3.5, 0.0)), "ground ring rejects a point above its vertical extent")
	var ring_entry: Dictionary = entry._make_entry([entry._ring_shape(Vector3.ZERO, 1.0, -1.0, 1.0)], Color.WHITE, "ring", "test", 0, 100.0)
	var box_entry: Dictionary = entry._make_entry([entry._box_shape(Transform3D.IDENTITY, AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4)))], Color.WHITE, "box", "test", 0, 100.0)
	_check(entry._current_box_index([box_entry, ring_entry], Vector3.ZERO) == 1, "current-box helper compares rings with boxes by volume")
	var off_status: String = entry.command("")
	_check(off_status.contains("Location Debug: off"), "empty argument reports off before a world without toggling")
	_check(entry.command("").contains("Location Debug: off"), "status stays off on repeated empty argument")
	_check(off_status.contains("locdebug true") and not off_status.contains("Ctrl+Shift+V"), "off hint points to the console command")
	_check(entry.command("true").contains("No world"), "true refuses without a world")
	_check(entry.command("false").contains("Location Debug: off"), "false reports status before a world")
	_check(entry.command("dump").contains("No world"), "dump refuses without a world")
	_check(entry.command("dump test_pony").contains("No world"), "dump with a filter refuses without a world")
	for old_command: String in ["status", "toggle", "on", "off", "set", "set layer places", "set radius 30", "boxes", "places", "regions", "spots", "life", "goals", "labels"]:
		var old_reply: String = entry.command(old_command)
		_check(old_reply.contains("Usage: locdebug") and old_reply.contains("layer") and old_reply.contains("radius"), "old syntax '%s' is rejected with new usage" % old_command)
	_check(entry.command("layer").contains("Usage: locdebug layer"), "layer without a name reports usage")
	_check(entry.command("layer nope").contains("Usage: locdebug layer") and entry._layer_places, "unknown layer reports usage and leaves flags unchanged")
	_check(entry.command("layer places extra").contains("Usage: locdebug layer"), "extra layer tokens report usage")
	_check(entry.command("radius").contains("Usage: locdebug radius"), "radius without a value reports usage")
	_check(entry.command("radius nope").contains("Usage: locdebug radius") and is_equal_approx(entry._radius, 160.0), "bad radius reports usage and keeps the radius")
	_check(entry.command("radius nan").contains("Usage: locdebug radius") and is_equal_approx(entry._radius, 160.0), "non-finite radius is rejected")
	_check(entry.command("true extra").contains("Usage: locdebug"), "true rejects extra tokens")
	var chat_args: Array = entry._chat_command_tree()
	var action_arg: Dictionary = chat_args[0] if chat_args.size() == 1 and (chat_args[0] is Dictionary) else {}
	var raw_branches: Variant = action_arg.get("subcommands", {})
	var branches: Dictionary = raw_branches if raw_branches is Dictionary else {}
	_check(chat_args.size() == 1 and str(action_arg.get("name", "")) == "action" and str(action_arg.get("type", "")) == "subcommand" and str(action_arg.get("default", "x")) == "", "chat_commands bridge root is an optional subcommand")
	_check(branches.size() == 5 and branches.has("true") and branches.has("false") and branches.has("layer") and branches.has("radius") and branches.has("dump"), "chat_commands bridge exposes true/false/layer/radius/dump branches")
	_check(branches.keys() == ["true", "false", "layer", "radius", "dump"], "chat_commands bridge branch order is stable")
	var callables_ok := true
	for branch_name: String in ["true", "false", "layer", "radius", "dump"]:
		var raw_branch_spec: Variant = branches.get(branch_name)
		var branch_spec: Dictionary = raw_branch_spec if raw_branch_spec is Dictionary else {}
		var branch_callable: Variant = branch_spec.get("callable")
		if not (branch_callable is Callable) or not (branch_callable as Callable).is_valid():
			callables_ok = false
	_check(callables_ok, "chat_commands bridge branches have valid callables")
	var expected_layers: Array = ["boxes", "places", "regions", "spots", "life", "goals", "labels"]
	var raw_layer_spec: Variant = branches.get("layer")
	var layer_spec: Dictionary = raw_layer_spec if raw_layer_spec is Dictionary else {}
	var raw_layer_args: Variant = layer_spec.get("args", [])
	var layer_args: Array = raw_layer_args if raw_layer_args is Array else []
	var layer_arg: Dictionary = layer_args[0] if layer_args.size() == 1 and (layer_args[0] is Dictionary) else {}
	_check(str(layer_arg.get("name", "")) == "layer" and str(layer_arg.get("type", "")) == "choice" and layer_arg.get("choices", []) == expected_layers, "chat_commands layer branch uses the layer choices")
	var raw_radius_spec: Variant = branches.get("radius")
	var radius_spec: Dictionary = raw_radius_spec if raw_radius_spec is Dictionary else {}
	var raw_radius_args: Variant = radius_spec.get("args", [])
	var radius_args: Array = raw_radius_args if raw_radius_args is Array else []
	var radius_arg: Dictionary = radius_args[0] if radius_args.size() == 1 and (radius_args[0] is Dictionary) else {}
	_check(str(radius_arg.get("name", "")) == "metres" and str(radius_arg.get("type", "")) == "number", "chat_commands radius branch takes a number in metres")
	var raw_dump_spec: Variant = branches.get("dump")
	var dump_spec: Dictionary = raw_dump_spec if raw_dump_spec is Dictionary else {}
	var raw_dump_args: Variant = dump_spec.get("args", [])
	var dump_args: Array = raw_dump_args if raw_dump_args is Array else []
	var pony_arg: Dictionary = dump_args[0] if dump_args.size() == 1 and (dump_args[0] is Dictionary) else {}
	_check(str(pony_arg.get("name", "")) == "pony" and str(pony_arg.get("type", "")) == "pony_id" and str(pony_arg.get("default", "")) == "*", "chat_commands dump takes an optional pony_id defaulting to the all sentinel")
	_check(entry._chat_status() == entry.command("") and entry._chat_on() == entry.command("true") and entry._chat_off() == entry.command("false"), "chat_commands status/true/false callbacks share the command handlers")
	_check(entry._chat_layer("places").contains("places=off") and entry._chat_layer("places").contains("places=on"), "chat_commands layer callback toggles layers")
	_check(entry._chat_radius(160.0).contains("radius=160 m"), "chat_commands radius callback updates radius")
	_check(entry._chat_dump("*").contains("No world"), "chat_commands dump all sentinel reaches dump")

	# Fake world around Horseville's footprint.
	var game := FakeGame.new()
	game.position = Vector3.ZERO
	root.add_child(game)
	var player := Node3D.new()
	player.position = Vector3(111, 0, -160)
	game.add_child(player)
	game.player = player

	var house := FakeHouse.new()
	house.position = Vector3(114, 0, -160)
	root.add_child(house)
	house.add_to_group("house_interiors")

	var landmark := Node3D.new()
	landmark.position = Vector3(112, 0, -160)
	landmark.set_meta("ai_id", "test_landmark")
	landmark.set_meta("ai_label", "Test Landmark")
	root.add_child(landmark)
	landmark.add_to_group("ai_observable")
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(3, 2, 4)
	mesh.mesh = box_mesh
	mesh.position = Vector3(0, 1, 0)
	landmark.add_child(mesh)
	landmark.rotation.y = PI * 0.5

	var service := FakeService.new()
	service.position = Vector3(108, 0, -160)
	service.layers = FakeLayers.new()
	root.add_child(service)
	service.add_to_group("pony_navigation")

	var runner := FakeRunner.new()
	runner.cards = {"test_pony": {"day": 1, "steps": [{"action": "go_to", "handler": "go_to", "target": "landmark:test_landmark", "start": 8.0, "until": 10.0}], "index": 0, "action": true, "sidetracked": false}}
	root.add_child(runner)
	runner.add_to_group("day_runner")

	var director := FakeDirector.new()
	director.awareness = FakeAwareness.new()
	director.awareness._observations = {"test_pony": {"time": 100.0, "place": {"id": "everfree", "name": "Everfree Forest", "inside": true, "distance": 0.0}, "house_id": "", "space_type": "LAND", "cover": "Outdoor.", "ground": "on open ground", "footing": ""}}
	var actions := FakeActions.new()
	var executor := FakeExecutor.new()
	executor.movement = {"id": "act1", "type": "lead", "location_id": "landmark:test_landmark", "status": "accepted"}
	actions.executors = {"test_pony": executor}
	director.actions = actions
	root.add_child(director)
	game.director = director

	var life := FakeLife.new()
	life.core = FakeCore.new()
	life.core.state.places = {
		"horseville:anchor:test_pony": {"position": [111, 0, -160], "radius": 2.0, "region": "horseville", "tags": ["home:test_pony"]},
		"horseville:landmark:test_landmark": {"position": [112, 0, -160], "radius": 2.0, "region": "horseville", "tags": ["rest"]},
		"house:test_house": {"position": [111, 0, -160], "radius": 2.0, "region": "horseville", "tags": ["home:test_pony"]},
		"house:10:20:30": {"position": [110, 0, -158], "radius": 2.0, "region": "horseville", "tags": []},
		"house:40:50:60": {"position": [110, 0, -157], "radius": 2.0, "region": "horseville", "tags": ["home:purple_smart", "home:blue_fast"]},
		"house:inactive_test": {"position": [111, 0, -160], "radius": 1.0, "region": "horseville", "tags": [], "enabled": false},
		"house:big_radius": {"position": [200, 0, -160], "radius": 25.0, "region": "horseville", "tags": [], "enabled": true},
		"horseville:outdoor:112:-160:5": {"position": [112, 0, -158], "radius": 2.0, "region": "horseville", "tags": ["rest"]},
		"horseville:mystery:place": {"position": [110, 0, -156], "radius": 2.0, "region": "horseville", "tags": []},
	}
	root.add_child(life)
	game.life = life

	var pony := FakePony.new()
	var identity := FakeIdentity.new()
	pony.identity = identity
	pony.position = Vector3(111, 0, -160)
	var nav := FakeNav.new()
	nav.name = "Navigator"
	pony.add_child(nav)
	var schedule := FakeSchedule.new()
	schedule.name = "Schedule"
	schedule.set_physics_process(false)
	pony.add_child(schedule)
	root.add_child(pony)
	pony.add_to_group("sim_ponies")

	entry._on_world_ready(game)
	var tree: SceneTree = game.get_tree()
	var rotated_house := FakeHouse.new()
	rotated_house.floors = [Rect2(-3.0, -2.0, 6.0, 4.0), Rect2(3.0, -1.0, 2.0, 2.0)]
	rotated_house.position = Vector3(20, 0, 20)
	rotated_house.rotation.y = PI * 0.5
	root.add_child(rotated_house)
	var house_shapes: Array = entry._house_shapes({"node": rotated_house}, rotated_house.position)
	_check(house_shapes.size() == 2, "multi-room house produces one oriented part per local floor rect")
	var house_shape: Dictionary = house_shapes[0]
	var house_xf: Transform3D = house_shape.get("xf", Transform3D.IDENTITY)
	var house_local: AABB = house_shape.get("aabb", AABB())
	_check(entry._finite_transform(house_xf) and absf(house_xf.basis.get_scale().y - 1.0) < 0.01 and house_xf.origin.is_equal_approx(rotated_house.global_position), "house shape keeps the house transform")
	_check(absf(house_local.position.x + 3.0) < 0.01 and absf(house_local.position.z + 2.0) < 0.01 and absf(house_local.size.x - 6.0) < 0.01 and absf(house_local.size.z - 4.0) < 0.01, "house shape keeps local floor rect bounds")
	_check(absf(house_local.size.y - 2.5) < 0.01, "house shape uses the measured local ceiling height")
	var house_bounds: AABB = entry._shape_bounds(house_shape)
	_check(absf(house_bounds.size.x - 4.0) < 0.05 and absf(house_bounds.size.z - 6.0) < 0.05, "rotated house floor bounds follow the house yaw")
	rotated_house.free()
	_check(entry._life_place_label(tree, "house:10:20:30", {"tags": []}) == "Vacant house", "vacant house has a readable label")
	_check(entry._life_place_label(tree, "house:1:2:3", {"tags": ["home:purple_smart"]}) == "Purple Smart's house", "owned house is named after its owner")
	_check(entry._life_place_label(tree, "house:4:5:6", {"tags": ["home:purple_smart", "home:blue_fast"]}) == "Purple Smart and Blue Fast's house", "multiple house owners are joined")
	_check(entry._life_place_label(tree, "horseville:anchor:purple_smart", {"tags": ["home:purple_smart"]}) == "Purple Smart home anchor", "home anchor is named after its pony")
	_check(entry._life_place_label(tree, "horseville:outdoor:112:-160:5", {"region": "horseville"}) == "Horseville outdoor spot", "outdoor spot names its region")
	_check(entry._life_place_label(tree, "mystery_land:outdoor:1:2:3", {}) == "Mystery Land outdoor spot", "unknown outdoor region is prettified")
	_check(entry._life_place_label(tree, "horseville:landmark:test_landmark", {"tags": ["rest"]}) == "Test Landmark", "named life place resolves through its place id tail")
	_check(entry._life_place_label(tree, "house:test_house", {"tags": ["home:purple_smart"]}) == "Test House", "loaded named place wins over tags")
	_check(entry._life_place_label(tree, "civic:town_hall", {"tags": ["HOUSE", "rest"], "region": "horseville"}) == "Town Hall", "named civic record gets a readable fallback")
	_check(entry._life_place_label(tree, "shop:sugarcube_corner", {"tags": ["HOUSE", "rest"], "region": "horseville"}) == "Sugarcube Corner", "named shop record gets a readable fallback")
	_check(entry._life_place_label(tree, "horseville:mystery:place", {"region": "horseville"}) == "Horseville place", "unknown living-world id gets a readable fallback")
	_check(entry._life_place_label(tree, "weird", {}) == "Living-world place", "unknown id without a region gets a generic fallback")
	_check(entry._life_place_label(tree, "", {}) == "?", "empty id gets a question mark")
	var life_boxes: Array = []
	entry._collect_life_places(tree, Vector3(111, 0, -160), 500.0, life_boxes)
	_check(life_boxes.size() == life.core.state.places.size(), "every living-world place still gets a box")
	var readable_life := true
	var life_labels: Array[String] = []
	var inactive_entry: Dictionary = {}
	var big_radius_ok := false
	for raw_box: Variant in life_boxes:
		var box_data := raw_box as Dictionary
		var box_label := str(box_data.get("label", ""))
		life_labels.append(box_label)
		if box_label == "Vacant house (inactive)":
			inactive_entry = box_data
		if box_label.is_empty() or box_label.contains("[") or box_label.contains("]") or box_label.contains(":"):
			readable_life = false
		var box_shapes: Array = box_data.get("shapes", [])
		if not box_shapes.is_empty():
			var shape_data := box_shapes[0] as Dictionary
			var raw_center: Variant = shape_data.get("center")
			if raw_center is Vector3 and absf((raw_center as Vector3).x - 200.0) < 0.5 \
					and absf(float(shape_data.get("radius", 0.0)) - 25.0) < 0.01:
				big_radius_ok = true
	_check(readable_life, "living-world box labels never contain raw ids")
	_check(life_labels.has("Test Landmark") and life_labels.has("Vacant house") and life_labels.has("Purple Smart and Blue Fast's house") and life_labels.has("Horseville place"), "living-world boxes carry readable labels")
	_check(big_radius_ok, "living-world ring keeps its exact stored radius above 20 m")
	_check(not inactive_entry.is_empty() and not bool(inactive_entry.get("selectable", true)), "inactive living-world record is not selectable as current location")
	_check(not inactive_entry.is_empty() and not _same_color(inactive_entry.get("color", Color.WHITE) as Color, Color(0.25, 0.9, 0.95)) and _same_color(inactive_entry.get("color", Color.WHITE) as Color, inactive_entry.get("label_color", Color.WHITE) as Color), "inactive living-world record is muted")
	_check(entry._current_box_index([inactive_entry], Vector3(111, 0, -160)) == -1, "inactive living-world record is skipped for current location")
	var life_all_rings := true
	for raw_box: Variant in life_boxes:
		var shapes: Array = (raw_box as Dictionary).get("shapes", [])
		if shapes.is_empty() or str((shapes[0] as Dictionary).get("type", "")) != "ring":
			life_all_rings = false
	_check(life_all_rings, "living-world places are drawn as ring scaffolds")
	var spot_entries: Array = []
	entry._collect_hot_spots(tree, Vector3(111, 0, -160), 500.0, spot_entries)
	_check(spot_entries.size() == 2, "hot spots are collected")
	var spot_labels: Array[String] = []
	var spot_radii: Array[float] = []
	for raw_spot: Variant in spot_entries:
		var spot_data := raw_spot as Dictionary
		var spot_shapes: Array = spot_data.get("shapes", [])
		if not spot_shapes.is_empty():
			var spot_shape := spot_shapes[0] as Dictionary
			spot_labels.append(str(spot_data.get("label", "")))
			spot_radii.append(float(spot_shape.get("radius", 0.0)))
	_check(spot_labels.has("test spot") and spot_labels.has("bench 01"), "hot spot labels are readable")
	_check(spot_radii.has(3.0) and spot_radii.has(1.5), "hot spot rings use stored radii")
	var no_toggle_status: String = entry.command("")
	_check(no_toggle_status.contains("Location Debug: off"), "empty command reports status without toggling in a world")
	var layer_reply: String = entry.command("layer places")
	_check(layer_reply.contains("places=off") and layer_reply.contains("Location Debug: off") and not entry._enabled, "layer toggles a layer without enabling the overlay")
	_check(entry._overlay == null, "layer toggle does not create an overlay")
	var boxes_reply: String = entry.command("layer boxes")
	_check(boxes_reply.contains("boxes=off") and boxes_reply.contains("places=off") and not entry._enabled, "layer boxes toggles boxes independently")
	var regions_reply: String = entry.command("layer regions")
	_check(regions_reply.contains("regions=off") and regions_reply.contains("boxes=off") and not entry._enabled, "toggling another layer does not force boxes back on")
	var places_reply: String = entry.command("layer places")
	_check(places_reply.contains("places=on") and places_reply.contains("boxes=off") and places_reply.contains("regions=off") and not entry._enabled, "layer flags remain independent while off")
	entry.command("layer regions")
	entry.command("layer boxes")
	var restored_status: String = entry.command("")
	_check(restored_status.contains("boxes=on") and restored_status.contains("places=on") and restored_status.contains("regions=on") and restored_status.contains("Location Debug: off") and not entry._enabled, "layer toggles restore without enabling the overlay")
	var on_text: String = entry.command("true")
	_check(on_text.contains("Location Debug: on"), "true creates the overlay in a world")
	_check(entry.command("").contains("Location Debug: on"), "bare locdebug reports status without toggling the overlay")
	entry._rebuild()
	var summary: Dictionary = entry._last_summary
	_check(int(summary.get("boxes", 0)) >= 4, "region, house, landmark, spot and life boxes are collected")
	_check(int(summary.get("ponies", 0)) == 1, "loaded pony is collected")
	_check(int(summary.get("goals", 0)) >= 1, "pony goals are drawn")
	_check(int(summary.get("labels", 0)) >= 2, "pony and place labels are created")
	_check(entry._tri_count > 0 and entry._immediate.get_surface_count() == 1, "overlay builds one triangle surface for bars and boxes")
	var normal_material: StandardMaterial3D = entry._material
	_check(normal_material != null and normal_material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "normal geometry uses alpha transparency")
	_check(normal_material != null and absf(normal_material.albedo_color.a - 0.5) < 0.01 and not normal_material.no_depth_test, "normal geometry is half-opaque and depth-tested")
	_check(normal_material != null and normal_material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and normal_material.vertex_color_use_as_albedo and normal_material.cull_mode == BaseMaterial3D.CULL_DISABLED, "normal material is unshaded vertex-coloured double-sided")
	var highlight_material: StandardMaterial3D = entry._highlight_material
	_check(highlight_material != null and highlight_material != normal_material, "highlight has its own material")
	_check(highlight_material != null and highlight_material.no_depth_test and absf(highlight_material.albedo_color.a - 1.0) < 0.01, "highlight material is x-ray and opaque")
	_check(highlight_material != null and highlight_material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and highlight_material.vertex_color_use_as_albedo and highlight_material.cull_mode == BaseMaterial3D.CULL_DISABLED, "highlight material is unshaded vertex-coloured double-sided")
	_check(entry._highlight_mesh != null and entry._highlight_mesh != entry._mesh and entry._highlight_mesh.mesh == entry._highlight_immediate, "highlight mesh is separate and assigned after building")
	_check(entry._highlight_immediate.get_surface_count() == 1, "highlight box surface is built when the player is inside a box")
	_check(str(summary.get("current", "")) == "Test Landmark", "current box is the smallest containing box")
	var collected: Array = entry._collect_boxes(tree, Vector3(111, 0, -160), 500.0)
	var landmark_entry: Dictionary = {}
	for raw_box: Variant in collected:
		if str((raw_box as Dictionary).get("kind", "")) == "landmark" and str((raw_box as Dictionary).get("label", "")) == "Test Landmark":
			landmark_entry = raw_box as Dictionary
	var landmark_shapes: Array = landmark_entry.get("shapes", [])
	var landmark_bounds: AABB = landmark_entry.get("bounds", AABB())
	_check(landmark_shapes.size() == 1 and str((landmark_shapes[0] as Dictionary).get("type", "")) == "box", "landmark uses an oriented box")
	_check(absf(landmark_bounds.size.x - 4.0) < 0.05 and absf(landmark_bounds.size.z - 3.0) < 0.05, "rotated landmark box follows the node yaw")
	var current_label_green := false
	for raw_label: Label3D in entry._labels:
		if raw_label.visible and raw_label.text == "Test Landmark" and _same_color(raw_label.modulate, Color(0.1, 1.0, 0.2)):
			current_label_green = true
	_check(current_label_green, "current box label is green")
	var pony_font := 0
	var place_font := 0
	var pony_text := ""
	for raw_label: Label3D in entry._labels:
		if not raw_label.visible:
			continue
		if raw_label.text.begins_with("Test Pony\n"):
			pony_font = raw_label.font_size
			pony_text = raw_label.text
		elif raw_label.text == "Test Landmark":
			place_font = raw_label.font_size
	_check(pony_font > 0 and place_font == 36 and pony_font < place_font, "pony info uses a smaller font than place labels")
	_check(pony_text.contains("nav: day [MOVING] -> Test House"), "pony label keeps navigator state visible")
	var side: Vector3 = entry._vertical_ring_side(Vector3(108, 0, -160))
	_check(absf(side.x) < 0.001 and absf(side.y) < 0.001 and absf(absf(side.z) - 1.0) < 0.01, "vertical ring faces the viewer")
	var saved_immediate: ImmediateMesh = entry._immediate
	var saved_surface_open: bool = entry._surface_open
	var saved_tri_count: int = entry._tri_count
	entry._immediate = ImmediateMesh.new()
	entry._surface_open = false
	entry._tri_count = 0
	entry._ring_wire(Vector3.ZERO, 1.0, Color.WHITE, 0.05)
	entry._close_surface()
	_check(entry._tri_count == 320 and entry._immediate.get_surface_count() == 1, "ring wire builds horizontal and vertical rings")
	entry._immediate = saved_immediate
	entry._surface_open = saved_surface_open
	entry._tri_count = saved_tri_count
	var old_immediate: ImmediateMesh = entry._immediate
	var old_highlight: ImmediateMesh = entry._highlight_immediate
	entry._rebuild()
	_check(entry._immediate != old_immediate and entry._highlight_immediate != old_highlight, "rebuild creates fresh ImmediateMeshes")
	_check(entry._mesh.mesh == entry._immediate and entry._highlight_mesh.mesh == entry._highlight_immediate, "fresh meshes are assigned after building")
	player.position = Vector3(50000, 0, 50000)
	entry._rebuild()
	_check(entry._highlight_immediate.get_surface_count() == 0 and str(entry._last_summary.get("current", "")) == "", "no highlight or current box outside every box")
	player.position = Vector3(111, 0, -160)
	entry._rebuild()
	var dump: String = entry.command("dump test_pony")
	_check(dump.contains("Test Pony (test_pony)"), "dump names the pony")
	_check(dump.contains("thinks: in Everfree Forest (5s old)") and dump.contains("!= live: in Horseville"), "belief shows age and mismatch against live place")
	_check(dump.contains("day [now]: Go to landmark:test_landmark"), "day plan goal is read")
	_check(dump.contains("life: stroll -> Test Landmark [travelling]"), "living-world goal is read")
	_check(dump.contains("ai: lead Test Landmark [accepted]"), "model action goal is read")
	_check(dump.contains("nav: day [MOVING] -> Test House"), "navigator goal is read")
	_check(dump.contains("sched (off): Testing -> test_spot"), "legacy schedule is shown")
	_check(entry.command("radius 30").contains("radius=30 m"), "radius updates the radius")
	_check(entry.command("radius nope").contains("Usage: locdebug radius") and is_equal_approx(entry._radius, 30.0), "bad radius reports usage without changing the radius")
	_check(entry.command("radius").contains("Usage: locdebug radius") and is_equal_approx(entry._radius, 30.0), "missing radius reports usage without changing the radius")
	_check(entry.command("radius 1").contains("radius=10 m"), "radius clamps to the minimum")
	_check(entry.command("radius 5000").contains("radius=2000 m"), "radius clamps to the maximum")
	_check(entry.command("radius 30").contains("radius=30 m"), "radius restores the working radius")
	_check(entry._chat_radius(40.0).contains("radius=40 m"), "chat_commands bridge forwards numeric arguments")
	_check(entry._chat_radius(5000.0).contains("radius=2000 m"), "chat_commands bridge clamps numeric arguments")
	_check(entry.command("radius 30").contains("radius=30 m"), "radius ready for layer rebuilds")
	_check(entry.command("layer boxes").contains("boxes=off") and not entry.command("").contains("boxes=on"), "boxes layer toggles independently while enabled")
	_check(entry.command("layer boxes").contains("boxes=on"), "boxes layer restores while enabled")
	_check(entry.command("layer places").contains("places=off"), "layer toggles a layer while enabled")
	entry._rebuild()
	# A pony out in the open with no nearby place or goal must not break the readout.
	var lonely := FakePony.new()
	var lonely_identity := FakeIdentity.new()
	lonely_identity.id = "lonely_pony"
	lonely_identity.display_name = "Lonely Pony"
	lonely.identity = lonely_identity
	lonely.position = Vector3(111, 0, -160)
	root.add_child(lonely)
	lonely.add_to_group("sim_ponies")
	entry.command("radius 500")
	entry.command("layer places")
	entry._rebuild()
	_check(int(entry._last_summary.get("ponies", 0)) == 2, "pony without places or goals is still shown")
	_check(entry.command("dump").contains("Lonely Pony (lonely_pony)"), "dump handles a pony with no beliefs or goals")
	_check(entry.command("dump").contains("Test Pony (test_pony)"), "dump with no argument lists every loaded pony")
	_check(entry.command("dump lonely").contains("Lonely Pony (lonely_pony)") and not entry.command("dump lonely").contains("Test Pony"), "dump filters by name substring")
	_check(entry._chat_dump("*").contains("Lonely Pony (lonely_pony)") and entry._chat_dump("*").contains("Test Pony (test_pony)"), "chat_commands dump all sentinel lists every loaded pony")
	_check(entry._chat_dump("test_pony").contains("Test Pony (test_pony)") and not entry._chat_dump("test_pony").contains("Lonely Pony"), "chat_commands dump forwards a pony id filter")
	var off_text: String = entry.command("false")
	_check(off_text.contains("Location Debug: off"), "false hides the overlay")
	_check(off_text.contains("locdebug true") and not off_text.contains("Ctrl+Shift+V"), "off hint points to the console command")
	_check(entry.command("").contains("Location Debug: off"), "bare locdebug reports status without toggling after false")
	entry._finish_overlay()
	_check(entry._overlay == null, "overlay is cleared")
	_check(entry._highlight_mesh == null and entry._highlight_immediate == null and entry._highlight_material == null, "highlight fields are cleared")
	entry.free()
	game.queue_free()
	await process_frame
	await process_frame
	print("LOCATION_DEBUG_PASS" if _failures == 0 else "LOCATION_DEBUG_FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)
