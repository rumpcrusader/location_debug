# Location Debug

World-space debug shapes for locations plus a per-pony AI location/goal overlay.

## What it shows

- **Regions:** axis-aligned boxes around world regions.
- **Houses:** boxes matched to each house's real walls, rotation and scale.
- **Landmarks and town buildings:** boxes matched to the building's position and orientation.
- **Hot spots and living-world places:** two-ring sphere scaffolds at their stored positions and
  radii, with readable names instead of raw ids.
- **Current location:** the innermost/smallest shape containing you is highlighted in green and
  remains visible through terrain. Ordinary shapes are translucent and depth-tested; labels stay
  readable. The normal map status line is left untouched.
- **Ponies:** each nearby pony gets a smaller info label with where her AI thinks she is, her nearest
  place, and her active day, living-world, model, navigator and legacy schedule goals. Coloured lines
  and cubes mark goal destinations.

Living-world labels come straight from the game's stored records. Home anchors can appear away from
a pony's house because that is where the game recorded them. Inactive/unloaded house records appear
muted and marked `(inactive)`.

## Usage

- The overlay starts off.
- Debug console (desktop or VR):
  - `locdebug` — show current settings and status (does not toggle the overlay)
  - `locdebug true` / `locdebug false` — turn the overlay on or off
  - `locdebug layer boxes|places|regions|spots|life|goals|labels` — toggle one layer
  - `locdebug radius N` — change the draw radius in metres (10–2000)
  - `locdebug dump [pony]` — show AI location/goal details for loaded ponies, or match a pony name or id
- With [Chat Commands](https://github.com/rumpcrusader/chat_commands) installed and enabled, the same
  commands work as `/locdebug` in desktop chat with subcommand autocomplete (for example
  `/locdebug true`, `/locdebug layer places`, `/locdebug radius 40`, `/locdebug dump`). Without Chat
  Commands, use the debug console as usual.

Developer tools must be enabled to use the debug console (and for `/locdebug` in Chat Commands).

## Install

Download `location_debug-1.0.0.pck` and its `.sha256` from the release, place the `.pck` in the
game's `mods` folder, and enable **Location Debug** in Settings → Mods. It does not replace any game
files.
