-- Prusa Connect / PrusaLink Live Widget (`widget-prusa-connect`)
-- Responsive 0.5x..2x top-bar tile, a Camera Glance popup while the key bound to its action is
-- held (retained `modules/prusa-connect/peek`), optional live video while printing
-- (`off` | `tile` | `popup` | `background`), a hardware H.264 popup via `ctx:stream_rect(...)`,
-- and `ui/toast` print-completion alerts.

local initial_status = {
  state = "OFFLINE",
  name = "Prusa",
  progress = 0,
  nozzle_temp = 0,
  nozzle_target = 0,
  bed_temp = 0,
  bed_target = 0,
  time_remaining_min = 0,
  job_name = "",
  camera_path = "",
  camera_kb_path = "",
  camera_mode = "none",
  camera_frames = 0,
}

local status = initial_status
local computer_connected = false
local peeking = false
local anim_t = 0.0
local snapshot_image = nil -- resolved `media://` camera snapshot or print thumbnail
local resolve_wait = 0.0
local stream_live = false
local last_printer_state = ""

local function is_printing()
  if type(status.printing) == "boolean" then return status.printing end
  local st = string.upper(tostring(status.state or ""))
  return st == "PRINTING" or st == "BUSY" or st == "PAUSED" or st == "ATTENTION"
end

local function active_video_mode()
  if not computer_connected then return "off" end
  -- Explicit hold-to-peek ALWAYS opens the sleek centered popup card!
  if peeking then
    return "popup"
  end
  if is_printing() then
    local mode = tostring(module.config().video_while_printing or "off")
    if mode == "tile" or mode == "popup" or mode == "background" then
      return mode
    end
  end
  return "off"
end

-- The helper uploads snapshots as `media://prusa_cam_live.jpg`; resolve it for whichever side
-- this runs on (the computer's media library or the keyboard's).
local function resolve_snapshot()
  local ref = tostring(status.camera_image or "")
  if #ref > 0 and module.resolve_asset then
    snapshot_image = module.resolve_asset(ref)
  elseif not module.resolve_asset and #tostring(status.camera_kb_path or "") > 0 then
    snapshot_image = status.camera_kb_path -- runtimes without module.resolve_asset
  else
    snapshot_image = nil
  end
end

local function fmt_eta(mins)
  local m = math.floor((tonumber(mins) or 0) + 0.5)
  if m <= 0 then return "--" end
  local h = math.floor(m / 60)
  local rem = m % 60
  if h > 0 then return string.format("%dh%02dm", h, rem) end
  return string.format("%dm", rem)
end

local function legacy_host_connection(p)
  return type(p) == "table" and p.connected == true
end

function on_host_connection_changed(connected)
  computer_connected = connected
  if not connected then
    peeking = false
    stream_live = false
    status = initial_status
    snapshot_image = nil
    last_printer_state = ""
  end
end

function on_init()
  if host and host.is_connected then
    computer_connected = host.is_connected()
  else
    computer_connected = legacy_host_connection(bus.get("host/connection"))
  end
  if not computer_connected then return end
  local s = bus.get("modules/prusa-connect/status")
  if type(s) == "table" then
    status = s
    last_printer_state = string.upper(tostring(s.state or ""))
    resolve_snapshot()
  end
  local p = bus.get("modules/prusa-connect/peek")
  peeking = type(p) == "table" and p.active == true
  local st = bus.get("modules/streams/prusa-cam")
  if type(st) == "table" and st.active == true then
    stream_live = true
  end
end

