extends Node
## Location Debug: world-space shapes for places/regions/spots/life places, and per-pony labels
## showing the AI's location belief against the live place, plus day, life, model and navigator goals.
## Entry script only (plus the console command extension). Toggle with the console: locdebug true.
## Console: locdebug [true|false|layer <layer>|radius <metres>|dump [pony]] (no argument: status)
## Also registers /locdebug with chat_commands through its optional mod API when available.

const PLACES := preload("res://world/navigation/place_directory.gd")
const LAYOUT := preload("res://world/world_layout.gd")
const AWARENESS := preload("res://world/ai/pony_awareness.gd")
const HOUSE := preload("res://world/buildings/house_interior.gd")
const TERRAIN := preload("res://world/terrain/world_terrain.gd")
const NAMES := preload("res://world/names/names.gd")

const CHAT_COMMANDS_API := "res://mods/chat_commands/api.gd"
const LAYER_CHOICES := ["boxes", "places", "regions", "spots", "life", "goals", "labels"]
const CHAT_DUMP_ALL := "*"
const CHAT_HELP := "Location debug overlay: true|false, layer <boxes|places|regions|spots|life|goals|labels>, radius <metres>, or dump [pony]; no argument shows status."

const INTERVAL := 0.25
const MAX_LABELS := 24
const HERE_METRES := 6.0
const PONY_NEAR_METRES := 55.0
const DEFAULT_RADIUS := 160.0
const MIN_RADIUS := 10.0
const MAX_RADIUS := 2000.0
const NAV_STATES := ["IDLE", "WAITING", "MOVING", "INTERRUPTED", "ARRIVED", "UNREACHABLE", "BLOCKED"]
const BOX_WIDTH := 0.07
const HIGHLIGHT_WIDTH := 0.16
const RING_SEGMENTS := 40
const RING_LIFT := 0.08
const LINE_WIDTH := 0.05
const LABEL_FONT := 36
const PONY_LABEL_FONT := 26
const LABEL_PIXEL := 0.0008
const PONY_LINE_CHARS := 64
const CURRENT_GROW := 0.05
const CURRENT_LABEL_PRIORITY := -1000

const COLOR_REGION := Color(0.48, 0.6, 1.0)
const COLOR_HOUSE := Color(0.35, 0.95, 0.65)
const COLOR_LANDMARK := Color(1.0, 0.78, 0.3)
const COLOR_SPOT := Color(0.95, 0.35, 0.9)
const COLOR_LIFE := Color(0.25, 0.9, 0.95)
const COLOR_LIFE_INACTIVE := Color(0.42, 0.55, 0.58)
const COLOR_CURRENT := Color(0.1, 1.0, 0.2)
const COLOR_DAY := Color(1.0, 0.85, 0.25)
const COLOR_LIFE_GOAL := Color(0.35, 1.0, 0.55)
const COLOR_AI := Color(1.0, 0.55, 0.2)
const COLOR_NAV := Color(0.4, 0.9, 1.0)
const COLOR_LABEL := Color(0.92, 0.96, 1.0)
const COLOR_MISMATCH := Color(1.0, 0.58, 0.45)

const USAGE := "locdebug [true|false|layer <boxes|places|regions|spots|life|goals|labels>|radius <metres>|dump [pony]]"
const USAGE_LAYER := "Usage: locdebug layer <boxes|places|regions|spots|life|goals|labels>"
const USAGE_RADIUS := "Usage: locdebug radius <metres> (10-2000)"

var _game: Node
var _overlay: Node3D
var _mesh: MeshInstance3D
var _immediate: ImmediateMesh
var _material: StandardMaterial3D
var _highlight_mesh: MeshInstance3D
var _highlight_immediate: ImmediateMesh
var _highlight_material: StandardMaterial3D
var _labels: Array[Label3D] = []
var _used_labels := 0
var _surface_open := false
var _tri_count := 0
var _highlight_surface_open := false
var _highlight_tri_count := 0

var _enabled := false
var _show_boxes := true
var _show_goals := true
var _show_labels := true
var _layer_places := true
var _layer_regions := true
var _layer_spots := true
var _layer_life := true
var _radius := DEFAULT_RADIUS
var _accum := 0.0
var _last_summary: Dictionary = {}
var _mesh_box_cache: Dictionary = {}
var _chat_registered := false


func _ready() -> void:
	set_process(false)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	_register_chat_command()
	if Mods.game != null:
		_on_world_ready(Mods.game)


func _exit_tree() -> void:
	_finish_overlay()


func _register_chat_command() -> bool:
	if _chat_registered:
		return true
	if not Mods.is_active("chat_commands") or int(Mods.api_of("chat_commands")) < 1:
		return false
	if not ResourceLoader.exists(CHAT_COMMANDS_API):
		return false
	if not _chat_has_subcommands():
		return false
	var api: Script = load(CHAT_COMMANDS_API) as Script
	if api == null:
		return false
	var accepted: Variant = api.register_command("location_debug", "locdebug", Callable(self, "_chat_status"), _chat_command_tree(), CHAT_HELP)
	_chat_registered = bool(accepted)
	if _chat_registered:
		print("[location-debug] registered /locdebug with chat_commands")
	return _chat_registered


func _chat_has_subcommands() -> bool:
	var argument_path := "res://mods/chat_commands/argument.gd"
	if not ResourceLoader.exists(argument_path):
		return false
	var argument_script: Script = load(argument_path) as Script
	if argument_script == null:
		return false
	var constants: Dictionary = argument_script.get_script_constant_map()
	return constants.has("SUBCOMMAND")


func _chat_command_tree() -> Array:
	return [{
		"name": "action",
		"type": "subcommand",
		"default": "",
		"subcommands": {
			"true": {"callable": Callable(self, "_chat_on")},
			"false": {"callable": Callable(self, "_chat_off")},
			"layer": {
				"callable": Callable(self, "_chat_layer"),
				"args": [{
					"name": "layer",
					"type": "choice",
					"choices": LAYER_CHOICES,
				}],
			},
			"radius": {
				"callable": Callable(self, "_chat_radius"),
				"args": [{"name": "metres", "type": "number"}],
			},
			"dump": {
				"callable": Callable(self, "_chat_dump"),
				"args": [{"name": "pony", "type": "pony_id", "default": CHAT_DUMP_ALL}],
			},
		},
	}]


func _chat_status() -> String:
	return _status_text()


func _chat_on() -> String:
	return _command_enabled(true)


func _chat_off() -> String:
	return _command_enabled(false)


func _chat_layer(layer: String) -> String:
	return _toggle_layer(layer)


func _chat_radius(metres: float) -> String:
	return _set_radius(metres)


func _chat_dump(pony: String) -> String:
	return _command_dump(pony)


func _on_world_ready(game: Node) -> void:
	if not is_instance_valid(game):
		return
	_finish_overlay()
	_game = game
	_mesh_box_cache.clear()
	_last_summary = {}
	if _enabled:
		_ensure_overlay()
		_accum = INTERVAL
		set_process(_overlay != null)
	else:
		set_process(false)


func _on_world_closed(game: Node) -> void:
	if game == _game or game == null:
		_finish_overlay()
		_game = null
		_mesh_box_cache.clear()
		_last_summary = {}
		set_process(false)


func _process(delta: float) -> void:
	if not _enabled or not _has_world():
		return
	if not is_instance_valid(_overlay):
		_ensure_overlay()
		if is_instance_valid(_overlay):
			_accum = INTERVAL
		return
	_accum += delta
	if _accum < INTERVAL:
		return
	_accum = 0.0
	_rebuild()


func _has_world() -> bool:
	return is_instance_valid(_game) and _game.is_inside_tree()


func _set_enabled(value: bool) -> void:
	_enabled = value
	if _enabled and _has_world():
		_ensure_overlay()
		if is_instance_valid(_overlay) and is_instance_valid(_mesh) and is_instance_valid(_highlight_mesh):
			_rebuild()
	if is_instance_valid(_overlay):
		_overlay.visible = _enabled
	_accum = INTERVAL
	set_process(_enabled and _has_world() and is_instance_valid(_overlay))


func _ensure_overlay() -> void:
	if not _has_world() or not is_instance_valid(_game):
		return
	if is_instance_valid(_overlay) and _overlay.get_parent() == _game \
			and is_instance_valid(_mesh) and is_instance_valid(_highlight_mesh):
		return
	_finish_overlay()
	_overlay = Node3D.new()
	_overlay.name = "LocationDebugOverlay"
	_game.add_child(_overlay)
	_overlay.global_transform = Transform3D.IDENTITY
	_mesh = MeshInstance3D.new()
	_mesh.name = "Bars"
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color(1.0, 1.0, 1.0, 0.5)
	_material.vertex_color_use_as_albedo = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.no_depth_test = false
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mesh.material_override = _material
	_overlay.add_child(_mesh)
	_highlight_mesh = MeshInstance3D.new()
	_highlight_mesh.name = "CurrentHighlight"
	_highlight_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_highlight_material = StandardMaterial3D.new()
	_highlight_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight_material.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_highlight_material.vertex_color_use_as_albedo = true
	_highlight_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_highlight_material.no_depth_test = true
	_highlight_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_highlight_material.render_priority = 10
	_highlight_mesh.material_override = _highlight_material
	_overlay.add_child(_highlight_mesh)
	_overlay.visible = _enabled


