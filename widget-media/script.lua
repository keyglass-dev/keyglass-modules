-- Responsive Now Playing Widget (`widget-media`)
-- Supports 1x (classic player), 2x, and 3x (widescreen untruncated track + scrubber).

local IDLE = { title = "Nothing Playing", artist = "Connect host media", playing = false, length_sec = 1, position_sec = 0 }
local OFFLINE = { title = "Nothing Playing", artist = "Computer not connected", playing = false, length_sec = 1, position_sec = 0 }
local media = IDLE
local now_playing = nil
local connected = true
local needs_media_control = false -- the Mac reports `media-control` isn't installed
local scroll_t = 0 -- seconds since the shown title/artist last changed, for scrolling long text
local scroll_key = ""
local scrolling = false -- some text overflowed at the last draw

function on_update(dt)
  scroll_t = scroll_t + dt
  return scrolling -- redraw every frame while scrolling, for smooth motion
end

-- No text measuring in the API, so estimate generously: ~0.55 of the font size per character.
local function text_w(s, size)
  return (utf8.len(s) or #s) * size * 0.55
end

-- Draw `s` in [x, x + w); if it's too long, pause 2s, then scroll it left slowly in a loop.
local function marquee(ctx, sr, x, y, w, s, size, color)
  local tw = text_w(s, size)
  if tw <= w then
    ctx:text(x, y, s, size, color, "left")
    return
  end
  scrolling = true
  local gap, speed, pause = size * 2, 30, 2.0
  local span = tw + gap
  local t = scroll_t % (pause + span / speed)
  local off = math.max(0, t - pause) * speed
  ctx:clip(x, sr.y, w, sr.h)
  ctx:text(x - off, y, s, size, color, "left")
  ctx:text(x - off + span, y, s, size, color, "left")
  ctx:clip(sr.x, sr.y, sr.w, sr.h)
end

local function refresh()
  if not connected then
    media = OFFLINE -- don't keep animating a track the computer can no longer report
  else
    media = now_playing or IDLE
  end
end

function on_init()
  local cur = bus.get("host/media/now_playing")
  if type(cur) == "table" then now_playing = cur end
  local src = bus.get("host/media/source")
  if type(src) == "table" then needs_media_control = src.media_control == false end
  local link = bus.get("host/connection")
  if link ~= nil then connected = type(link) == "table" and link.connected ~= false end
  refresh()
end

function on_event(topic, payload)
  if topic == "host/media/now_playing" and type(payload) == "table" then
    now_playing = payload
  elseif topic == "host/media/source" and type(payload) == "table" then
    needs_media_control = payload.media_control == false
  elseif topic == "host/connection" then
    connected = type(payload) == "table" and payload.connected ~= false
  end
  refresh()
end

local function fmt_mmss(sec)
  local s = math.max(0, math.floor(tonumber(sec) or 0))
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

function on_render(ctx, stage)
  if stage ~= "tile" then return end
  local sr = module.slot_rect()
  if not sr then return end
  local accent = module.color("accent", "#ff64b4")
  local wide = sr.w > 580

  -- Album art on the left, when the keyboard has it saved (`art_path`); the
  -- text moves right to make room.
  local art = media.art_path ~= "" and media.art_path or nil
  local art_size = art and math.floor(math.min(sr.h * 0.9, sr.w * 0.45)) or 0
  local art_pad = math.floor((sr.h - art_size) / 2)
  local tx = art and (art_size + art_pad) or 0

  ctx:clip(sr.x, sr.y, sr.w, sr.h)
  if art then
    ctx:round_rect(sr.x + art_pad, sr.y + art_pad, art_size, art_size, 8, { 0.16, 0.19, 0.26, 0.85 }, 0, { 0, 0, 0, 0 })
    ctx:image(sr.x + art_pad, sr.y + art_pad, art_size, art_size, art, { 1, 1, 1, 1 })
  end
  ctx:text(sr.x + tx + 18, sr.y + 16, media.playing and "NOW PLAYING" or "PAUSED", 15, accent, "left")

  local title = tostring(media.title or "")
  local artist = tostring(media.artist or "")
  local warn = needs_media_control and connected and (title == "" or media == IDLE)
  if warn then
    title = "Install media-control"
    artist = "brew install media-control"
  end
  if title == "" then title = "Nothing Playing" end
  if title .. "\n" .. artist ~= scroll_key then
    scroll_key = title .. "\n" .. artist
    scroll_t = 0
  end
  local col_w = sr.w - tx - 40
  scrolling = false
  marquee(ctx, sr, sr.x + tx + 20, sr.y + 44, col_w, title, wide and 34 or 28, warn and { 1.0, 0.75, 0.3, 1.0 } or { 1.0, 1.0, 1.0, 0.98 })
  marquee(ctx, sr, sr.x + tx + 20, sr.y + (wide and 86 or 84), col_w, artist, wide and 22 or 20, { 0.76, 0.82, 0.92, 0.86 })

  local len = math.max(1.0, tonumber(media.length_sec) or 1.0)
  local pos = math.max(0.0, math.min(len, tonumber(media.position_sec) or 0.0))
  local bar_x = sr.x + tx + (wide and 74 or 20)
  local bar_w = sr.w - tx - (wide and 148 or 40)
  if wide then
    ctx:text(sr.x + tx + 20, sr.y + 122, fmt_mmss(pos), 14, { 0.75, 0.82, 0.9, 0.8 }, "left")
    ctx:text(sr.x + sr.w - 20, sr.y + 122, fmt_mmss(len), 14, { 0.75, 0.82, 0.9, 0.8 }, "right")
  end
  ctx:round_rect(bar_x, sr.y + 126, bar_w, 8, 4, { 0.16, 0.19, 0.26, 0.85 }, 0, { 0, 0, 0, 0 })
  ctx:round_rect(bar_x, sr.y + 126, math.max(6, bar_w * (pos / len)), 8, 4, accent, 0, { 0, 0, 0, 0 })
  ctx:clear_clip()
end
