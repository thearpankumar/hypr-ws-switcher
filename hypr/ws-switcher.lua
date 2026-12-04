-- hypr-ws-switcher: workspace switcher on a 3-finger swipe in any direction.
--
-- Load it from ~/.config/hypr/hyprland.lua (see README):
--   local ws_switcher = os.getenv("HOME") .. "/.config/omarchy/plugins/io.github.thearpankumar.ws-switcher/hypr/ws-switcher.lua"
--   local ws_file = io.open(ws_switcher)
--   if ws_file then ws_file:close(); dofile(ws_switcher) end
--
-- Hyprland only reports the finger motion here; the switcher itself is the
-- Omarchy shell plugin in this repo, which draws the grid and switches
-- workspace when the fingers lift. The two talk through one small state file,
-- so this uses only the public Lua gesture API (live gestures, Hyprland 0.56+)
-- and needs no rebuild when Hyprland updates.
--
-- State file line: "<seq> <phase> <col steps> <row steps>"
-- phase is start, move, end, cancel or flick; steps count from where the swipe began.
--
-- A quick sideways flick switches straight to the next or previous workspace
-- instead (phase flick tells the shell to close without switching).
--
-- Settings: don't edit this file (updates replace it). Put the ones you want to
-- change in ~/.config/hypr/ws-switcher.conf.lua, a file that returns a table;
-- examples/ws-switcher.conf.lua lists them all. Run `hyprctl reload` after editing.

local settings = {
  fingers = 3,
  sensitivity = 1.0,
  step_x = 110,
  step_y = 90,
  flick = true,
  flick_ms = 300,
  flick_distance = 60,
  flick_direction = 1,
}

local CONF = os.getenv("HOME") .. "/.config/hypr/ws-switcher.conf.lua"
local conf_file = io.open(CONF, "r")
if conf_file then
  conf_file:close()
  local ok, user = pcall(dofile, CONF)
  if ok and type(user) == "table" then
    for key, value in pairs(user) do
      if settings[key] ~= nil and type(value) == type(settings[key]) then
        settings[key] = value
      end
    end
  else
    -- A broken settings file must not take the gesture down: keep the defaults.
    hl.notification.create({ text = "ws-switcher: " .. CONF .. " has an error, using defaults", timeout = 8000, icon = "warning" })
  end
end

-- The state file lives only in the private per-user runtime dir (0700, owned by
-- us), never in shared /tmp: nobody else can plant a link where we write or feed
-- the shell fake gesture events. Checked once at load.
local function private_runtime_dir()
  local dir = os.getenv("XDG_RUNTIME_DIR")
  if not dir or dir:sub(1, 1) ~= "/" or dir:find("'", 1, true) then
    return nil
  end
  local probe = io.popen("stat -c '%u %a' -- '" .. dir .. "' 2>/dev/null; id -u")
  if not probe then
    return nil
  end
  local owner, mode, uid = probe:read("*n", "*l", "*n")
  probe:close()
  if owner and uid and owner == uid and mode and mode:match("^%s*700$") then
    return dir
  end
  return nil
end

local RUNTIME = private_runtime_dir()
if not RUNTIME then
  hl.notification.create({ text = "ws-switcher: XDG_RUNTIME_DIR is missing or not private (0700, yours); gesture disabled", timeout = 8000, icon = "warning" })
  return
end
local STATE = RUNTIME .. "/omarchy-ws-switcher"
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