func _finish_overlay() -> void:
	if is_instance_valid(_overlay):
		_overlay.visible = false
		_overlay.queue_free()
	_overlay = null
	_mesh = null
	_immediate = null
	_material = null
	_highlight_mesh = null
	_highlight_immediate = null
	_highlight_material = null
	_labels.clear()
	_used_labels = 0
	_surface_open = false
	_tri_count = 0
	_highlight_surface_open = false
	_highlight_tri_count = 0


# --- Command -----------------------------------------------------------------------------------

func command(args: String) -> String:
	var text := args.strip_edges()
	if text.is_empty():
		return _status_text()
	var head := _split_first(text)
	var verb := str(head[0]).to_lower()
	var rest := str(head[1])
	match verb:
		"true", "false":
			if not rest.is_empty():
				return "Usage: " + USAGE
			return _command_enabled(verb == "true")
		"layer":
			return _command_layer(rest)
		"radius":
			return _command_radius_arg(rest)
		"dump":
			return _command_dump(rest)
	return "Usage: " + USAGE


func _split_first(text: String) -> PackedStringArray:
	var clean := text.strip_edges()
	var cut := -1
	for index in clean.length():
		var code := clean.unicode_at(index)
		if code == 32 or code == 9 or code == 10 or code == 13:
			cut = index
			break
	if cut < 0:
		return PackedStringArray([clean, ""])
	return PackedStringArray([clean.left(cut), clean.substr(cut + 1).strip_edges()])


func _command_enabled(value: bool) -> String:
	if value and not _has_world():
		return "No world is open."
	_set_enabled(value)
	return _status_text()


func _command_layer(rest: String) -> String:
	var parts := _split_first(rest)
	if rest.is_empty() or not str(parts[1]).is_empty():
		return USAGE_LAYER
	return _toggle_layer(str(parts[0]))


func _command_radius_arg(rest: String) -> String:
	var parts := _split_first(rest)
	if rest.is_empty() or not str(parts[1]).is_empty():
		return USAGE_RADIUS
	var text := str(parts[0]).strip_edges()
	if not text.is_valid_float():
		return "Invalid radius '%s'. %s" % [text, USAGE_RADIUS]
	var value := float(text)
	if not is_finite(value):
		return "Invalid radius '%s'. %s" % [text, USAGE_RADIUS]
	return _set_radius(value)


func _set_radius(value: float) -> String:
	if not is_finite(value):
		return USAGE_RADIUS
	_radius = clampf(value, MIN_RADIUS, MAX_RADIUS)
	if _enabled and is_instance_valid(_overlay):
		_rebuild()
	return "Radius %.0f m. %s" % [_radius, _status_text()]


func _toggle_layer(layer: String) -> String:
	var key := layer.strip_edges().to_lower()
	match key:
		"boxes":
			_show_boxes = not _show_boxes
		"places":
			_layer_places = not _layer_places
		"regions":
			_layer_regions = not _layer_regions
		"spots":
			_layer_spots = not _layer_spots
		"life":
			_layer_life = not _layer_life
		"goals":
			_show_goals = not _show_goals
		"labels":
			_show_labels = not _show_labels
		_:
			return "Unknown layer '%s'. %s" % [layer.strip_edges(), USAGE_LAYER]
	if _enabled and is_instance_valid(_overlay):
		_rebuild()
	return _status_text()


func _command_dump(filter: String) -> String:
	if not _has_world():
		return "No world is open."
	var wanted := filter.strip_edges()
	if wanted == CHAT_DUMP_ALL:
		wanted = ""
	return _dump(wanted)


func _status_text() -> String:
	var text := "Location Debug: %s | boxes=%s (places=%s regions=%s spots=%s life=%s) goals=%s labels=%s radius=%.0f m" % [
		"on" if _enabled else "off",
		_on_off(_show_boxes), _on_off(_layer_places), _on_off(_layer_regions), _on_off(_layer_spots), _on_off(_layer_life),
		_on_off(_show_goals), _on_off(_show_labels), _radius]
	if not _last_summary.is_empty():
		text += " | last: %d boxes, %d ponies, %d goal lines, %d labels" % [
			int(_last_summary.get("boxes", 0)), int(_last_summary.get("ponies", 0)),
			int(_last_summary.get("goals", 0)), int(_last_summary.get("labels", 0))]
	if not _enabled:
		text += "\nEnable with: locdebug true"
	return text


func _on_off(value: bool) -> String:
	return "on" if value else "off"


func _dump(filter: String) -> String:
	var tree := _game.get_tree()
	var rows: PackedStringArray = []
	var wanted := filter.to_lower()
	for node: Node in tree.get_nodes_in_group("sim_ponies"):
		if not node is Node3D or not is_instance_valid(node) or not node.is_inside_tree():
			continue
		var info := _pony_info(tree, _game, node as Node3D)
		if info.is_empty():
			continue
		if not wanted.is_empty():
			var id_l := str(info.id).to_lower()
			var name_l := str(info.name).to_lower()
			var node_l := str(node.name).to_lower()
			if wanted != id_l and wanted != name_l and wanted != node_l and not name_l.contains(wanted):
				continue
		rows.append(_format_dump(info))
	return "No matching ponies are loaded." if rows.is_empty() else "\n".join(rows)


func _format_dump(info: Dictionary) -> String:
	var out: PackedStringArray = []
	out.append("%s (%s) at (%.1f, %.1f, %.1f)" % [str(info.name), str(info.id), info.pos.x, info.pos.y, info.pos.z])
	out.append("  " + str(info.belief.line))
	out.append("  " + str(info.belief.detail))
	var here: Dictionary = info.get("here", {})
	if not str(here.get("label", "")).is_empty():
		out.append("  here: %s (%.1f m, %s)" % [str(here.get("label", "")), float(here.get("distance", 0.0)), str(here.get("id", ""))])
	for key: String in ["day", "life", "ai", "nav", "schedule"]:
		var part: Dictionary = info.get(key, {})
		if part.is_empty():
			continue
		out.append("  " + str(part.line))
		if part.has("detail") and not str(part.detail).is_empty():
			out.append("    " + str(part.detail))
	if info.has("resident_detail") and not str(info.resident_detail).is_empty():
		out.append("  " + str(info.resident_detail))
	return "\n".join(out)


# --- Rebuild / geometry ------------------------------------------------------------------------

func _rebuild() -> void:
	if not _has_world() or not is_instance_valid(_overlay) or not is_instance_valid(_mesh) or not is_instance_valid(_highlight_mesh):
		return
	var tree := _game.get_tree()
	var origin := _player_position()
	var boxes := _collect_boxes(tree, origin, _radius)
	var ponies := _collect_ponies(tree, origin, _radius)
	var current_index := _current_box_index(boxes, origin)
	var current_label := ""
	if current_index >= 0:
		current_label = str((boxes[current_index] as Dictionary).get("label", ""))
	# A fresh ImmediateMesh assigned after it is built: a MeshInstance whose empty mesh was
	# assigned before its first build did not draw after later surface rebuilds in the game.
	_immediate = ImmediateMesh.new()
	_highlight_immediate = ImmediateMesh.new()
	_surface_open = false
	_highlight_surface_open = false
	_tri_count = 0
	_highlight_tri_count = 0
	for label: Label3D in _labels:
		label.visible = false
	_used_labels = 0
	var label_candidates: Array = []
	for index in boxes.size():
		var entry: Dictionary = boxes[index]
		var is_current := index == current_index
		var shape_color: Color = COLOR_CURRENT if is_current else entry.color as Color
		var shape_width := HIGHLIGHT_WIDTH if is_current else BOX_WIDTH
		for raw_shape: Variant in entry.shapes:
			if raw_shape is Dictionary:
				_shape_wire(raw_shape as Dictionary, shape_color, shape_width, is_current)
		if _show_labels and not str(entry.label).is_empty():
			var at: Vector3 = entry.label_pos
			var metres := at.distance_to(origin)
			if metres <= float(entry.label_radius):
				var color: Color = COLOR_CURRENT if is_current else (entry.get("label_color", COLOR_LABEL) as Color)
				var priority := CURRENT_LABEL_PRIORITY if is_current else int(entry.priority)
				label_candidates.append([priority, metres, str(entry.label), at, color])
	label_candidates.sort_custom(func(a: Array, b: Array) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		return float(a[1]) < float(b[1]))
	var goals_drawn := 0
	var targets: Array[Vector3] = []
	var occupied: Array = []
	for pony: Dictionary in ponies:
		# Labels and goal lines only for ponies close enough to be readable; boxes still cover the radius.
		if (pony.pos as Vector3).distance_to(origin) > PONY_NEAR_METRES:
			continue
		_add_label(str(pony.text), (pony.pos as Vector3) + Vector3(0, 1.75, 0), pony.color as Color, occupied, PONY_LABEL_FONT)
		if not _show_goals:
			continue
		for goal: Dictionary in pony.goals:
			var target: Vector3 = goal.target
			if not target.is_finite():
				continue
			var duplicate := false
			for old: Vector3 in targets:
				if old.distance_to(target) < 1.5:
					duplicate = true
					break
			if duplicate:
				continue
			targets.append(target)
			_line((pony.pos as Vector3) + Vector3(0, 0.9, 0), target, goal.color as Color, LINE_WIDTH)
			_box_wire(_cube(target, 0.35), goal.color as Color, 0.05)
			goals_drawn += 1
	if _show_labels:
		for candidate: Array in label_candidates:
			if _used_labels >= MAX_LABELS:
				break
			_add_label(str(candidate[2]), candidate[3] as Vector3, candidate[4] as Color, occupied)
	_close_surface()
	_close_surface(true)
	if is_instance_valid(_mesh):
		_mesh.mesh = _immediate
	if is_instance_valid(_highlight_mesh):
		_highlight_mesh.mesh = _highlight_immediate
	_last_summary = {"boxes": boxes.size(), "ponies": ponies.size(), "goals": goals_drawn, "labels": _used_labels, "tris": _tri_count, "current": current_label}


