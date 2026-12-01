-- Run from the repository root with `lua tests/prusa-camera.lua`.
-- Exercise the actual widget across status + stream events without a printer or display.
local connected = false
local mode = "tile"
host = { is_connected = function() return connected end }
bus = { get = function() end, publish = function() end }
local slot = { x = 200, y = 10, w = 240, h = 180 }
module = {
  config = function() return { video_while_printing = mode } end,
  color = function() return { 1, 1, 1, 1 } end,
  slot_rect = function() return slot end,
}
local stream, texts
local ctx = setmetatable({
  stream_rect = function(_, x, y, w, h, name) stream = { x, y, w, h, name } end,
  text = function(_, _, _, text) texts[text] = true end,
}, { __index = function() return function() end end })
local status_topic, stream_topic = "modules/prusa-connect/status", "modules/streams/prusa-cam"
local function link(value)
  connected = value
  on_host_connection_changed(value)
end
local function draw(stage)
  stream, texts = nil, {}
  on_render(ctx, stage or "tile")
end

dofile("widget-prusa-connect/script.lua")
on_init()
draw()
assert(texts["Computer not connected"] and not stream, "offline startup should say why there is no stream")

link(true)
on_event(status_topic, { state = "BUSY", printing = true, progress = 43 })
draw()
assert(not stream, "print telemetry alone must not claim the stream is ready")
on_event(stream_topic, { active = true })
draw()
assert(stream and stream[5] == "prusa-cam", "Top-bar tile makes the live stream visible while printing")
assert(stream[1] >= slot.x and stream[2] >= slot.y)
assert(stream[1] + stream[3] <= slot.x + slot.w and stream[2] + stream[4] <= slot.y + slot.h)

on_event("modules/prusa-connect/peek", { active = true })
draw("world_overlay")
assert(stream and stream[5] == "prusa-cam", "Camera Glance still opens the overlay")
on_event("modules/prusa-connect/peek", { active = false })
draw()
assert(stream, "release returns to the configured tile")

mode = "off"
draw()
assert(not stream, "Off must not show automatic video during a print")
mode = "tile"
on_event(status_topic, { state = "FINISHED", printing = false })
draw()
assert(not stream, "idle tile must not show automatic video even if the stream has not closed yet")
on_event(status_topic, { state = "PRINTING", printing = true })
link(false)
draw()
assert(texts["Computer not connected"] and not stream, "disconnect invalidates the last live frame")
link(true)
draw()
assert(not stream and not texts["Computer not connected"], "reconnect waits for fresh camera state")
print("Prusa widget camera and host-link behavior passed")
