-- Thin Lua lifecycle glue for real 1993 DOOM (`bin/doomgeneric-aarch64` + Freedoom / DOOM1.WAD).
-- Launches the real native ARM64 C DOOM engine via Keyglass's `ctx:keyboard_app(...)` framebuffer
-- interface, running 100% locally on the keyboard with zero computer required!

local K_ESC   = 0
local K_1     = 17
local K_2     = 18
local K_3     = 19
local K_4     = 20
local K_5     = 21
local K_6     = 22
local K_7     = 23
local K_TAB   = 31
local K_W     = 33
local K_E     = 34
local K_A     = 47
local K_S     = 48
local K_D     = 49
local K_F     = 50
local K_ENTER = 58
local K_LSHFT = 60
local K_UP    = 72
local K_LCTRL = 74
local K_SPACE = 78
local K_LEFT  = 82
local K_DOWN  = 83
local K_RIGHT = 84

local active = false
local keys_published = false

local function publish_keys(on)
  local cfg = module.config()
  if on then
    local rules = {}
    local show = (cfg.show_controls_on_keys ~= false)
    local hints = show and {
      [K_ESC]   = { label = "MENU", color = "#f87171" },
      [K_TAB]   = { label = "MAP",  color = "#facc15" },
      [K_1]     = { label = "1",    color = "#cbd5e1" },
      [K_2]     = { label = "2",    color = "#cbd5e1" },
      [K_3]     = { label = "3",    color = "#fbbf24" },
      [K_4]     = { label = "4",    color = "#f97316" },
      [K_5]     = { label = "5",    color = "#ef4444" },
      [K_6]     = { label = "6",    color = "#38bdf8" },
      [K_7]     = { label = "7",    color = "#4ade80" },
      [K_W]     = { label = "W",    color = "#38bdf8", sub = "FWD" },
      [K_A]     = { label = "A",    color = "#38bdf8", sub = "STRF" },
      [K_S]     = { label = "S",    color = "#38bdf8", sub = "BACK" },
      [K_D]     = { label = "D",    color = "#38bdf8", sub = "STRF" },
      [K_E]     = { label = "USE",  color = "#4ade80" },
      [K_F]     = { label = "FIRE", color = "#ef4444" },
      [K_LSHFT] = { label = "RUN",  color = "#facc15" },
      [K_LCTRL] = { label = "FIRE", color = "#ef4444" },
      [K_SPACE] = { label = "USE",  color = "#4ade80" },
      [K_ENTER] = { label = "OK",   color = "#e2e8f0" },
      [K_LEFT]  = { label = "<",    color = "#a78bfa" },
      [K_RIGHT] = { label = ">",    color = "#a78bfa" },
      [K_UP]    = { label = "^",    color = "#38bdf8" },
      [K_DOWN]  = { label = "v",    color = "#38bdf8" },
    } or {}
    for k = 0, 84 do
      local m = hints[k]
      if m then
        table.insert(rules, { key = k, label = m.label, color = m.color, sub = m.sub })
      else
        table.insert(rules, { key = k, label = "", hide = true })
      end
    end
    bus.publish("keys/providers/game-doom", { priority = 95, mode = "replace", rules = rules }, true)
    keys_published = true
  elseif keys_published then
    bus.publish("keys/providers/game-doom", nil, true)
    keys_published = false
  end
end

local function set_active(on)
  active = on
  publish_keys(on)
  bus.publish("modules/game-doom/status", { active = active }, true)
end

function on_init()
  publish_keys(false)
end

function on_event(topic, payload)
  if topic == "modules/game-doom/keyboard_app_exited" then
    -- User quit cleanly from DOOM's own Esc -> Quit Game -> Y menu!
    set_active(false)
    return
  end
  if type(payload) ~= "table" then return end
  if topic == "modules/game-doom/toggle" then
    local act = payload.action or "toggle"
    if act == "stop" then
      set_active(false)
    elseif act == "start" then
      set_active(true)
    else
      set_active(not active)
    end
  end
end

function on_render(ctx, stage)
  if stage == "tile" then
    if active then return end
    local r = module.slot_rect()
    if not r then return end
    local cx = r.x + r.w * 0.5
    ctx:clip(r.x, r.y, r.w, r.h)
    ctx:round_rect(r.x + 8, r.y + 8, r.w - 16, r.h - 16, 16, "#1f1012", 2, "#b91c1c")
    ctx:text(cx, r.y + 42, "DOOM", 58, "#ef4444", "center")
    ctx:text(cx, r.y + 112, "REAL 1993 ENGINE", 20, "#fca5a5", "center")
    ctx:text(cx, r.y + 162, "BIND DOOM KEY TO PLAY", 18, "#94a3b8", "center")
    ctx:clear_clip()
    return
  end

  if stage == "under_key" then
    if not active then return end
    if type(ctx.keyboard_app) == "function" then
      local cfg = module.config()
      local wad = tostring(cfg.wad_file or "freedoom1.wad")
      if #wad == 0 then wad = "freedoom1.wad" end
      local args = { "-iwad", wad, "-scaling", "1" }
      if cfg.auto_warp_e1m1 == true then
        table.insert(args, "-warp")
        table.insert(args, "1")
        table.insert(args, "1")
      end
      ctx:keyboard_app({
        active = true,
        rect = { x = 0, y = 0, w = 1920, h = 1080 },
        args = args,
        pixelated = true,
      })
    end
  end
end