func _current_box_index(boxes: Array, at: Vector3) -> int:
	var best := -1
	var best_volume := INF
	var best_distance := INF
	for index in boxes.size():
		var entry: Variant = boxes[index]
		if not entry is Dictionary:
			continue
		if not bool((entry as Dictionary).get("selectable", true)):
			continue
		var shapes: Variant = (entry as Dictionary).get("shapes")
		if not shapes is Array:
			continue
		var entry_volume := INF
		var entry_distance := INF
		for raw_shape: Variant in shapes:
			if not raw_shape is Dictionary:
				continue
			var shape := raw_shape as Dictionary
			if not _shape_contains(shape, at):
				continue
			var volume := _shape_volume(shape)
			var distance := at.distance_squared_to(_shape_center(shape))
			if volume < entry_volume or (is_equal_approx(volume, entry_volume) and distance < entry_distance):
				entry_volume = volume
				entry_distance = distance
		if not is_finite(entry_volume):
			continue
		if best < 0 or entry_volume < best_volume or (is_equal_approx(entry_volume, best_volume) and entry_distance < best_distance):
			best = index
			best_volume = entry_volume
			best_distance = entry_distance
	return best


func _player_position() -> Vector3:
	if is_inside_tree():
		var camera := get_viewport().get_camera_3d()
		if is_instance_valid(camera):
			return camera.global_position
	if _has_world():
		var player: Variant = _game.get("player")
		if player is Node3D and is_instance_valid(player):
			return (player as Node3D).global_position
	return Vector3.ZERO


func _add_label(text: String, at: Vector3, color: Color, occupied: Variant = null, font_size := LABEL_FONT) -> bool:
	if not _show_labels or _used_labels >= MAX_LABELS or text.is_empty():
		return false
	if not is_instance_valid(_overlay):
		return false
	var outline := 8 if font_size < LABEL_FONT else 10
	if occupied != null and is_inside_tree() and _game.get("xr_active") != true:
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			if camera.is_position_behind(at):
				return false
			var pixel := camera.unproject_position(at)
			var rect := _label_rect(text, pixel, font_size)
			var screen := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
			if not screen.intersects(rect):
				return false
			for other: Rect2 in occupied:
				if other.intersects(rect.grow(2.0)):
					return false
			occupied.append(rect)
	if _used_labels >= _labels.size():
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.shaded = false
		label.pixel_size = LABEL_PIXEL
		label.outline_modulate = Color(0.02, 0.02, 0.04, 0.95)
		label.render_priority = 20
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_overlay.add_child(label)
		_labels.append(label)
	var shown: Label3D = _labels[_used_labels]
	_used_labels += 1
	shown.font_size = font_size
	shown.outline_size = outline
	shown.text = text
	shown.modulate = color
	shown.global_position = at
	shown.visible = true
	return true


## Approximate screen rect of a fixed-size billboard label, used to skip overlaps.
func _label_rect(text: String, pixel: Vector2, font_size := LABEL_FONT) -> Rect2:
	var lines := text.split("\n")
	var longest := 0
	for line: String in lines:
		longest = maxi(longest, line.length())
	var screen_h := maxf(1.0, get_viewport().get_visible_rect().size.y)
	var height := maxf(6.0, font_size * LABEL_PIXEL * screen_h * 0.88)
	var width := maxf(1, longest) * height * 0.36
	return Rect2(pixel - Vector2(width * 0.5, height * lines.size() * 0.6), Vector2(width, height * lines.size() * 1.2))


func _ensure_surface(highlight := false) -> void:
	if highlight:
		if _highlight_surface_open or not is_instance_valid(_highlight_immediate) or _highlight_material == null:
			return
		_highlight_immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _highlight_material)
		_highlight_surface_open = true
		return
	if _surface_open or not is_instance_valid(_immediate) or _material == null:
		return
	_immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	_surface_open = true


func _close_surface(highlight := false) -> void:
	if highlight:
		if _highlight_surface_open and is_instance_valid(_highlight_immediate):
			_highlight_immediate.surface_end()
		_highlight_surface_open = false
		return
	if _surface_open and is_instance_valid(_immediate):
		_immediate.surface_end()
	_surface_open = false


func _tri(a: Vector3, b: Vector3, c: Vector3, color: Color, highlight := false) -> void:
	_ensure_surface(highlight)
	if highlight:
		if not _highlight_surface_open:
			return
		_highlight_immediate.surface_set_normal(Vector3.UP)
		_highlight_immediate.surface_set_color(color)
		_highlight_immediate.surface_add_vertex(a)
		_highlight_immediate.surface_add_vertex(b)
		_highlight_immediate.surface_add_vertex(c)
		_highlight_tri_count += 1
		return
	if not _surface_open:
		return
	_immediate.surface_set_normal(Vector3.UP)
	_immediate.surface_set_color(color)
	_immediate.surface_add_vertex(a)
	_immediate.surface_add_vertex(b)
	_immediate.surface_add_vertex(c)
	_tri_count += 1


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, highlight := false) -> void:
	_tri(a, b, c, color, highlight)
	_tri(a, c, d, color, highlight)


## Two crossed double-sided ribbons give a bar visible from any angle and in VR.
func _line(a: Vector3, b: Vector3, color: Color, width: float, highlight := false) -> void:
	var span := b - a
	if span.length_squared() < 0.000001:
		return
	var dir := span.normalized()
	var reference := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var side_a := dir.cross(reference).normalized() * width * 0.5
	var side_b := dir.cross(side_a).normalized() * width * 0.5
	_quad(a - side_a, a + side_a, b + side_a, b - side_a, color, highlight)
	_quad(a - side_b, a + side_b, b + side_b, b - side_b, color, highlight)


func _box_wire(box: AABB, color: Color, width: float, highlight := false, xf := Transform3D.IDENTITY) -> void:
	if not _finite_box(box) or not _finite_transform(xf):
		return
	var corners: Array[Vector3] = []
	for i in 8:
		corners.append(xf * Vector3(
			box.position.x + (box.size.x if i & 1 else 0.0),
			box.position.y + (box.size.y if i & 2 else 0.0),
			box.position.z + (box.size.z if i & 4 else 0.0)))
	for edge: Array in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		_line(corners[int(edge[0])], corners[int(edge[1])], color, width, highlight)


func _vertical_ring_side(center: Vector3) -> Vector3:
	var to_viewer := _player_position() - center
	to_viewer.y = 0.0
	var normal := to_viewer.normalized() if to_viewer.length_squared() > 0.0001 else Vector3.BACK
	var side := Vector3.UP.cross(normal)
	if side.length_squared() < 0.0001:
		return Vector3.RIGHT
	return side.normalized()


