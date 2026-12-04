-- hypr-ws-switcher settings. Copy to ~/.config/hypr/ws-switcher.conf.lua,
-- keep only what you change, then run `hyprctl reload`.
return {
  -- Fingers for the swipe.
  fingers = 3,

  -- Overall sensitivity. Higher moves the selection with less finger travel.
  -- Try 1.5 on a small touchpad, 0.7 on a large one or if it feels jumpy.
  sensitivity = 1.0,

  -- Finger travel, in touchpad units, for one card at sensitivity 1.0.
  step_x = 110, -- sideways
  step_y = 90, -- up and down

  -- Quick sideways flick: switches workspace directly, without the grid.
  flick = true, -- false: every swipe opens the grid
  flick_ms = 300, -- a flick is over within this many milliseconds
  flick_distance = 60, -- and moves at least this far sideways
  flick_direction = 1, -- 1: fingers left = next workspace; -1: reversed
}
