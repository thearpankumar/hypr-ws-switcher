# Swipe Workspace Switcher (hypr-ws-switcher)

A touchpad workspace switcher for [Omarchy](https://omarchy.org/) on Hyprland. It uses no
compiled code, only Hyprland's Lua gesture API and an Omarchy shell plugin, so nothing needs
rebuilding after Hyprland updates.

![The switcher open, with window previews blurred](preview.png)

Everything is done with three fingers on the touchpad. The mouse pointer is never used: the
grid ignores it, and clicks pass through to the windows below.

A 3-finger swipe opens a grid of every workspace that has windows. Each card shows the
workspace number, app icons, the window count and live previews of its windows. Colours follow
the current Omarchy theme.

## Controls

| Three fingers | What happens |
|---|---|
| Swipe in any direction and hold | The grid opens on the workspace you are on |
| Keep holding and move the fingers | The selection moves card by card |
| Lift after moving | Switches to the selected workspace; if that is the one you are on, the grid just closes |
| Lift without moving | The grid stays open |
| Swipe again while it is open | Moves the selection; lift to switch |
| Swipe and lift again without moving | Closes the grid |
| Quick flick left or right | Next or previous workspace, without the grid |

While the grid is open, the keyboard works as a fallback: Esc closes it, and the arrow keys
and Enter pick a workspace.

## Requirements

- Hyprland 0.56 or newer, with the Lua config. The switcher uses Lua live gestures.
- Omarchy, whose shell draws the grid.
- A touchpad. Apart from Omarchy itself there are no other dependencies.

Two parts: the Omarchy shell plugin (installed by `omarchy plugin add`) and a Hyprland Lua
file that ships inside it but must be loaded from `hyprland.lua` by hand (step 2 below).

## Install

1. Add the shell plugin. This clones the repo into `~/.config/omarchy/plugins/io.github.thearpankumar.ws-switcher/`:

   ```bash
   omarchy plugin add https://github.com/thearpankumar/hypr-ws-switcher --enable
   ```

2. Load the gesture: add these lines to `~/.config/hypr/hyprland.lua`.

   ```lua
   -- hypr-ws-switcher (installed with `omarchy plugin add`).
   local ws_switcher = os.getenv("HOME") .. "/.config/omarchy/plugins/io.github.thearpankumar.ws-switcher/hypr/ws-switcher.lua"
   local ws_file = io.open(ws_switcher)
   if ws_file then ws_file:close(); dofile(ws_switcher) end
   ```

3. Turn off Omarchy's own 3-finger workspace swipe in `~/.config/hypr/input.lua`:

   ```lua
   -- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
   ```

   Also move any Hyprland plugin that listens to 3-finger swipes to a different finger count.

4. Run `hyprctl reload`.

Update with `omarchy plugin update io.github.thearpankumar.ws-switcher`, then `omarchy restart shell` and
`hyprctl reload`.

## Remove

1. `omarchy plugin remove io.github.thearpankumar.ws-switcher`
2. Delete the loader lines from `~/.config/hypr/hyprland.lua`.
3. Optional: bring back Omarchy's 3-finger workspace swipe by uncommenting it in
   `~/.config/hypr/input.lua`, and delete `~/.config/hypr/ws-switcher.conf.lua`.
4. Run `hyprctl reload`.

## Settings

Copy `examples/ws-switcher.conf.lua` to `~/.config/hypr/ws-switcher.conf.lua` and keep only
the settings you change. The file returns a Lua table. Run `hyprctl reload` after editing. A
setting with an unknown name or the wrong type is ignored; a file with an error falls back to
the defaults and shows a notification.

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

The shell plugin (`Service.qml`) watches that file and draws the grid. Cards shrink to fit
the screen, and rows are balanced. Live previews use Quickshell's `ScreencopyView`. They exist
only while the grid is open: closing it destroys them, so they cost nothing when hidden.

At most 12 windows get a live preview; others show their app icon. While the grid sits open
with no swipe or key for 2 seconds, previews freeze on their last frame and stop capturing.

The state file is only ever written in `$XDG_RUNTIME_DIR`, and only if that folder is yours
with mode 0700. Otherwise the gesture turns itself off and shows a notification. The shell
makes the same check (and that the state file is a regular file, yours, and not writable by
others) before it reads anything. Window icons
come only from desktop entries and the icon theme folders.

After editing the plugin's QML, run `omarchy restart shell`, because hot reload can leave it
stale. `node test.js` checks the selection and layout logic.

## Credits

The icon lookup in `Service.qml` follows Omarchy's own `shell/services/AppLibrary.qml`
(MIT), since third-party shell plugins cannot call it directly. The overlay and plugin layout
follow Omarchy's built-in shell plugins.

## License

MIT, see `LICENSE`.
