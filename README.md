# Workspace switcher (3-finger swipe)

A touchpad workspace switcher for [Omarchy](https://omarchy.org/) on Hyprland. It uses no
compiled code, only Hyprland's Lua gesture API and an Omarchy shell plugin, so nothing needs
rebuilding after Hyprland updates.

A 3-finger swipe in any direction opens a grid of every workspace that has windows. Each card
shows the workspace number, app icons, the window count, and live previews of its windows.
Colours follow the current Omarchy theme.

- Keep the fingers down and move them: the selection follows. Lift to switch to it.
- Lift without moving: the grid stays open. Then swipe again, click a card, or use the arrow
  keys and Enter. Esc or a click outside closes it.
- A quick flick left or right skips the grid and goes to the next or previous workspace.

## Requirements

- Hyprland 0.56 or newer, with the Lua config. The switcher uses Lua live gestures.
- The Omarchy shell (Quickshell), which draws the grid.

## Install

```bash
cp hypr/ws-switcher.lua ~/.config/hypr/
cp -r plugin/ultron.wsswitcher ~/.config/omarchy/plugins/
echo 'require("hypr.ws-switcher")' >> ~/.config/hypr/hyprland.lua
omarchy plugin enable ultron.wsswitcher
hyprctl reload
```

Then turn off any other 3-finger gesture. Omarchy's default is in `~/.config/hypr/input.lua`:

```lua
-- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
```

Also move any Hyprland plugin that listens to 3-finger swipes to a different finger count.

## Settings

Tune it for your touchpad in the `settings` block at the top of `hypr/ws-switcher.lua`. Saving
the file reloads Hyprland.

| Setting | Default | What |
|---|---|---|
| `fingers` | `3` | Fingers for the swipe |
| `sensitivity` | `1.0` | Higher = less finger travel per card. About 1.5 for a small touchpad, 0.7 if it feels jumpy |
| `step_x`, `step_y` | `110`, `90` | Finger travel per card sideways and vertically, at sensitivity 1.0 |
| `flick` | `true` | `false`: every swipe opens the grid |
| `flick_ms`, `flick_distance` | `300`, `60` | A flick is over within this time and moves at least this far sideways |
| `flick_direction` | `1` | `1`: fingers left = next workspace; `-1` reverses it |

## How it works

`hypr/ws-switcher.lua` registers a live gesture with `hl.gesture`. It turns finger motion into
grid steps and writes them to `$XDG_RUNTIME_DIR/omarchy-ws-switcher`, one line per event:
`<seq> <phase> <col steps> <row steps>`. Each step uses up the motion on both axes, so sideways
drift during an up swipe never adds up to a sideways move.

The `ultron.wsswitcher` shell plugin watches that file and draws the grid. Cards shrink to fit
the screen, and rows are balanced. Live previews use Quickshell's `ScreencopyView`. They exist
only while the grid is open: closing it destroys them, so they cost nothing when hidden.

After editing the plugin's QML, run `omarchy restart shell`, because hot reload can leave it
stale. `node plugin/ultron.wsswitcher/test.js` checks the selection and layout logic.

## Credits

The icon lookup in `Service.qml` follows Omarchy's own `shell/services/AppLibrary.qml`
(MIT), since third-party shell plugins cannot call it directly. The overlay and plugin layout
follow Omarchy's built-in shell plugins.

## License

MIT, see `LICENSE`.
