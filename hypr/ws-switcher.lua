-- Workspace switcher on a 3-finger swipe in any direction (see settings below).
--
-- Hyprland only reports the finger motion here; the switcher itself is the
-- omarchy shell plugin ultron.wsswitcher, which draws the grid and switches
-- workspace when the fingers lift. The two talk through one small state file,
-- so this uses only the public Lua gesture API (live gestures, Hyprland 0.56+)
-- and needs no rebuild when Hyprland updates.
--
-- State file line: "<seq> <phase> <col steps> <row steps>"
-- phase is start, move, end, cancel or flick; steps count from where the swipe began.
--
-- A quick sideways flick switches straight to the next or previous workspace
-- instead (phase flick tells the shell to close without switching).

-- ---------------------------------------------------------------------------
-- Settings: tune these for your touchpad, save, and Hyprland reloads them.
-- ---------------------------------------------------------------------------
local settings = {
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
-- ---------------------------------------------------------------------------

local STATE = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/omarchy-ws-switcher"
local sensitivity = math.max(0.1, settings.sensitivity)
local STEP_X = settings.step_x / sensitivity
local STEP_Y = settings.step_y / sensitivity

local seq = 0
local started_ms = 0
local x, y = 0, 0 -- total motion this swipe (flick detection)
local ax, ay = 0, 0 -- motion since the last step
local col, row = 0, 0

local function write(phase)
  seq = seq + 1
  local tmp = STATE .. ".tmp"
  local file = io.open(tmp, "w")
  if not file then
    return
  end
  file:write(string.format("%d %s %d %d\n", seq, phase, col, row))
  file:close()
  -- Replace in one step so the shell never reads a half-written line.
  os.rename(tmp, STATE)
end

-- One step at a time along whichever axis got there first. A step uses up the
-- motion on both axes, so sideways drift during an up swipe is thrown away at
-- every vertical step instead of adding up to a sideways move.
local function track(e)
  x = x + e.delta.x
  y = y + e.delta.y
  ax = ax + e.delta.x
  ay = ay + e.delta.y
  local fx, fy = math.abs(ax) / STEP_X, math.abs(ay) / STEP_Y
  if fx < 1 and fy < 1 then
    return
  end
  if fx >= fy then
    col = col + (ax > 0 and 1 or -1)
  else
    row = row + (ay > 0 and 1 or -1)
  end
  ax, ay = 0, 0
  write("move")
end

-- The shell watches the file, so it must exist before the first swipe.
write("idle")

hl.gesture({
  fingers = settings.fingers,
  direction = "swipe",
  action = {
    start = function(e)
      x, y, ax, ay, col, row = 0, 0, 0, 0, 0, 0
      started_ms = e.time_ms
      write("start")
      track(e)
    end,
    update = track,
    finish = function(e)
      if e.cancelled then
        write("cancel")
        return
      end
      local quick = e.time_ms - started_ms <= settings.flick_ms
      if settings.flick and quick and math.abs(x) >= settings.flick_distance and math.abs(x) > math.abs(y) then
        write("flick")
        local next = (x < 0) == (settings.flick_direction > 0)
        hl.dispatch(hl.dsp.focus({ workspace = next and "m+1" or "m-1" }))
        return
      end
      write("end")
    end,
  },
})
