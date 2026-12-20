extends "res://world/debug/command_console.gd"

## Adds the `locdebug` command to the game's debug console. Everything else is the game's.

const HELP_LINES := [
	"locdebug [true|false] — show status with no argument, or turn the location boxes and AI location/goal overlay on (true) or off (false)",
	"locdebug layer <boxes|places|regions|spots|life|goals|labels> — toggle one overlay layer",
	"locdebug radius <metres> — set the draw radius in metres (10-2000)",
	"locdebug dump [pony] — show AI location and goal details for loaded ponies, or match a pony name/id",
]


func execute(text: String) -> String:
	var clean := text.strip_edges()
	var command := clean.get_slice(" ", 0).to_lower()
	if command == "locdebug":
		var entry: Node = get_node_or_null("/root/Mods/location_debug")
		if entry == null or not entry.has_method("command"):
			return "Location Debug is not running."
		return str(entry.call("command", clean.substr(command.length()).strip_edges()))
	if command == "help":
		var base: String = await super(text)
		return base + "\n" + "\n".join(HELP_LINES)
	return await super(text)