func _ring_wire(center: Vector3, radius: float, color: Color, width: float, highlight := false) -> void:
	if not center.is_finite() or not is_finite(radius) or radius <= 0.0:
		return
	var scaffold := Vector3(center.x, center.y + RING_LIFT, center.z)
	var side := _vertical_ring_side(scaffold)
	for index in RING_SEGMENTS:
		var angle_a := TAU * float(index) / float(RING_SEGMENTS)
		var angle_b := TAU * float(index + 1) / float(RING_SEGMENTS)
		var cos_a := cos(angle_a)
		var sin_a := sin(angle_a)
		var cos_b := cos(angle_b)
		var sin_b := sin(angle_b)
		var horizontal_a := scaffold + Vector3(cos_a * radius, 0.0, sin_a * radius)
		var horizontal_b := scaffold + Vector3(cos_b * radius, 0.0, sin_b * radius)
		_line(horizontal_a, horizontal_b, color, width, highlight)
		var vertical_a := scaffold + side * (cos_a * radius) + Vector3.UP * (sin_a * radius)
		var vertical_b := scaffold + side * (cos_b * radius) + Vector3.UP * (sin_b * radius)
		_line(vertical_a, vertical_b, color, width, highlight)


func _shape_wire(shape: Dictionary, color: Color, width: float, highlight := false) -> void:
	match str(shape.get("type", "")):
		"box":
			var raw_xf: Variant = shape.get("xf", Transform3D.IDENTITY)
			var raw_box: Variant = shape.get("aabb")
			if raw_xf is Transform3D and raw_box is AABB:
				_box_wire(raw_box as AABB, color, width, highlight, raw_xf as Transform3D)
		"ring":
			var raw_center: Variant = shape.get("center")
			if raw_center is Vector3:
				_ring_wire(raw_center as Vector3, float(shape.get("radius", 0.0)), color, width, highlight)


func _finite_box(box: AABB) -> bool:
	return box.position.is_finite() and box.size.is_finite() and box.size.x > 0.0 and box.size.y > 0.0 and box.size.z > 0.0


func _finite_transform(xf: Transform3D) -> bool:
	return xf.origin.is_finite() and xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite()


func _box_shape(xf: Transform3D, box: AABB) -> Dictionary:
	return {"type": "box", "xf": xf, "aabb": box}


func _ring_shape(center: Vector3, radius: float, min_y: float, max_y: float) -> Dictionary:
	return {"type": "ring", "center": center, "radius": radius, "min_y": min_y, "max_y": max_y}


func _shape_valid(shape: Variant) -> bool:
	if not shape is Dictionary:
		return false
	var data := shape as Dictionary
	match str(data.get("type", "")):
		"box":
			var raw_xf: Variant = data.get("xf")
			var raw_box: Variant = data.get("aabb")
			if not raw_xf is Transform3D or not raw_box is AABB:
				return false
			var xf := raw_xf as Transform3D
			var box := raw_box as AABB
			return _finite_transform(xf) and _finite_box(box) and absf(xf.basis.determinant()) > 0.0000001
		"ring":
			var raw_center: Variant = data.get("center")
			if not raw_center is Vector3:
				return false
			var center := raw_center as Vector3
			var radius := float(data.get("radius", 0.0))
			var min_y := float(data.get("min_y", 0.0))
			var max_y := float(data.get("max_y", 0.0))
			return center.is_finite() and is_finite(radius) and radius > 0.0 and is_finite(min_y) and is_finite(max_y) and max_y > min_y
	return false


func _shape_bounds(shape: Dictionary) -> AABB:
	match str(shape.get("type", "")):
		"box":
			var raw_xf: Variant = shape.get("xf", Transform3D.IDENTITY)
			var raw_box: Variant = shape.get("aabb")
			if raw_xf is Transform3D and raw_box is AABB:
				return _box_world_bounds(raw_xf as Transform3D, raw_box as AABB)
		"ring":
			var raw_center: Variant = shape.get("center")
			if raw_center is Vector3:
				return _ring_bounds(raw_center as Vector3, float(shape.get("radius", 0.0)), float(shape.get("min_y", 0.0)), float(shape.get("max_y", 0.0)))
	return AABB()


func _box_world_bounds(xf: Transform3D, box: AABB) -> AABB:
	var low := Vector3.INF
	var high := Vector3(-INF, -INF, -INF)
	for i in 8:
		var point: Vector3 = xf * Vector3(
			box.position.x + (box.size.x if i & 1 else 0.0),
			box.position.y + (box.size.y if i & 2 else 0.0),
			box.position.z + (box.size.z if i & 4 else 0.0))
		low = low.min(point)
		high = high.max(point)
	if not low.is_finite() or not high.is_finite():
		return AABB()
	return AABB(low, high - low)


func _ring_bounds(center: Vector3, radius: float, min_y: float, max_y: float) -> AABB:
	var side := maxf(0.0, radius) * 2.0
	return AABB(Vector3(center.x - radius, min_y, center.z - radius), Vector3(side, max_y - min_y, side))


func _shape_contains(shape: Dictionary, at: Vector3) -> bool:
	match str(shape.get("type", "")):
		"box":
			var raw_xf: Variant = shape.get("xf")
			var raw_box: Variant = shape.get("aabb")
			if not raw_xf is Transform3D or not raw_box is AABB:
				return false
			var xf := raw_xf as Transform3D
			var box := raw_box as AABB
			if not _finite_transform(xf) or not _finite_box(box):
				return false
			var local: Vector3 = xf.affine_inverse() * at
			var scale: Vector3 = xf.basis.get_scale().abs()
			var grow := Vector3(
				CURRENT_GROW / maxf(scale.x, 0.0001),
				CURRENT_GROW / maxf(scale.y, 0.0001),
				CURRENT_GROW / maxf(scale.z, 0.0001))
			return local.x >= box.position.x - grow.x and local.x <= box.end.x + grow.x \
				and local.y >= box.position.y - grow.y and local.y <= box.end.y + grow.y \
				and local.z >= box.position.z - grow.z and local.z <= box.end.z + grow.z
		"ring":
			var raw_center: Variant = shape.get("center")
			if not raw_center is Vector3:
				return false
			var center := raw_center as Vector3
			var radius := float(shape.get("radius", 0.0))
			var min_y := float(shape.get("min_y", 0.0))
			var max_y := float(shape.get("max_y", 0.0))
			if at.y < min_y - CURRENT_GROW or at.y > max_y + CURRENT_GROW:
				return false
			var dx := at.x - center.x
			var dz := at.z - center.z
			var reach := radius + CURRENT_GROW
			return dx * dx + dz * dz <= reach * reach
	return false


func _shape_volume(shape: Dictionary) -> float:
	match str(shape.get("type", "")):
		"box":
			var raw_xf: Variant = shape.get("xf")
			var raw_box: Variant = shape.get("aabb")
			if raw_xf is Transform3D and raw_box is AABB:
				return (raw_box as AABB).get_volume() * absf((raw_xf as Transform3D).basis.determinant())
		"ring":
			var radius := float(shape.get("radius", 0.0))
			var height := float(shape.get("max_y", 0.0)) - float(shape.get("min_y", 0.0))
			return PI * radius * radius * maxf(0.001, height)
	return INF


func _shape_center(shape: Dictionary) -> Vector3:
	match str(shape.get("type", "")):
		"box":
			var raw_xf: Variant = shape.get("xf")
			var raw_box: Variant = shape.get("aabb")
			if raw_xf is Transform3D and raw_box is AABB:
				return (raw_xf as Transform3D) * (raw_box as AABB).get_center()
		"ring":
			var raw_center: Variant = shape.get("center")
			if raw_center is Vector3:
				return raw_center as Vector3
	return Vector3.ZERO


func _cube(center: Vector3, half: float) -> AABB:
	return AABB(center - Vector3(half, half, half), Vector3(half * 2.0, half * 2.0, half * 2.0))


func _small_box(center: Vector3, half: float, height: float) -> AABB:
	return AABB(Vector3(center.x - half, center.y - 0.2, center.z - half), Vector3(half * 2.0, height, half * 2.0))


# --- Sources: locations ------------------------------------------------------------------------

func _collect_boxes(tree: SceneTree, origin: Vector3, limit: float) -> Array:
	var out: Array = []
	if not _show_boxes:
		return out
	if _layer_places or _layer_regions:
		for entry: Dictionary in PLACES.entries(tree):
			var kind := str(entry.get("kind", ""))
			var at := _vec3(entry.get("position"))
			if kind.begins_with("region"):
				if not _layer_regions:
					continue
				var region := LAYOUT.region(str(entry.id).trim_prefix("region:"))
				if region.is_empty():
					continue
				var footprint: Rect2 = LAYOUT.footprint(region)
				if not _rect_near(footprint, origin, limit):
					continue
				var region_box := _region_box(region, footprint)
				var region_entry := _make_entry(
					[_box_shape(Transform3D.IDENTITY, region_box)],
					COLOR_REGION, str(entry.get("label", entry.id)), "region", 2, 350.0)
				if not region_entry.is_empty() and _near_bounds(region_entry.bounds as AABB, origin, limit):
					out.append(region_entry)
			elif _layer_places:
				if Vector2(at.x - origin.x, at.z - origin.z).length() > limit + 30.0:
					continue
				if kind == PLACES.HOUSE_KIND:
					var house_entry := _make_entry(
						_house_shapes(entry, at),
						COLOR_HOUSE, str(entry.get("label", entry.id)), "house", 4, 24.0)
					if not house_entry.is_empty() and _near_bounds(house_entry.bounds as AABB, origin, limit):
						out.append(house_entry)
				else:
					var landmark_entry := _make_entry(
						_landmark_shapes(entry, at),
						COLOR_LANDMARK, str(entry.get("label", entry.id)), "landmark", 1, 55.0)
					if not landmark_entry.is_empty() and _near_bounds(landmark_entry.bounds as AABB, origin, limit):
						out.append(landmark_entry)
	if _layer_spots:
		_collect_hot_spots(tree, origin, limit, out)
	if _layer_life:
		_collect_life_places(tree, origin, limit, out)
	return out


