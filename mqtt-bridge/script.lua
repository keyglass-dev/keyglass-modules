-- MQTT Buttons & Status (`mqtt-bridge`)
--
-- One script, two places:
-- - On the computer (keyglassd's host Lua runtime, where `net` exists) it runs the MQTT bridge
--   (lib/bridge.lua + lib/mqtt.lua) and publishes `modules/mqtt-bridge/faces`:
--   { connected, error, order = { ids }, buttons = { [id] = { label, color, icon, active?, pending?, value_text? } } }
-- - Everywhere else (the keyboard, Studio's preview) it draws those faces on whichever keys are
--   bound to each button on the active layer, and an optional top-bar status tile.

local host_bridge = nil -- set on the computer only

local faces = { connected = false, buttons = {}, order = {} }
local resolved_keys = nil
local button_by_kc = {} -- numeric QMK keycode -> button id

local PREFIX = "mqtt-bridge."

local function index_actions(payload)
  button_by_kc = {}
  local slots = type(payload) == "table" and (payload.slots or payload) or nil
  if type(slots) ~= "table" then return end
  for _, a in pairs(slots) do
    if type(a) == "table" and a.module_id == "mqtt-bridge" and a.active ~= false and tonumber(a.keycode) then
      local aid = tostring(a.action_id or "")
      if aid:sub(1, #PREFIX) == PREFIX then
        button_by_kc[math.floor(tonumber(a.keycode))] = aid:sub(#PREFIX + 1)
      end
    end
  end
end

local function publish_keys()
  local rules = {}
  if type(resolved_keys) == "table" and type(resolved_keys.keys) == "table" then
    for idx, entry in ipairs(resolved_keys.keys) do
      local bid = type(entry) == "table" and button_by_kc[math.floor(tonumber(entry.keycode) or 0)]
      local f = bid and type(faces.buttons) == "table" and faces.buttons[bid]
      if type(f) == "table" then
        -- Active/pending state is a soft glow behind the icon (drawn and faded by keys-renderer).
        local rule = {
          key = idx - 1,
          label = tostring(f.label or bid),
          color = f.color,
        }
        if type(f.icon) == "string" and #f.icon > 0 then
          if f.icon:find("^media://") or f.icon:find("%.png$") then rule.image = f.icon else rule.icon = f.icon end
        end
        if type(f.value_text) == "string" and #f.value_text > 0 then
          rule.sub = f.value_text
        end
        if f.pending then
          rule.glow = { strength = 0.6, pulse = true } -- requested, not yet observed
        elseif f.active == true then
          rule.glow = true
        end
        if faces.connected ~= true then
          rule.glow = nil
          rule.color = "#7a8494"
          rule.sub = "offline"
        end
        table.insert(rules, rule)
      end
    end
  end
  if #rules == 0 then
    bus.publish("keys/providers/mqtt-bridge", nil, true)
  else
    bus.publish("keys/providers/mqtt-bridge", { priority = 42, mode = "replace", rules = rules }, true)
  end
end

local function hex(c, fallback)
  if type(c) ~= "string" then return fallback end
  local r, g, b = c:match("^#?(%x%x)(%x%x)(%x%x)")
  if not r then return fallback end
  return { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, 1.0 }
end

function on_init()
  if net then
    host_bridge = require("lib.bridge").start()
    return
  end
  local sa = bus.get("system/actions")
  if type(sa) == "table" then index_actions(sa) end
  local rk = bus.get("keyboard/resolved_keys")
  if type(rk) == "table" then resolved_keys = rk end
  local f = bus.get("modules/mqtt-bridge/faces")
  if type(f) == "table" then faces = f end
  publish_keys()
end

function on_update(dt)
  if host_bridge then host_bridge:step(dt) end
end

function on_event(topic, payload)
  if host_bridge then
    if topic == "modules/mqtt-bridge/key" and type(payload) == "table" and payload.button_id then
      host_bridge:handle_key(tostring(payload.button_id), payload.pressed == true)
    end
    return
  end
  if topic == "system/actions" and type(payload) == "table" then
    index_actions(payload)
  elseif topic == "keyboard/resolved_keys" and type(payload) == "table" then
    resolved_keys = payload
  elseif topic == "modules/mqtt-bridge/faces" and type(payload) == "table" then
    faces = payload
  else
    return
  end
  publish_keys()
end

-- Top-bar tile: connection state, then the buttons that observe something.
function on_render(ctx, stage)
  if host_bridge or stage ~= "tile" then return end
  local r = module.slot_rect()
  if not r then return end
  local white = { 1, 1, 1, 0.96 }
  local subtle = { 0.72, 0.78, 0.86, 0.78 }
  local ok = faces.connected == true

  ctx:clip(r.x, r.y, r.w, r.h)
  ctx:circle(r.x + 18, r.y + 26, 6, ok and { 0.35, 1.0, 0.55, 1.0 } or { 1.0, 0.36, 0.42, 1.0 })
  ctx:text(r.x + 32, r.y + 14, ok and "MQTT" or "MQTT offline", 20, ok and white or subtle, "left")

  local rows = {}
  for _, bid in ipairs(type(faces.order) == "table" and faces.order or {}) do
    local f = faces.buttons and faces.buttons[bid]
    if type(f) == "table" and (f.active ~= nil or f.value_text ~= nil) then table.insert(rows, f) end
  end
  local cols = r.w > 580 and 2 or 1
  local per_col = 4
  for i, f in ipairs(rows) do
    if i > cols * per_col then break end
    local col = math.floor((i - 1) / per_col)
    local row = (i - 1) % per_col
    local x = r.x + 16 + col * (r.w / cols)
    local y = r.y + 56 + row * 44
    local w = r.w / cols - 28
    local on = f.active == true
    ctx:circle(x + 6, y + 11, 5, on and hex(f.color, white) or { 0.45, 0.5, 0.58, 0.55 })
    ctx:text(x + 20, y, tostring(f.label or ""), 18, on and white or subtle, "left")
    if r.w >= 260 then
      local v = f.pending and "…" or (f.value_text or (on and "on" or "off"))
      ctx:text(x + w, y, tostring(v), 18, on and white or subtle, "right")
    end
  end
  if not ok and type(faces.error) == "string" and r.w >= 260 then
    ctx:text(r.x + 16, r.y + r.h - 34, faces.error:sub(1, math.floor(r.w / 9)), 14, subtle, "left")
  end
  ctx:clear_clip()
end
