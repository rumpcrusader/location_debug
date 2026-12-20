extends SceneTree
## Headless check that the console extension adds `locdebug` and forwards other commands.
##   XDG_DATA_HOME=/tmp/xdg-locdebug godot --headless --xr-mode off --path ../.. \
##       --script res://mods/location_debug/tests/test_console.gd -- --mod-src location_debug

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[location-debug] PASS ", text)
	else:
		_failures += 1
		print("[location-debug] FAIL ", text)


func _row_texts(rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		if row is Dictionary:
			out.append(str((row as Dictionary).get("text", "")))
	return out


func run() -> void:
	var mods: Node = root.get_node_or_null("Mods")
	_check(mods != null, "Mods autoload is present")
	if mods == null:
		print("LOCATION_DEBUG_FAIL %d" % (_failures + 1))
		quit(1)
		return
	var entry: Node = mods.get_node_or_null("location_debug")
	_check(entry != null, "source entry is running")
	var console_script: Script = load("res://world/debug/command_console.gd")
	var console: Node = console_script.new() if console_script != null else null
	if console != null:
		root.add_child(console)

	# Console extension grammar, independent of Chat Commands.
	var status_reply: String = str(await console.execute("locdebug")) if console != null else ""
	_check(status_reply.contains("Location Debug: off"), "bare locdebug reports status without toggling")
	var status_again: String = str(await console.execute("locdebug")) if console != null else ""
	_check(status_again.contains("Location Debug: off"), "repeated bare locdebug stays off")
	var on_reply: String = str(await console.execute("locdebug true")) if console != null else ""
	_check(on_reply.contains("No world is open."), "locdebug true refuses without a world")
	var off_reply: String = str(await console.execute("locdebug false")) if console != null else ""
	_check(off_reply.contains("Location Debug: off"), "locdebug false reports status")
	var layer_reply: String = str(await console.execute("locdebug layer places")) if console != null else ""
	_check(layer_reply.contains("places=off") and layer_reply.contains("Location Debug: off"), "locdebug layer toggles one layer")
	var layer_back: String = str(await console.execute("locdebug layer places")) if console != null else ""
	_check(layer_back.contains("places=on"), "locdebug layer can restore the layer")
	var bad_layer: String = str(await console.execute("locdebug layer nope")) if console != null else ""
	_check(bad_layer.contains("Usage: locdebug layer"), "locdebug layer rejects an unknown layer")
	var missing_layer: String = str(await console.execute("locdebug layer")) if console != null else ""
	_check(missing_layer.contains("Usage: locdebug layer"), "locdebug layer without a value reports usage")
	var radius_reply: String = str(await console.execute("locdebug radius 40")) if console != null else ""
	_check(radius_reply.contains("radius=40 m"), "locdebug radius updates radius")
	var bad_radius: String = str(await console.execute("locdebug radius nope")) if console != null else ""
	_check(bad_radius.contains("Usage: locdebug radius"), "locdebug radius rejects a non-number")
	var missing_radius: String = str(await console.execute("locdebug radius")) if console != null else ""
	_check(missing_radius.contains("Usage: locdebug radius"), "locdebug radius without a value reports usage")
	var dump_reply: String = str(await console.execute("locdebug dump")) if console != null else ""
	_check(dump_reply.contains("No world is open."), "locdebug dump refuses without a world")
	var dump_filter_reply: String = str(await console.execute("locdebug dump test_pony")) if console != null else ""
	_check(dump_filter_reply.contains("No world is open."), "locdebug dump with a filter refuses without a world")
	var old_status: String = str(await console.execute("locdebug status")) if console != null else ""
	_check(old_status.contains("Usage: locdebug") and old_status.contains("layer"), "old status syntax is rejected with new usage")
	var old_on: String = str(await console.execute("locdebug on")) if console != null else ""
	_check(old_on.contains("Usage: locdebug") and old_on.contains("true"), "old on syntax is rejected with new usage")
	var old_set_layer: String = str(await console.execute("locdebug set layer places")) if console != null else ""
	_check(old_set_layer.contains("Usage: locdebug") and old_set_layer.contains("layer"), "old set layer syntax is rejected with new usage")
	var old_set_radius: String = str(await console.execute("locdebug set radius 40")) if console != null else ""
	_check(old_set_radius.contains("Usage: locdebug") and old_set_radius.contains("radius"), "old set radius syntax is rejected with new usage")
	var help_reply: String = str(await console.execute("help")) if console != null else ""
	_check(help_reply.contains("spawn"), "help forwards the base console commands")
	var help_lines := 0
	for raw_line: String in help_reply.split("\n"):
		var line := raw_line.strip_edges()
		if line.begins_with("locdebug ") and line.contains(" — "):
			help_lines += 1
	_check(help_lines == 4, "help lists four locdebug command lines")
	_check(help_reply.contains("locdebug [true|false] —") and help_reply.contains("locdebug layer <") and help_reply.contains("locdebug radius <") and help_reply.contains("locdebug dump [pony] —"), "help includes all four locdebug forms")
	var forwarded: String = str(await console.execute("not_a_command")) if console != null else ""
	_check(forwarded.contains("Unknown command"), "other console commands still reach the game console")

	if mods.is_active("chat_commands"):
		var commands_script: Script = load("res://mods/chat_commands/commands.gd")
		_check(commands_script != null, "chat_commands commands script loads when active")
		if commands_script != null and console != null:
			var registered := bool(entry.get("_chat_registered")) and bool(commands_script.is_registered("locdebug"))
			if registered:
				var root_reply: Variant = await commands_script.execute([], "/locdebug", console, Vector3.ZERO, true)
				_check(str(root_reply).contains("Location Debug: off"), "chat_commands /locdebug reports status")
				var no_toggle: Variant = await commands_script.execute([], "/locdebug", console, Vector3.ZERO, true)
				_check(str(no_toggle).contains("Location Debug: off"), "chat_commands /locdebug status does not toggle")
				var on_command_reply: Variant = await commands_script.execute([], "/locdebug true", console, Vector3.ZERO, true)
				_check(str(on_command_reply).contains("No world is open."), "chat_commands /locdebug true refuses without a world")
				var off_command_reply: Variant = await commands_script.execute([], "/locdebug false", console, Vector3.ZERO, true)
				_check(str(off_command_reply).contains("Location Debug: off"), "chat_commands /locdebug false reports status")
				var chat_layer: Variant = await commands_script.execute([], "/locdebug layer places", console, Vector3.ZERO, true)
				_check(str(chat_layer).contains("places=off") and str(chat_layer).contains("Location Debug: off"), "chat_commands /locdebug layer toggles one layer")
				await commands_script.execute([], "/locdebug layer places", console, Vector3.ZERO, true)
				var chat_radius: Variant = await commands_script.execute([], "/locdebug radius 40", console, Vector3.ZERO, true)
				_check(str(chat_radius).contains("radius=40 m"), "chat_commands /locdebug radius updates radius")
				var bad_choice: Variant = await commands_script.execute([], "/locdebug layer nope", console, Vector3.ZERO, true)
				_check(str(bad_choice).contains("Expected one of") and str(bad_choice).contains("boxes"), "chat_commands validates layer choices")
				var bad_number: Variant = await commands_script.execute([], "/locdebug radius nope", console, Vector3.ZERO, true)
				_check(str(bad_number).contains("Expected a number"), "chat_commands validates radius numbers")
				var old_syntax: Variant = await commands_script.execute([], "/locdebug set layer places", console, Vector3.ZERO, true)
				_check(str(old_syntax).contains("Unknown subcommand"), "chat_commands rejects old set layer syntax")
				var old_status_syntax: Variant = await commands_script.execute([], "/locdebug status", console, Vector3.ZERO, true)
				_check(str(old_status_syntax).contains("Unknown subcommand"), "chat_commands rejects old status syntax")
				var chat_dump_all: Variant = await commands_script.execute([], "/locdebug dump", console, Vector3.ZERO, true)
				_check(str(chat_dump_all).contains("No world is open."), "chat_commands /locdebug dump default reaches dump")
				var raw_ids: Variant = console.call("pony_ids")
				var ids: Array = raw_ids if raw_ids is Array else []
				var sample_id := str(ids[0]) if not ids.is_empty() else ""
				_check(not sample_id.is_empty(), "console provides pony ids for dump and completion")
				if not sample_id.is_empty():
					var chat_dump_filtered: Variant = await commands_script.execute([], "/locdebug dump " + sample_id, console, Vector3.ZERO, true)
					_check(str(chat_dump_filtered).contains("No world is open."), "chat_commands /locdebug dump accepts a pony id")

				var branch_rows: Array = commands_script.suggestions([], "/locdebug ", console, Vector3.ZERO, true)
				_check(_row_texts(branch_rows) == ["true", "false", "layer", "radius", "dump"], "chat_commands suggests locdebug branches in order")
				var layer_rows: Array = commands_script.suggestions([], "/locdebug layer ", console, Vector3.ZERO, true)
				_check(_row_texts(layer_rows) == ["boxes", "places", "regions", "spots", "life", "goals", "labels"], "chat_commands completes locdebug layer choices")
				var expected_ids: Array = []
				var seen_ids: Dictionary = {}
				for raw_id: Variant in ids:
					var id_text := str(raw_id)
					if id_text.is_empty() or seen_ids.has(id_text):
						continue
					seen_ids[id_text] = true
					expected_ids.append(id_text)
				expected_ids.sort()
				var pony_rows: Array = commands_script.suggestions([], "/locdebug dump ", console, Vector3.ZERO, true)
				_check(_row_texts(pony_rows) == expected_ids, "chat_commands completes pony ids for dump")
				if not sample_id.is_empty():
					var prefix := sample_id.left(2)
					var filtered_rows: Array = commands_script.suggestions([], "/locdebug dump " + prefix, console, Vector3.ZERO, true)
					var expected_filtered: Array = []
					for id_text: String in expected_ids:
						if id_text.to_lower().begins_with(prefix.to_lower()):
							expected_filtered.append(id_text)
					_check(_row_texts(filtered_rows) == expected_filtered, "chat_commands filters pony completion by prefix")

				var cmd_help: Variant = await commands_script.execute([], "/help locdebug", console, Vector3.ZERO, true)
				var help_string := str(cmd_help)
				_check(help_string.contains("/locdebug [true|false|layer|radius|dump] …"), "chat_commands /help shows locdebug root usage")
				_check(help_string.contains("(empty)") and help_string.contains("\n  true\n") and help_string.contains("\n  false\n"), "chat_commands /help shows locdebug empty and boolean branch rows")
				_check(help_string.contains("  layer <boxes|places|regions|spots|life|goals|labels>") and help_string.contains("  radius <metres>") and help_string.contains("  dump [pony]"), "chat_commands /help shows layer, radius and dump usage")

				var command_rows: Array = commands_script.suggestions([], "/locd", console, Vector3.ZERO, true)
				var hint_ok := false
				for raw_row: Variant in command_rows:
					if raw_row is Dictionary:
						var row: Dictionary = raw_row
						if str(row.get("value", "")) == "/locdebug ":
							var hint := str(row.get("hint", ""))
							hint_ok = hint.begins_with("location") and hint != "legacy"
				_check(hint_ok, "chat_commands suggestions use a location_debug source hint")
			else:
				print("[location-debug] SKIP chat_commands registration was not accepted; checking legacy console fallback")
				var help_text: String = str(await console.execute("help"))
				var entries: Array = commands_script.parse_help(help_text, console)
				var found := false
				var usage := ""
				for raw_entry: Variant in entries:
					if raw_entry == null:
						continue
					if str(raw_entry.name).to_lower() == "locdebug":
						found = true
						usage = str(raw_entry.usage)
				_check(found and usage.begins_with("locdebug "), "legacy chat_commands parses locdebug from console help")
				if found:
					var legacy_status: Variant = await commands_script.execute(entries, "/locdebug", console, Vector3.ZERO)
					_check(str(legacy_status).contains("Location Debug: off"), "legacy /locdebug forwards status")
					var legacy_on: Variant = await commands_script.execute(entries, "/locdebug true", console, Vector3.ZERO)
					_check(str(legacy_on).contains("No world is open."), "legacy /locdebug forwards true")
					var legacy_layer: Variant = await commands_script.execute(entries, "/locdebug layer spots", console, Vector3.ZERO)
					_check(str(legacy_layer).contains("spots=off") and str(legacy_layer).contains("Location Debug: off"), "legacy /locdebug forwards layer")
					await commands_script.execute(entries, "/locdebug layer spots", console, Vector3.ZERO)
					var legacy_radius: Variant = await commands_script.execute(entries, "/locdebug radius 40", console, Vector3.ZERO)
					_check(str(legacy_radius).contains("radius=40 m"), "legacy /locdebug forwards radius")
					var legacy_dump: Variant = await commands_script.execute(entries, "/locdebug dump", console, Vector3.ZERO)
					_check(str(legacy_dump).contains("No world is open."), "legacy /locdebug forwards dump")
					var legacy_rows: Array = commands_script.suggestions(entries, "/locdebug ", console, Vector3.ZERO)
					var legacy_choice_ok := false
					for raw_row: Variant in legacy_rows:
						if raw_row is Dictionary:
							var row: Dictionary = raw_row
							if str(row.get("value", "")) == "/locdebug true ":
								legacy_choice_ok = true
					_check(legacy_choice_ok, "legacy chat_commands completes the first parsed argument")
					var legacy_command_rows: Array = commands_script.suggestions(entries, "/locd", console, Vector3.ZERO)
					var legacy_hint_ok := false
					for raw_row: Variant in legacy_command_rows:
						if raw_row is Dictionary:
							var row: Dictionary = raw_row
							if str(row.get("value", "")) == "/locdebug ":
								legacy_hint_ok = str(row.get("hint", "")) == "legacy"
					_check(legacy_hint_ok, "legacy chat_commands labels the console help source as legacy")
	else:
		print("[location-debug] SKIP chat_commands is not active; console fallback remains")
	if console != null:
		console.queue_free()
	await process_frame
	print("LOCATION_DEBUG_PASS" if _failures == 0 else "LOCATION_DEBUG_FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)