func _make_entry(shapes: Array, color: Color, label: String, kind: String, priority: int, label_radius: float) -> Dictionary:
	var clean: Array = []
	for raw: Variant in shapes:
		if _shape_valid(raw):
			clean.append(raw)
	if clean.is_empty():
		return {}
	var bounds := _shape_bounds(clean[0] as Dictionary)
	for index in range(1, clean.size()):
		bounds = bounds.merge(_shape_bounds(clean[index] as Dictionary))
	if not _finite_box(bounds):
		return {}
	var label_top := bounds.end.y
	for raw: Variant in clean:
		var shape := raw as Dictionary
		if str(shape.get("type", "")) != "ring":
			continue
		var raw_center: Variant = shape.get("center")
		if raw_center is Vector3:
			label_top = maxf(label_top, (raw_center as Vector3).y + RING_LIFT + float(shape.get("radius", 0.0)))
	return {
		"shapes": clean, "bounds": bounds,
		"label_pos": Vector3(bounds.get_center().x, label_top + 0.35, bounds.get_center().z),
		"color": color, "label": _clip(label, 52), "kind": kind,
		"priority": priority, "label_radius": label_radius,
		"selectable": true, "label_color": COLOR_LABEL,
	}


func _house_shapes(entry: Dictionary, fallback: Vector3) -> Array:
	var shapes: Array = []
	var node: Variant = entry.get("node")
	if is_instance_valid(node) and node is Node3D and "floors" in node:
		var floors: Variant = (node as Node3D).get("floors")
		var floor_y: float = float((node as Node3D).get("floor_y")) if "floor_y" in node else 0.0
		var xf: Transform3D = (node as Node3D).global_transform
		if floors is Array and not (floors as Array).is_empty() and _finite_transform(xf) and is_finite(floor_y):
			var scale_y := maxf(xf.basis.get_scale().abs().y, 0.0001)
			var ceiling_y := floor_y + 3.4 / scale_y
			if "_ceiling_y" in node:
				var raw_ceiling: Variant = (node as Node3D).get("_ceiling_y")
				if raw_ceiling is float or raw_ceiling is int:
					var value := float(raw_ceiling)
					if is_finite(value) and value > floor_y + 0.01:
						ceiling_y = value
			for raw: Variant in floors:
				if not raw is Rect2:
					continue
				var rect := raw as Rect2
				if not rect.has_area():
					continue
				var local := AABB(
					Vector3(rect.position.x, floor_y, rect.position.y),
					Vector3(rect.size.x, ceiling_y - floor_y, rect.size.y))
				shapes.append(_box_shape(xf, local))
	if shapes.is_empty():
		shapes.append(_box_shape(Transform3D.IDENTITY, _small_box(fallback, 2.5, 3.2)))
	return shapes


func _landmark_shapes(entry: Dictionary, fallback: Vector3) -> Array:
	var node: Variant = entry.get("node")
	if is_instance_valid(node) and node is Node3D:
		var landmark := node as Node3D
		var id := landmark.get_instance_id()
		var cached: Variant = _mesh_box_cache.get(id)
		if cached is Array and (cached as Array).size() == 2 \
				and (cached as Array)[0] is WeakRef and ((cached as Array)[0] as WeakRef).get_ref() == node:
			var local_box: Variant = (cached as Array)[1]
			if local_box is AABB and _finite_box(local_box as AABB) and _finite_transform(landmark.global_transform):
				return [_box_shape(landmark.global_transform, local_box as AABB)]
		var local := _visual_local_box(landmark)
		if _finite_box(local):
			_mesh_box_cache[id] = [weakref(node), local]
			if _finite_transform(landmark.global_transform):
				return [_box_shape(landmark.global_transform, local)]
		else:
			_mesh_box_cache[id] = [weakref(node), AABB()]
	return [_box_shape(Transform3D.IDENTITY, _small_box(fallback, 2.5, 3.2))]


func _visual_local_box(node: Node3D) -> AABB:
	if not _finite_transform(node.global_transform):
		return AABB()
	var frame := node.global_transform
	var inverse := frame.affine_inverse()
	var items: Array = []
	if node is VisualInstance3D:
		items.append(node)
	items.append_array(node.find_children("*", "VisualInstance3D", true, false))
	var out := AABB()
	var has := false
	for item: Variant in items:
		if not item is VisualInstance3D:
			continue
		var visual := item as VisualInstance3D
		if not visual.is_inside_tree():
			continue
		var part := _box_world_bounds(inverse * visual.global_transform, visual.get_aabb())
		if not _finite_box(part) or maxf(part.size.x, maxf(part.size.y, part.size.z)) > 100.0:
			continue
		if not has:
			out = part
			has = true
		else:
			out = out.merge(part)
		if maxf(out.size.x, maxf(out.size.y, out.size.z)) > 160.0:
			return AABB()
	return out if has else AABB()


func _region_box(region: Dictionary, footprint: Rect2) -> AABB:
	var lowest := INF
	var highest := -INF
	if is_instance_valid(TERRAIN.instance) and footprint.has_area():
		for corner: Vector2 in [footprint.position, Vector2(footprint.end.x, footprint.position.y), Vector2(footprint.position.x, footprint.end.y), footprint.end, footprint.get_center()]:
			var h: float = TERRAIN.instance.height_at(Vector3(corner.x, 0.0, corner.y))
			if is_finite(h):
				lowest = minf(lowest, h)
				highest = maxf(highest, h)
	if not is_finite(lowest) or not is_finite(highest):
		var center_value: Variant = region.get("center")
		var center := _vec3(center_value, Vector3.ZERO)
		lowest = center.y
		highest = center.y
	var base := lowest - 2.0
	var top := maxf(highest + 12.0, base + 30.0)
	return AABB(Vector3(footprint.position.x, base, footprint.position.y), Vector3(maxf(1.0, footprint.size.x), top - base, maxf(1.0, footprint.size.y)))


func _collect_hot_spots(tree: SceneTree, origin: Vector3, limit: float, out: Array) -> void:
	for raw: Node in tree.get_nodes_in_group("pony_navigation"):
		if not raw is Node3D or not is_instance_valid(raw) or not raw.is_inside_tree():
			continue
		var layers: Variant = raw.get("layers")
		if layers == null or not "hot_spots" in layers:
			continue
		var spots: Variant = layers.get("hot_spots")
		if not spots is Array:
			continue
		var content: Variant = raw.get("_content")
		var frame: Node3D = raw as Node3D
		if is_instance_valid(content) and content is Node3D:
			frame = content as Node3D
		var frame_scale: Vector3 = frame.global_basis.get_scale().abs()
		var scale_h := maxf(maxf(frame_scale.x, frame_scale.z), 0.0001)
		for raw_spot: Variant in spots:
			if not raw_spot is Dictionary:
				continue
			var spot: Dictionary = raw_spot
			var raw_local: Variant = spot.get("pos")
			var local: Vector2 = raw_local if raw_local is Vector2 else Vector2.ZERO
			var world: Vector3 = frame.to_global(Vector3(local.x, 0.0, local.y))
			var raw_radius := float(spot.get("radius", 4.0))
			if not is_finite(raw_radius) or raw_radius <= 0.0:
				continue
			var radius := raw_radius * scale_h
			if not is_finite(radius) or radius <= 0.0:
				continue
			var ground := _ground_height(world.x, world.z, world.y)
			var center := Vector3(world.x, ground, world.z)
			var spot_label := str(spot.get("name", str(spot.get("id", "spot")).replace("_", " "))).strip_edges()
			if spot_label.is_empty():
				spot_label = "Spot"
			var spot_entry := _make_entry(
				[_ring_shape(center, radius, ground - 0.4, ground + 2.8)],
				COLOR_SPOT, spot_label, "spot", 0, 40.0)
			if not spot_entry.is_empty() and _near_bounds(spot_entry.bounds as AABB, origin, limit):
				out.append(spot_entry)