function on_event(topic, payload)
  if topic == "host/connection" then
    if not (host and host.is_connected) then
      on_host_connection_changed(legacy_host_connection(payload))
    end
    return
  end
  if not computer_connected then return end
  if topic == "modules/prusa-connect/status" then
    if type(payload) ~= "table" then
      status = initial_status
      last_printer_state = ""
      snapshot_image = nil
      return
    end
    local next_state = string.upper(tostring(payload.state or ""))
    if last_printer_state == "PRINTING" and (next_state == "FINISHED" or next_state == "IDLE" or next_state == "READY") then
      local job = tostring(payload.job_name or status.job_name or "Print")
      bus.publish("ui/toast", {
        id = "prusa-complete",
        icon = "check",
        title = "Print Complete!",
        message = job,
        color = "#58f29c",
        duration_ms = 6000,
      }, false)
    elseif next_state == "ERROR" and last_printer_state ~= "ERROR" then
      bus.publish("ui/toast", {
        id = "prusa-error",
        icon = "alert",
        title = "Printer Attention Required",
        message = tostring(payload.name or "Prusa"),
        color = "#ff5c6c",
        duration_ms = 6000,
      }, false)
    end
    last_printer_state = next_state
    status = payload
    resolve_snapshot()
  elseif topic == "modules/streams/prusa-cam" then
    stream_live = (type(payload) == "table" and payload.active == true)
  elseif topic == "modules/prusa-connect/peek" then
    peeking = type(payload) == "table" and payload.active == true
  end
end

function on_update(dt)
  if not computer_connected then return end
  anim_t = anim_t + dt
  -- The first snapshot can land after the status that names it; look again once a second.
  if snapshot_image == nil and #tostring(status.camera_image or "") > 0 then
    resolve_wait = resolve_wait + dt
    if resolve_wait >= 1.0 then
      resolve_wait = 0.0
      resolve_snapshot()
    end
  end
end

