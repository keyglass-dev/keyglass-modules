-- Keyglass v2 System Volume & Mute HUD (`host-volume-osd` v3.0.0)
-- Pure sandboxed Lua — zero Python required! Subscribes to native `host/audio/volume`
-- published by `keyglassd` on both macOS (CoreAudio) and Windows (CoreAudio COM) and
-- emits a sleek meter pill via `ui/toast` whenever volume or mute changes.

local last_level = nil
local last_muted = nil

function on_init()
  local cur = bus.get("host/audio/volume")
  if type(cur) == "table" and type(cur.level) == "number" then
    last_level = cur.level
    last_muted = (cur.muted == true)
  end
end

function on_event(topic, payload)
  if topic ~= "host/audio/volume" or type(payload) ~= "table" then return end
  local vol = tonumber(payload.level)
  if not vol then return end
  local muted = (payload.muted == true)

  -- Skip the initial retained snapshot on daemon boot so we don't pop a toast at startup.
  if payload.initial == true and last_level == nil then
    last_level = vol
    last_muted = muted
    return
  end

  local changed = (last_level == nil) or (math.abs(vol - last_level) >= 0.005) or (muted ~= last_muted)
  if not changed then return end
  last_level = vol
  last_muted = muted

  local cfg = module.config()
  local accent = tostring(cfg.accent or "#5ce1ff")
  local dur_ms = math.floor(tonumber(cfg.duration_ms) or 1400)
  local is_muted = muted or vol <= 0.001
  local pct = math.floor(vol * 100 + 0.5)

  bus.publish("ui/toast", {
    id = "volume",
    icon = is_muted and "mute" or "volume",
    title = "Volume",
    level = is_muted and 0.0 or vol,
    value_text = is_muted and "Muted" or (tostring(pct) .. "%"),
    color = is_muted and "#ff6b74" or accent,
    duration_ms = dur_ms,
  }, false)
end