func _collect_life_places(tree: SceneTree, origin: Vector3, limit: float, out: Array) -> void:
	if not is_instance_valid(_game):
		return
	var life: Variant = _game.get("life")
	if not is_instance_valid(life) or not "core" in life:
		return
	var core: Variant = life.get("core")
	if core == null:
		return
	var state: Variant = core.get("state")
	if not state is Dictionary:
		return
	var places: Variant = (state as Dictionary).get("places")
	if not places is Dictionary:
		return
	for place_id: Variant in (places as Dictionary).keys():
		var row: Variant = (places as Dictionary)[place_id]
		if not row is Dictionary:
			continue
		var data := row as Dictionary
		var at := _vec3(data.get("position"))
		if not at.is_finite():
			continue
		var radius := float(data.get("radius", 2.0))
		if not is_finite(radius) or radius <= 0.0:
			radius = 2.0
		var active := bool(data.get("enabled", true))
		var label := _life_place_label(tree, str(place_id), data)
		if not active:
			label += " (inactive)"
		var life_color: Color = COLOR_LIFE if active else COLOR_LIFE_INACTIVE
		var life_entry := _make_entry(
			[_ring_shape(at, radius, at.y - 0.2, at.y + 2.6)],
			life_color, label, "life", 3, 28.0)
		if not active and not life_entry.is_empty():
			life_entry["selectable"] = false
			life_entry["label_color"] = COLOR_LIFE_INACTIVE
		if not life_entry.is_empty() and _near_bounds(life_entry.bounds as AABB, origin, limit):
			out.append(life_entry)


func _near_bounds(box: AABB, point: Vector3, limit: float) -> bool:
	var nearest := Vector3(
		clampf(point.x, box.position.x, box.end.x),
		clampf(point.y, box.position.y, box.end.y),
		clampf(point.z, box.position.z, box.end.z))
	return point.distance_to(nearest) <= limit


func _rect_near(rect: Rect2, point: Vector3, limit: float) -> bool:
	var dx := maxf(0.0, maxf(rect.position.x - point.x, point.x - rect.end.x))
	var dz := maxf(0.0, maxf(rect.position.y - point.z, point.z - rect.end.y))
	return Vector2(dx, dz).length() <= limit


func _ground_height(x: float, z: float, fallback := 0.0) -> float:
	if is_instance_valid(TERRAIN.instance):
		var h: float = TERRAIN.instance.height_at(Vector3(x, 0.0, z))
		if is_finite(h):
			return h
	return fallback


# --- Sources: per-pony AI state -----------------------------------------------------------------

func _collect_ponies(tree: SceneTree, origin: Vector3, limit: float) -> Array:
	var out: Array = []
	for raw: Node in tree.get_nodes_in_group("sim_ponies"):
		if not raw is Node3D or not is_instance_valid(raw) or not raw.is_inside_tree() or raw.is_queued_for_deletion():
			continue
		var pony := raw as Node3D
		if pony.global_position.distance_to(origin) > limit:
			continue
		var info := _pony_info(tree, _game, pony, _show_goals)
		if info.is_empty():
			continue
		out.append({"text": info.label, "pos": info.pos, "color": info.color, "goals": info.goals})
	return out


func _pony_info(tree: SceneTree, game: Node, pony: Node3D, include_goals := true) -> Dictionary:
	var identity: Variant = pony.get("identity")
	var id := ""
	var name := ""
	if identity != null:
		if "id" in identity:
			id = str(identity.get("id"))
		if "display_name" in identity:
			name = str(identity.get("display_name"))
	if id.is_empty():
		id = str(pony.get_meta("relationship_id", pony.name))
	if name.is_empty():
		name = NAMES.display_name(id, id.replace("_", " ").capitalize())
	var pos := pony.global_position
	if not pos.is_finite():
		return {}
	var belief := _belief_info(tree, game, id, pos)
	var here := _nearest_place(tree, pos, HERE_METRES)
	var day: Dictionary = _day_info(game, tree, id) if include_goals else {}
	var life: Dictionary = _life_info(game, tree, id) if include_goals else {}
	var nav: Dictionary = _nav_info(tree, pony) if include_goals else {}
	var ai: Dictionary = _ai_info(game, tree, id) if include_goals else {}
	var schedule: Dictionary = _schedule_info(pony) if include_goals else {}
	if not day.is_empty() and not (day.target as Vector3).is_finite() and str(nav.get("owner", "")) == "day:" + id:
		day.target = nav.get("target", Vector3.INF)
	if not life.is_empty() and not (life.target as Vector3).is_finite() and str(nav.get("owner", "")).begins_with("life:"):
		life.target = nav.get("target", Vector3.INF)
	if not ai.is_empty() and not (ai.target as Vector3).is_finite() and str(nav.get("owner", "")) == str(ai.get("id", "")):
		ai.target = nav.get("target", Vector3.INF)
	var lines: Array[String] = [name, _clip(str(belief.line), 56)]
	if not str(here.get("label", "")).is_empty():
		lines.append("at: " + _clip(str(here.get("label", "")), 40))
	if include_goals:
		for part: Dictionary in [day, life, ai, nav, schedule]:
			if part.is_empty() or str(part.get("line", "")) == "" or not bool(part.get("active", true)):
				continue
			lines.append(_clip(str(part.line), PONY_LINE_CHARS))
	var goals: Array = []
	for pair: Array in [[day, COLOR_DAY], [life, COLOR_LIFE_GOAL], [ai, COLOR_AI]]:
		var part: Dictionary = pair[0]
		if part.is_empty():
			continue
		var target: Vector3 = part.get("target", Vector3.INF)
		if target.is_finite():
			goals.append({"target": target, "color": pair[1]})
	var nav_target: Vector3 = nav.get("target", Vector3.INF) if include_goals else Vector3.INF
	if nav_target.is_finite():
		var duplicate := false
		for goal: Dictionary in goals:
			if (goal.target as Vector3).distance_to(nav_target) < 1.5:
				duplicate = true
				break
		if not duplicate:
			goals.append({"target": nav_target, "color": COLOR_NAV})
	# What the living world record says about her, useful in dump.
	var resident_detail := ""
	if include_goals and is_instance_valid(game):
		var life_node: Variant = game.get("life")
		if is_instance_valid(life_node) and "core" in life_node:
			var core: Variant = life_node.get("core")
			if core != null:
				var state: Variant = core.get("state")
				if state is Dictionary:
					var residents: Variant = (state as Dictionary).get("residents")
					if residents is Dictionary and (residents as Dictionary).has(id):
						var resident: Dictionary = (residents as Dictionary)[id]
						resident_detail = "life record: paused=%s region=%s place=%s last_reason=%s journey=%s" % [
							str(resident.get("paused", false)), str(resident.get("region", "")), str(resident.get("place", "")),
							str(resident.get("last_reason", "")), str(resident.get("journey", {}))]
	return {
		"id": id, "name": name, "pos": pos, "belief": belief, "here": here,
		"day": day, "life": life, "ai": ai, "nav": nav, "schedule": schedule,
		"goals": goals, "resident_detail": resident_detail,
		"label": "\n".join(PackedStringArray(lines)),
		"color": COLOR_MISMATCH if bool(belief.get("mismatch", false)) else COLOR_LABEL,
	}