function on_render(ctx, stage)
  local orange = module.color("accent", "#fa6831")
  local vmode = active_video_mode()

  if stage == "background" then
    if vmode == "background" and stream_live and ctx.stream_background then
      ctx:stream_background("prusa-cam")
    end
    return
  elseif stage == "tile" then
    local r = module.slot_rect()
    if not r then return end
    if not computer_connected then
      local x, y = r.x + r.w * 0.5, r.y + r.h * 0.5
      ctx:clip(r.x, r.y, r.w, r.h)
      ctx:text(x, y - 26, "PRUSA CONNECT", 16, orange, "center")
      ctx:text(x, y, "Computer not connected", r.w < 260 and 15 or 20, { 1, 1, 1, 0.8 }, "center")
      ctx:clear_clip()
      return
    end

    local st = string.upper(tostring(status.state or "OFFLINE"))
    local prog = math.max(0, math.min(100, tonumber(status.progress) or 0))
    local noz = math.floor((tonumber(status.nozzle_temp) or 0) + 0.5)
    local noz_t = math.floor((tonumber(status.nozzle_target) or 0) + 0.5)
    local bed = math.floor((tonumber(status.bed_temp) or 0) + 0.5)
    local bed_t = math.floor((tonumber(status.bed_target) or 0) + 0.5)
    local eta = fmt_eta(status.time_remaining_min)

    local state_col = orange
    if st == "IDLE" or st == "READY" or st == "FINISHED" then
      state_col = { 0.38, 0.94, 0.62, 1.0 }
    elseif st == "OFFLINE" or st == "ERROR" then
      state_col = { 0.96, 0.38, 0.42, 0.9 }
    end

    local compact = r.w < 300
    local wide = r.w >= 620
    local pad_x = compact and 14 or 20

    -- Optional live camera directly inside the top-bar tile slot while printing!
    -- Compact telemetry header sits cleanly at the top, and video occupies the upper/middle
    -- viewing sweet-spot (keeping clear of the bottom bezel shadow).
    if vmode == "tile" and stream_live and ctx.stream_rect then
      local pulse = (math.floor(anim_t * 3.0) % 2 == 0) and 1.0 or 0.45
      ctx:circle(r.x + 18, r.y + 20, 5, { 1.0, 0.25, 0.28, pulse })
      ctx:text(
        r.x + 30,
        r.y + 11,
        string.format("%d%%  %s", math.floor(prog + 0.5), eta ~= "--" and eta or st),
        16,
        { 0.96, 0.98, 1.0, 0.98 },
        "left"
      )
      if not compact then
        ctx:text(
          r.x + r.w - 14,
          r.y + 12,
          string.format("N %d°  B %d°", noz, bed),
          14,
          { 0.95, 0.78, 0.58, 0.92 },
          "right"
        )
      end
      -- The helper sends 16:9. Fit it inside the tile even at twice the normal width.
      local vw = math.min(r.w - 24, (r.h - 62) * 16 / 9)
      local vh = vw * 9 / 16
      local vx, vy = r.x + (r.w - vw) * 0.5, r.y + 34
      ctx:round_rect(vx - 1, vy - 1, vw + 2, vh + 2, 10, { 0.05, 0.07, 0.11, 0.9 }, 1.2, orange)
      ctx:stream_rect(vx, vy, vw, vh, "prusa-cam", 10)
      return
    end

    if compact then
      ctx:circle(r.x + 20, r.y + 24, 6, state_col)
      ctx:text(r.x + 34, r.y + 13, string.format("%d%%", math.floor(prog + 0.5)), 22, { 0.96, 0.98, 1.0, 0.98 }, "left")
      local bar_x, bar_y, bar_w, bar_h = r.x + pad_x, r.y + 50, r.w - pad_x * 2, 11
      ctx:round_rect(bar_x, bar_y, bar_w, bar_h, 5.5, { 1, 1, 1, 0.14 }, 0, { 0, 0, 0, 0 })
      if prog > 0.5 then
        ctx:round_rect(bar_x, bar_y, math.max(10, bar_w * (prog / 100.0)), bar_h, 5.5, state_col, 0, { 0, 0, 0, 0 })
      end
      ctx:text(r.x + pad_x, r.y + 76, string.format("N %d°  B %d°", noz, bed), 15, { 0.84, 0.9, 0.98, 0.92 }, "left")
      ctx:text(r.x + pad_x, r.y + 104, eta ~= "--" and ("ETA " .. eta) or st, 15, state_col, "left")
      return
    end

    -- Top-bar ergonomic safe zone: keep all telemetry comfortably above the bottom 15% bezel lip!
    ctx:circle(r.x + 26, r.y + 24, 6, state_col)
    local title_txt = wide and (string.upper(tostring(status.name or "PRUSA")) .. "  •  " .. st) or ("PRUSA  " .. st)
    ctx:text(r.x + 40, r.y + 14, title_txt, 18, state_col, "left")
    if stream_live then
      ctx:circle(r.x + r.w - 76, r.y + 24, 5, { 1.0, 0.25, 0.28, 1.0 })
      ctx:text(r.x + r.w - 20, r.y + 15, "LIVE", 15, { 1.0, 0.45, 0.45, 0.95 }, "right")
    end

    local bar_x = r.x + pad_x
    local bar_y = r.y + 44
    local bar_w = r.w - pad_x * 2
    local bar_h = wide and 18 or 14
    ctx:round_rect(bar_x, bar_y, bar_w, bar_h, bar_h * 0.5, { 1, 1, 1, 0.14 }, 0, { 0, 0, 0, 0 })
    if prog > 0.5 then
      ctx:round_rect(bar_x, bar_y, math.max(12, bar_w * (prog / 100.0)), bar_h, bar_h * 0.5, state_col, 0, { 0, 0, 0, 0 })
    end
    ctx:text(bar_x, bar_y + bar_h + 10, string.format("%d%%", math.floor(prog + 0.5)), wide and 32 or 24, { 0.98, 0.99, 1.0, 0.98 }, "left")
    local job = tostring(status.job_name or "")
    if wide and #job > 0 then
      if #job > 32 then job = string.sub(job, 1, 31) .. "…" end
      ctx:text(bar_x + 104, bar_y + bar_h + 16, job, 18, { 0.82, 0.88, 0.96, 0.88 }, "left")
    end
    ctx:text(r.x + r.w - pad_x, bar_y + bar_h + 14, eta ~= "--" and ("ETA " .. eta) or tostring(status.name or ""), wide and 21 or 17, { 0.82, 0.88, 0.96, 0.88 }, "right")

    local ty = bar_y + bar_h + 48
    ctx:text(bar_x, ty, string.format("NOZ %d/%d°C", noz, noz_t), wide and 19 or 16, { 0.98, 0.74, 0.52, 0.96 }, "left")
    ctx:text(r.x + r.w - pad_x, ty, string.format("BED %d/%d°C", bed, bed_t), wide and 19 or 16, { 0.68, 0.86, 1.0, 0.96 }, "right")

  elseif stage == "world_overlay" and vmode == "popup" then
    -- Centered camera popup: Camera Glance (held key) or automatic while printing.
    local ox, oy, ow, oh = 360, 225, 1200, 740
    ctx:round_rect(ox, oy, ow, oh, 24, { 0.03, 0.05, 0.09, 0.94 }, 2.5, orange)

    local img_x, img_y, img_w, img_h = ox + 20, oy + 62, ow - 40, oh - 134
    ctx:round_rect(img_x, img_y, img_w, img_h, 14, { 0.07, 0.09, 0.14, 1.0 }, 1.0, { 1, 1, 1, 0.12 })

    local cam_path = snapshot_image or ""
    local cmode = tostring(status.camera_mode or "")
    if stream_live and ctx.stream_rect then
      -- Live 20 FPS hardware-decoded H.264 right inside the popup rectangle!
      ctx:stream_rect(img_x, img_y, img_w, img_h, "prusa-cam", 14)
    elseif #cam_path > 0 and cmode ~= "none" then
      ctx:image(img_x, img_y, img_w, img_h, cam_path, { 1, 1, 1, 1 })
    elseif cmode == "live" then
      ctx:text(ox + ow * 0.5, oy + oh * 0.46, "Waiting for Buddy3D RTSP camera…", 26, { 0.92, 0.96, 1.0, 0.92 }, "center")
      ctx:text(ox + ow * 0.5, oy + oh * 0.54, "Check RTSP on your camera", 18, { 0.68, 0.78, 0.90, 0.78 }, "center")
    else
      ctx:text(ox + ow * 0.5, oy + oh * 0.44, "No live camera URL configured yet", 28, { 0.88, 0.92, 0.98, 0.9 }, "center")
      ctx:text(ox + ow * 0.5, oy + oh * 0.52, "Enable RTSP on your Buddy3D Camera and set Camera URL in Studio", 20, { 0.68, 0.78, 0.90, 0.78 }, "center")
    end

    if stream_live then
      local pulse = (math.floor(anim_t * 3.0) % 2 == 0) and 1.0 or 0.45
      ctx:circle(ox + 34, oy + 29, 7, { 1.0, 0.24, 0.26, pulse })
      ctx:text(ox + 50, oy + 18, "LIVE CAMERA  •  " .. tostring(status.name or "Prusa"), 22, orange, "left")
    else
      ctx:text(ox + 28, oy + 18, "PRINT CAMERA  •  " .. tostring(status.name or "Prusa"), 22, orange, "left")
    end
    ctx:text(ox + ow - 28, oy + 20, peeking and "Release key to close" or "Auto while printing", 18, { 0.75, 0.82, 0.92, 0.8 }, "right")

    local footer_y = oy + oh - 54
    local noz = math.floor((tonumber(status.nozzle_temp) or 0) + 0.5)
    local noz_t = math.floor((tonumber(status.nozzle_target) or 0) + 0.5)
    local bed = math.floor((tonumber(status.bed_temp) or 0) + 0.5)
    local bed_t = math.floor((tonumber(status.bed_target) or 0) + 0.5)
    local prog = math.floor((tonumber(status.progress) or 0) + 0.5)
    ctx:text(
      ox + 28,
      footer_y,
      string.format("%s   |   Nozzle %d/%dC   |   Bed %d/%dC   |   %d%% (%s)", tostring(status.state or "IDLE"), noz, noz_t, bed, bed_t, prog, fmt_eta(status.time_remaining_min)),
      22,
      { 0.96, 0.98, 1.0, 0.96 },
      "left"
    )
  end
end