func _belief_info(tree: SceneTree, game: Node, id: String, pos: Vector3) -> Dictionary:
	var live_region: Dictionary = AWARENESS.place_at(pos)
	var home := HOUSE.at(tree, pos)
	var live_house_id := ""
	var live_house_label := ""
	var live_house_text := ""
	if home != null:
		live_house_id = str(home.call("place_id")) if home.has_method("place_id") else ""
		var home_entry: Dictionary = PLACES.find(tree, live_house_id) if not live_house_id.is_empty() else {}
		live_house_label = str(home_entry.get("label", home.call("label") if home.has_method("label") else live_house_id))
		var live_region_text := _region_text(live_region)
		live_house_text = "inside " + live_house_label + (" (" + live_region_text + ")" if not live_region_text.is_empty() else "")
	var live_phrase := live_house_text if not live_house_text.is_empty() else _region_text(live_region)
	if live_phrase.is_empty():
		live_phrase = "unknown"
	var awareness: Variant = game.get("awareness") if is_instance_valid(game) else null
	var director: Variant = game.get("director") if is_instance_valid(game) else null
	if is_instance_valid(director) and "awareness" in director:
		awareness = director.get("awareness")
	var observation: Dictionary = {}
	if is_instance_valid(awareness):
		var all: Variant = awareness.get("_observations")
		if all is Dictionary and (all as Dictionary).get(id) is Dictionary:
			observation = (all as Dictionary)[id]
	if observation.is_empty():
		var no_sample := "thinks: (no awareness sample)  live: " + live_phrase
		return {"line": no_sample, "detail": "live: %s; no cached awareness observation" % _live_detail(live_region, live_house_id, live_house_label), "mismatch": false, "stale": false}
	var now := _now(director)
	var age := maxf(0.0, now - float(observation.get("time", now)))
	var observed_place: Variant = observation.get("place", {})
	var thought := "unknown"
	var mismatch := false
	var observed_id := ""
	var observed_inside := false
	if observed_place is Dictionary and not (observed_place as Dictionary).is_empty():
		var place: Dictionary = observed_place
		observed_id = str(place.get("id", ""))
		observed_inside = bool(place.get("inside", false))
		thought = _region_text(place)
		if observed_id != str(live_region.get("id", "")) or observed_inside != bool(live_region.get("inside", false)):
			mismatch = true
	var thought_house := str(observation.get("house_id", ""))
	if not thought_house.is_empty():
		var entry: Dictionary = PLACES.find(tree, thought_house)
		var house_label := str(entry.get("label", thought_house))
		thought = "inside " + house_label + (" (" + thought + ")" if thought != "" and thought != "unknown" else "")
		if thought_house != live_house_id:
			mismatch = true
	if thought == "" or thought == "unknown":
		thought = str(observation.get("cover", "unknown"))
	var stale := age >= 2.0
	var line := "thinks: " + thought
	if stale:
		line += " (%.0fs old)" % age
	if mismatch:
		line += "  != live: " + live_phrase
	var detail := "live: %s; observation %.1fs old: place=%s inside=%s house=%s space=%s cover=%s ground=%s footing=%s" % [
		_live_detail(live_region, live_house_id, live_house_label), age, observed_id, str(observed_inside),
		thought_house if not thought_house.is_empty() else "-", str(observation.get("space_type", "")),
		str(observation.get("cover", "")), str(observation.get("ground", "")), str(observation.get("footing", ""))]
	return {"line": line, "detail": detail, "mismatch": mismatch, "stale": stale, "age": age, "live": live_phrase, "thought": thought}


func _live_detail(region: Dictionary, house_id: String, house_label: String) -> String:
	var text := _region_text(region)
	if not house_id.is_empty():
		text = "inside %s (%s) [%s]" % [house_label, text, house_id]
	return text if not text.is_empty() else "unknown"


func _region_text(region: Dictionary) -> String:
	if region.is_empty():
		return ""
	var name := str(region.get("name", region.get("id", "?")))
	if bool(region.get("inside", false)):
		return "in " + name
	if "distance" in region:
		return "%.0f m outside %s" % [float(region.get("distance", 0.0)), name]
	return name


func _now(director: Variant) -> float:
	if is_instance_valid(director) and director.has_method("_now"):
		return float(director.call("_now"))
	return Time.get_ticks_msec() / 1000.0


func _day_info(game: Node, tree: SceneTree, id: String) -> Dictionary:
	var runner: Node = tree.get_first_node_in_group("day_runner")
	if not is_instance_valid(runner):
		return {}
	var cards: Variant = runner.get("cards")
	if not cards is Dictionary or not (cards as Dictionary).has(id):
		return {}
	var card: Variant = (cards as Dictionary)[id]
	if not card is Dictionary or (card as Dictionary).is_empty():
		return {}
	var steps: Variant = (card as Dictionary).get("steps", [])
	if not steps is Array or (steps as Array).is_empty():
		return {}
	var index := int((card as Dictionary).get("index", 0))
	if index < 0 or index >= (steps as Array).size():
		return {}
	var step: Dictionary = (steps as Array)[index]
	var running: bool = (card as Dictionary).get("action") != null
	var text := str(runner.call("_text", step)) if runner.has_method("_text") else ""
	if text.is_empty():
		text = str(step.get("action", "?")) + " " + str(step.get("target", ""))
	var target_id := str(step.get("target", ""))
	var target := _resolve_goal_point(game, tree, id, target_id)
	var line := "day [%s]: %s" % ["now" if running else "next", _clip(text, 86)]
	var detail := "day card %s/%s %s [%s] target=%s -> %s (start %.2f, until %.2f, sidetracked=%s)" % [
		str(index + 1), str((steps as Array).size()), str(step.get("action", "")), str(step.get("handler", "")),
		target_id, str(step.get("target", "")), float(step.get("start", 0.0)), float(step.get("until", 0.0)),
		str((card as Dictionary).get("sidetracked", false))]
	return {"line": line, "detail": detail, "target": target, "target_id": target_id}


func _resolve_goal_point(game: Node, tree: SceneTree, id: String, target: String) -> Vector3:
	if target.is_empty():
		return Vector3.INF
	if target == "home":
		var population: Variant = game.get("population")
		if is_instance_valid(population) and population.has_method("home_house"):
			var house: Variant = population.call("home_house", id)
			if house is Node3D and is_instance_valid(house) and house.has_method("center"):
				return (house as Node3D).call("center") as Vector3
		return Vector3.INF
	var point: Vector3 = PLACES.resolve(tree, target)
	if point.is_finite():
		return point
	if target.contains(":"):
		return Vector3.INF
	var node := _pony_node(tree, target)
	if node != null:
		return node.global_position
	return Vector3.INF


func _life_info(game: Node, tree: SceneTree, id: String) -> Dictionary:
	if not is_instance_valid(game):
		return {}
	var life: Variant = game.get("life")
	if not is_instance_valid(life) or not "core" in life:
		return {}
	var core: Variant = life.get("core")
	if core == null or not core.has_method("intent"):
		return {}
	var intent: Variant = core.call("intent", id)
	if not intent is Dictionary or (intent as Dictionary).is_empty():
		return {}
	var row: Dictionary = intent
	var kind := str(row.get("kind", ""))
	var stage := str(row.get("stage", ""))
	var place_id := str(row.get("place", ""))
	var target: Vector3 = row.get("target", Vector3.INF) if row.get("target") is Vector3 else Vector3.INF
	var place_row: Variant = null
	var core_state: Variant = core.get("state")
	if core_state is Dictionary:
		var places: Variant = (core_state as Dictionary).get("places")
		if places is Dictionary and (places as Dictionary).has(place_id):
			place_row = (places as Dictionary)[place_id]
	var label := _life_place_label(tree, place_id, place_row)
	var members: Array = row.get("members", []) if row.get("members") is Array else []
	var line := "life: %s -> %s [%s]" % [kind, _clip(label, 44), stage]
	var detail := "living world: kind=%s stage=%s place=%s target=(%.1f, %.1f, %.1f) members=%s" % [
		kind, stage, place_id, target.x, target.y, target.z, str(members)]
	return {"line": line, "detail": detail, "target": target, "place": place_id}


func _ai_info(game: Node, tree: SceneTree, id: String) -> Dictionary:
	if not is_instance_valid(game):
		return {}
	var director: Variant = game.get("director")
	if not is_instance_valid(director):
		return {}
	var actions: Variant = director.get("actions")
	if not is_instance_valid(actions):
		return {}
	var executors: Variant = actions.get("executors")
	if not executors is Dictionary:
		return {}
	var executor: Variant = (executors as Dictionary).get(id)
	if not is_instance_valid(executor):
		return {}
	var movement: Variant = executor.get("movement")
	if not movement is Dictionary or (movement as Dictionary).is_empty():
		return {}
	var row: Dictionary = movement
	var kind := str(row.get("type", ""))
	var location_id := str(row.get("location_id", ""))
	var target_id := str(row.get("target_id", ""))
	var target := Vector3.INF
	var label := ""
	if not location_id.is_empty():
		target = PLACES.resolve(tree, location_id)
		label = _place_label(tree, location_id)
	elif not target_id.is_empty():
		label = target_id
		var node := _target_node(game, tree, target_id)
		if node != null:
			target = node.global_position
	if label.is_empty():
		label = location_id if not location_id.is_empty() else kind
	var status := str(row.get("status", ""))
	var line := "ai: %s %s%s" % [kind, _clip(label, 44), (" [" + status + "]") if not status.is_empty() else ""]
	var detail := "model action: id=%s type=%s location_id=%s target_id=%s status=%s" % [
		str(row.get("id", "")), kind, location_id if not location_id.is_empty() else "-",
		target_id if not target_id.is_empty() else "-", status if not status.is_empty() else "accepted"]
	return {"line": line, "detail": detail, "target": target, "id": str(row.get("id", ""))}


func _nav_info(tree: SceneTree, pony: Node3D) -> Dictionary:
	var nav: Node = pony.get_node_or_null("Navigator")
	if nav == null:
		return {}
	var owner := str(nav.get("command_owner"))
	var state_index := int(nav.get("state")) if "state" in nav else 0
	var state_name := str(NAV_STATES[clampi(state_index, 0, NAV_STATES.size() - 1)])
	var reason := str(nav.get("reason"))
	var has_target := bool(nav.get("_has_target")) if "_has_target" in nav else false
	var target := Vector3.INF
	var home_label := ""
	var house_active := false
	var house_travel: Variant = nav.get("house_travel")
	if is_instance_valid(house_travel) and house_travel.has_method("active") and bool(house_travel.call("active")):
		house_active = true
		var goal: Variant = house_travel.get("goal")
		if goal is Vector3 and (goal as Vector3).is_finite():
			target = goal as Vector3
		var home: Variant = house_travel.get("home")
		if home is Node3D and is_instance_valid(home):
			if home.has_method("place_id"):
				home_label = _place_label(tree, str(home.call("place_id")))
			if home_label.is_empty() and home.has_method("label"):
				home_label = str(home.call("label"))
	if not target.is_finite():
		for key: String in ["_journey_goal", "_live_goal"]:
			var value: Variant = nav.get(key)
			if value is Vector3 and (value as Vector3).is_finite():
				target = value as Vector3
				break
	if not target.is_finite() and has_target:
		var raw: Variant = nav.get("target")
		if raw is Vector3 and (raw as Vector3).is_finite():
			target = raw as Vector3
	var spot := str(nav.get("_spot")) if "_spot" in nav else ""
	var destination := ""
	if not home_label.is_empty():
		destination = home_label
	elif not spot.is_empty() and has_target:
		destination = spot
	elif target.is_finite():
		var nearest := _nearest_place(tree, target, 12.0)
		destination = str(nearest.get("label", "")) if not nearest.is_empty() else "(%.0f, %.0f)" % [target.x, target.z]
	var owner_short := _short_owner(owner)
	var line := "nav: "
	if not owner_short.is_empty():
		line += owner_short + " "
	line += "[" + state_name + "] -> " + _clip(destination if not destination.is_empty() else "-", 44)
	if not reason.is_empty() and state_name not in ["MOVING", "ARRIVED", "IDLE"]:
		line += " " + _clip(reason, 30)
	var detail := "navigator: owner=%s state=%s reason=%s has_target=%s house_travel=%s dest=(%.1f, %.1f, %.1f) spot=%s" % [
		owner if not owner.is_empty() else "-", state_name, reason if not reason.is_empty() else "-", str(has_target),
		str(house_active), target.x if target.is_finite() else NAN, target.y if target.is_finite() else NAN,
		target.z if target.is_finite() else NAN, spot if not spot.is_empty() else "-"]
	var drawable := target.is_finite() and (has_target or house_active or state_name in ["MOVING", "WAITING"])
	return {"line": line, "detail": detail, "target": target if drawable else Vector3.INF, "owner": owner, "state": state_name, "reason": reason,
		"active": drawable or state_name not in ["IDLE", "ARRIVED"]}


func _schedule_info(pony: Node3D) -> Dictionary:
	var schedule: Node = pony.get_node_or_null("Schedule")
	if schedule == null:
		return {}
	var location := str(schedule.get("location_id"))
	if location.is_empty():
		return {}
	var activity := str(schedule.get("activity"))
	var active := schedule.is_physics_processing() if schedule.has_method("is_physics_processing") else true
	var line := "sched%s: %s" % ["" if active else " (off)", _clip((activity + " -> " if not activity.is_empty() else "") + location, 64)]
	var detail := "legacy schedule: location_id=%s activity=%s physics_processing=%s" % [location, activity if not activity.is_empty() else "-", str(active)]
	return {"line": line, "detail": detail, "location": location, "active": active}


func _short_owner(owner: String) -> String:
	if owner.is_empty():
		return ""
	var head := owner.get_slice(":", 0)
	if head in ["day", "life", "social", "bond", "leisure", "resume_follow"]:
		return head
	return head.left(18)


# --- Sources: helpers --------------------------------------------------------------------------

func _nearest_place(tree: SceneTree, at: Vector3, maximum: float) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := maximum
	for entry: Dictionary in PLACES.entries(tree):
		if str(entry.get("kind", "")).begins_with("region"):
			continue
		var point := _vec3(entry.get("position"))
		if not point.is_finite():
			continue
		var distance := Vector2(point.x - at.x, point.z - at.z).length()
		if distance < best_distance:
			best_distance = distance
			best = {"id": str(entry.get("id", "")), "label": str(entry.get("label", entry.get("id", ""))), "distance": distance}
	return best


func _place_label(tree: SceneTree, id: String) -> String:
	if id.is_empty():
		return ""
	var entry: Dictionary = PLACES.find(tree, id)
	if not entry.is_empty():
		return str(entry.get("label", id))
	return id


func _life_place_label(tree: SceneTree, id: String, row: Variant = null) -> String:
	if id.is_empty():
		return "?"
	var entry: Dictionary = PLACES.find(tree, id)
	if not entry.is_empty():
		var direct_label := str(entry.get("label", ""))
		if not direct_label.is_empty():
			return direct_label
	var cut := id.find(":")
	if cut > 0:
		var tail := id.substr(cut + 1)
		entry = PLACES.find(tree, tail)
		if not entry.is_empty():
			var tail_label := str(entry.get("label", ""))
			if not tail_label.is_empty():
				return tail_label
	var row_tags: Array = []
	var row_region := ""
	if row is Dictionary:
		var tags: Variant = (row as Dictionary).get("tags")
		if tags is Array:
			row_tags = tags
		row_region = str((row as Dictionary).get("region", ""))
	if id.begins_with("house:"):
		var owners: Array[String] = []
		for tag: Variant in row_tags:
			var text := str(tag)
			if not text.begins_with("home:"):
				continue
			var pony_id := text.trim_prefix("home:")
			if pony_id.is_empty():
				continue
			var pony_name := NAMES.display_name(pony_id, pony_id.replace("_", " ").capitalize())
			if not pony_name.is_empty() and not pony_name in owners:
				owners.append(pony_name)
		if owners.is_empty():
			return "Vacant house"
		return " and ".join(owners) + "'s house"
	var anchor_at := id.find(":anchor:")
	if anchor_at >= 0:
		var pony_id := id.substr(anchor_at + ":anchor:".length())
		if not pony_id.is_empty():
			var pony_name := NAMES.display_name(pony_id, pony_id.replace("_", " ").capitalize())
			return pony_name + " home anchor"
	var outdoor_at := id.find(":outdoor:")
	if outdoor_at >= 0:
		var region_id := id.left(outdoor_at)
		if region_id.is_empty():
			region_id = row_region
		var region_name := _region_name(region_id)
		return (region_name if not region_name.is_empty() else "Living-world") + " outdoor spot"
	return _unknown_life_label(id, row)


func _region_name(region_id: String) -> String:
	if region_id.is_empty():
		return ""
	var region: Dictionary = LAYOUT.region(region_id)
	var name := str(region.get("name", "")).strip_edges()
	if not name.is_empty():
		return name
	return region_id.replace("_", " ").capitalize()


func _unknown_life_label(id: String, row: Variant) -> String:
	var region_id := ""
	var cut := id.find(":")
	if cut > 0:
		var tail := id.substr(cut + 1)
		if tail.find(":") < 0:
			var pretty := tail.replace("_", " ").strip_edges().capitalize()
			if not pretty.is_empty():
				return pretty
		region_id = id.left(cut)
	elif row is Dictionary:
		region_id = str((row as Dictionary).get("region", ""))
	var region_name := _region_name(region_id)
	if not region_name.is_empty():
		return region_name + " place"
	return "Living-world place"


func _pony_node(tree: SceneTree, id: String) -> Node3D:
	for raw: Node in tree.get_nodes_in_group("sim_ponies"):
		if not raw is Node3D or not is_instance_valid(raw):
			continue
		var identity: Variant = raw.get("identity")
		if identity != null and "id" in identity and str(identity.get("id")) == id:
			return raw as Node3D
		if str(raw.get_meta("relationship_id", "")) == id:
			return raw as Node3D
	return null


func _target_node(game: Node, tree: SceneTree, id: String) -> Node3D:
	if id == "player":
		var player: Variant = game.get("player")
		return player as Node3D if player is Node3D and is_instance_valid(player) else null
	var director: Variant = game.get("director")
	if is_instance_valid(director):
		var characters: Variant = director.get("characters")
		if characters is Dictionary and (characters as Dictionary).has(id):
			var row: Variant = (characters as Dictionary)[id]
			if row is Dictionary and (row as Dictionary).get("node") is Node3D:
				var node: Variant = (row as Dictionary)["node"]
				if is_instance_valid(node):
					return node as Node3D
	var found := _pony_node(tree, id)
	if found != null:
		return found
	return null


func _vec3(value: Variant, fallback := Vector3.INF) -> Vector3:
	if value is Vector3:
		return value as Vector3
	if value is Array and (value as Array).size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _clip(text: String, limit: int) -> String:
	var clean := text.replace("\n", " ").strip_edges()
	if clean.length() <= limit:
		return clean
	return clean.left(maxi(1, limit - 1)) + "…"
