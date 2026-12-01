-- DOOM (Keyboard Edition) — 100% Keyboard-Local 60 FPS 3D Raycaster FPS for Keyglass v2
-- Runs entirely on the Flux keyboard RK3566 (pure sandboxed Lua 5.4, zero shaders/Python/network),
-- requiring ZERO computer connection (works even plugged into a plain USB-C wall charger!).

local HUD_H = 258.0
local VIEW_Y = HUD_H
local VIEW_H = 1080.0 - HUD_H
local VIEW_W = 1920.0
local FOV_PLANE = 1.05
local RAY_COLS = 96
local COL_W = VIEW_W / RAY_COLS

-- Physical Flux ANSI key indices
local K_ESC   = 0
local K_1     = 17
local K_2     = 18
local K_3     = 19
local K_Q     = 32
local K_W     = 33
local K_E     = 34
local K_R     = 35
local K_A     = 47
local K_S     = 48
local K_D     = 49
local K_F     = 50
local K_J     = 53
local K_L     = 55
local K_ENTER = 58
local K_UP    = 72
local K_SPACE = 78
local K_LEFT  = 82
local K_DOWN  = 83
local K_RIGHT = 84

local held = {}
local prev_fire = false
local prev_use = false
local prev_esc = false
local chord_hold = 0.0
local chord_fired = false

-- Game state
local active = false
local mode = "title" -- "title" | "playing" | "dead" | "victory"
local level = 0      -- 0 = E1M1 Hangar, 1 = E1M2 Nuclear Plant
local px, py, pang = 2.2, 3.8, 0.0
local health, armor, ammo = 100, 25, 50
local weapon = 2     -- 1 = Pistol, 2 = Shotgun, 3 = Chaingun
local has_chaingun = false
local fire_cd = 0.0
local muzzle_flash = 0.0
local weapon_kick = 0.0
local hurt_flash = 0.0
local pickup_flash = 0.0
local screen_shake = 0.0
local walk_phase = 0.0
local walk_bob = 0.0
local anim_time = 0.0
local face_timer = 0.0
local face_look = 0
local grin_timer = 0.0
local kills = 0
local total_enemies = 0
local msg_text = ""
local msg_timer = 0.0
local keys_overlay_published = false
local last_status_ms = 0

-- Sliding blast doors: state 0=closed, 1=opening, 2=open, 3=closing
local doors = {
  { x = 10, y = 7,  open = 0.0, state = 0, hold = 0.0 },
  { x = 5,  y = 11, open = 0.0, state = 0, hold = 0.0 },
}

local enemies = {}
local projectiles = {}
local pickups = {}
local zbuf = {}

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function rgba(r, g, b, a)
  return { clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1), a or 1.0 }
end

local function show_msg(txt, dur)
  msg_text = txt
  msg_timer = dur or 2.4
end

-- 16x16 architectural maps (E1M1 Hangar & E1M2 Nuclear Plant)
-- Material IDs:
--   0 = open floor
--   1 = STARGR riveted grey techbase steel
--   2 = STARTAN olive-tan bunker wall
--   3 = Red-brown hellbrick
--   4 = Blast Door 1 (slides up with doors[1].open)
--   5 = Blast Door 2 (slides up with doors[2].open)
--   6 = Glowing crimson EXIT switch monolith
--   7 = Blue-lit computer server pillar
local function cell_at(cx, cy, lvl)
  if cx < 1 or cx >= 15 or cy < 1 or cy >= 15 then return 1 end
  if lvl == 0 then
    if cx == 3 and (cy == 2 or cy == 5) then return 7 end
    if cx == 5 and (cy < 3 or cy >= 5) then return 2 end
    if (cx == 8 or cx == 12) and cy == 2 then return 1 end
    if cy == 7 then
      if cx == 10 then return 4 end
      return 2
    end
    if (cx == 8 and cy == 10) or (cx == 12 and cy == 12) then return 7 end
    if cx == 5 and cy >= 8 then
      if cy == 11 then return 5 end
      return 3
    end
    if cx == 1 and cy == 11 then return 6 end
    if cx == 2 and (cy == 9 or cy == 13) then return 3 end
    return 0
  else
    if cx == 4 and cy >= 2 and cy < 6 and (cy < 3 or cy >= 5) then return 3 end
    if cx == 10 and cy >= 2 and cy < 6 then return 7 end
    if cy == 7 then
      if cx == 7 then return 4 end
      return 1
    end
    if cx == 4 and cy >= 9 and cy < 14 then return 2 end
    if cx == 11 and cy >= 8 then
      if cy == 11 then return 5 end
      return 3
    end
    if cx == 14 and cy == 11 then return 6 end
    return 0
  end
end

local function is_solid(x, y)
  local cx = math.floor(x)
  local cy = math.floor(y)
  local m = cell_at(cx, cy, level)
  if m == 0 then return false end
  if m == 4 and doors[1].open > 0.72 then return false end
  if m == 5 and doors[2].open > 0.72 then return false end
  return true
end

local function is_nukage(x, y)
  if level == 0 then
    local in_pit = (x > 7.15 and x < 13.85 and y > 3.15 and y < 6.85)
    local on_bridge = (x > 9.4 and x < 11.6) or (y > 4.2 and y < 5.4 and x < 10.6)
    return in_pit and not on_bridge
  else
    local in_chan = (x > 5.2 and x < 9.8 and y > 9.2 and y < 13.8)
    local on_walk = (y > 10.8 and y < 12.2)
    return in_chan and not on_walk
  end
end

local function has_los(x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local dist = math.sqrt(dx * dx + dy * dy)
  if dist < 0.1 then return true end
  local steps = math.min(28, math.max(4, math.floor(dist * 3.5)))
  for i = 1, steps - 1 do
    local t = i / steps
    if is_solid(x1 + dx * t, y1 + dy * t) then return false end
  end
  return true
end

local function difficulty_scale()
  local cfg = module.config()
  if cfg.difficulty == "im_too_young_to_die" then return 0.65 end
  if cfg.difficulty == "ultra_violence" then return 1.45 end
  return 1.0
end

local function load_level(lvl, keep_gear)
  level = lvl
  projectiles = {}
  kills = 0
  muzzle_flash, weapon_kick, hurt_flash, pickup_flash, screen_shake = 0, 0, 0, 0, 0
  if not keep_gear then
    health = 100
    armor = 25
    ammo = 50
    weapon = 2
    has_chaingun = false
  else
    health = math.max(health, 75)
    ammo = math.max(ammo, 40)
  end

  if lvl == 0 then
    px, py, pang = 2.1, 3.8, 0.0
    doors[1] = { x = 10, y = 7,  open = 0.0, state = 0, hold = 0.0 }
    doors[2] = { x = 5,  y = 11, open = 0.0, state = 0, hold = 0.0 }
    enemies = {
      { kind = "trooper", x = 7.2,  y = 3.5, hp = 35, max_hp = 35, alive = true, alert = false, cd = 0.9, hit = 0, anim = 0 },
      { kind = "imp",     x = 12.4, y = 4.6, hp = 55, max_hp = 55, alive = true, alert = false, cd = 1.2, hit = 0, anim = 1 },
      { kind = "trooper", x = 10.5, y = 9.4, hp = 35, max_hp = 35, alive = true, alert = false, cd = 0.8, hit = 0, anim = 2 },
      { kind = "imp",     x = 7.4,  y = 12.6, hp = 60, max_hp = 60, alive = true, alert = false, cd = 1.1, hit = 0, anim = 0 },
      { kind = "imp",     x = 13.4, y = 9.6, hp = 60, max_hp = 60, alive = true, alert = false, cd = 1.3, hit = 0, anim = 1 },
      { kind = "imp",     x = 3.2,  y = 11.4, hp = 70, max_hp = 70, alive = true, alert = false, cd = 1.0, hit = 0, anim = 2 },
    }
    pickups = {
      { kind = "ammo",     x = 4.2,  y = 2.0, taken = false },
      { kind = "armor",    x = 13.4, y = 2.2, taken = false },
      { kind = "medkit",   x = 10.5, y = 13.4, taken = false },
      { kind = "chaingun", x = 7.2,  y = 9.2, taken = false },
      { kind = "ammo",     x = 13.5, y = 13.5, taken = false },
    }
    show_msg("E1M1: HANGAR  -  FIND THE RED EXIT SWITCH", 3.5)
  else
    px, py, pang = 2.2, 3.8, 0.0
    doors[1] = { x = 7,  y = 7,  open = 0.0, state = 0, hold = 0.0 }
    doors[2] = { x = 11, y = 11, open = 0.0, state = 0, hold = 0.0 }
    enemies = {
      { kind = "trooper", x = 6.8,  y = 2.8, hp = 40, max_hp = 40, alive = true, alert = false, cd = 0.8, hit = 0, anim = 0 },
      { kind = "imp",     x = 8.4,  y = 5.4, hp = 60, max_hp = 60, alive = true, alert = false, cd = 1.0, hit = 0, anim = 1 },
      { kind = "caco",    x = 13.0, y = 4.2, hp = 110, max_hp = 110, alive = true, alert = false, cd = 1.4, hit = 0, anim = 0 },
      { kind = "imp",     x = 7.5,  y = 11.4, hp = 65, max_hp = 65, alive = true, alert = false, cd = 1.1, hit = 0, anim = 2 },
      { kind = "caco",    x = 10.0, y = 11.5, hp = 120, max_hp = 120, alive = true, alert = false, cd = 1.3, hit = 0, anim = 1 },
      { kind = "imp",     x = 2.4,  y = 12.2, hp = 65, max_hp = 65, alive = true, alert = false, cd = 1.0, hit = 0, anim = 0 },
      { kind = "caco",    x = 13.0, y = 11.4, hp = 130, max_hp = 130, alive = true, alert = false, cd = 1.2, hit = 0, anim = 2 },
    }
    pickups = {
      { kind = "chaingun", x = 3.2,  y = 5.6, taken = false },
      { kind = "medkit",   x = 12.8, y = 2.2, taken = false },
      { kind = "armor",    x = 2.4,  y = 9.4, taken = false },
      { kind = "ammo",     x = 7.4,  y = 11.5, taken = false },
      { kind = "medkit",   x = 10.0, y = 9.0, taken = false },
    }
    show_msg("E1M2: NUCLEAR PLANT  -  CLEAR THE REACTOR", 3.5)
  end
  total_enemies = #enemies
end

local function publish_keys_overlay(on)
  local cfg = module.config()
  if on and cfg.show_controls_on_keys ~= false then
    local rules = {}
    local map = {
      [K_ESC]   = { label = "EXIT", color = "#f87171", sub = "DOOM" },
      [K_1]     = { label = "1",    color = "#cbd5e1", sub = "PIST" },
      [K_2]     = { label = "2",    color = "#fbbf24", sub = "SHOT" },
      [K_3]     = { label = "3",    color = "#f97316", sub = "MINI" },
      [K_W]     = { label = "W",    color = "#38bdf8", sub = "FWD" },
      [K_A]     = { label = "A",    color = "#38bdf8", sub = "LEFT" },
      [K_S]     = { label = "S",    color = "#38bdf8", sub = "BACK" },
      [K_D]     = { label = "D",    color = "#38bdf8", sub = "RGHT" },
      [K_E]     = { label = "USE",  color = "#4ade80", sub = "DOOR" },
      [K_F]     = { label = "FIRE", color = "#ef4444" },
      [K_SPACE] = { label = "FIRE", color = "#ef4444" },
      [K_LEFT]  = { label = "TURN", color = "#a78bfa", sub = "<" },
      [K_RIGHT] = { label = "TURN", color = "#a78bfa", sub = ">" },
    }
    for k = 0, 84 do
      local m = map[k]
      if m then
        table.insert(rules, { key = k, label = m.label, color = m.color, sub = m.sub })
      else
        table.insert(rules, { key = k, label = "", hide = true })
      end
    end
    bus.publish("keys/providers/game-doom", { priority = 95, mode = "replace", rules = rules }, true)
    keys_overlay_published = true
  elseif keys_overlay_published then
    bus.publish("keys/providers/game-doom", nil, true)
    keys_overlay_published = false
  end
end

local function publish_status(now_ms)
  if now_ms - last_status_ms < 500 then return end
  last_status_ms = now_ms
  bus.publish("modules/game-doom/status", {
    active = active,
    mode = mode,
    level = level == 0 and "E1M1" or "E1M2",
    health = math.floor(health),
    armor = math.floor(armor),
    ammo = ammo,
    kills = kills,
    total_enemies = total_enemies,
  }, true)
end

local function enter_doom()
  active = true
  mode = "title"
  load_level(0, false)
  publish_keys_overlay(true)
  publish_status(999999999)
end

local function exit_doom()
  active = false
  mode = "title"
  publish_keys_overlay(false)
  publish_status(999999999)
end

function on_init()
  load_level(0, false)
  publish_keys_overlay(false)
end

function on_event(topic, payload)
  if type(payload) ~= "table" then return end
  if topic == "modules/game-doom/toggle" then
    local act = payload.action or "toggle"
    if act == "stop" then
      exit_doom()
    elseif act == "start" then
      enter_doom()
    elseif act == "restart" then
      active = true
      mode = "playing"
      load_level(level, false)
      publish_keys_overlay(true)
    elseif active then
      exit_doom()
    else
      enter_doom()
    end
  elseif topic == "input/keys/event" then
    local k = payload.key_index
    if math.type(k) ~= "integer" or k < 0 or k > 90 then return end
    if payload.kind == "press" then
      held[k] = true
    elseif payload.kind == "release" then
      held[k] = false
    end
  end
end

local function damage_player(amount)
  if mode ~= "playing" then return end
  local absorbed = math.min(armor, math.floor(amount * 0.45))
  armor = math.max(0, armor - absorbed)
  health = health - (amount - absorbed)
  hurt_flash = math.min(0.65, hurt_flash + 0.45)
  screen_shake = math.min(18.0, screen_shake + 10.0)
  if health <= 0 then
    health = 0
    mode = "dead"
    show_msg("YOU DIED  -  PRESS SPACE TO RESTART", 99)
  end
end

local function fire_weapon()
  if fire_cd > 0 then return end
  if weapon == 1 then
    if ammo < 1 then show_msg("OUT OF AMMO!", 1.2); return end
    ammo = ammo - 1
    fire_cd = 0.24
    muzzle_flash = 0.85
    weapon_kick = 1.0
  elseif weapon == 2 then
    if ammo < 2 then
      weapon = 1
      show_msg("SWITCHED TO PISTOL", 1.2)
      return
    end
    ammo = ammo - 2
    fire_cd = 0.60
    muzzle_flash = 1.2
    weapon_kick = 1.65
    screen_shake = 8.0
  else
    if ammo < 1 then
      weapon = 1
      show_msg("OUT OF AMMO!", 1.2)
      return
    end
    ammo = ammo - 1
    fire_cd = 0.10
    muzzle_flash = 0.95
    weapon_kick = 0.8
    screen_shake = 4.0
  end

  local best_idx = nil
  local best_d = 99.0
  local cone = (weapon == 2) and 0.17 or 0.09
  local dmg_base = (weapon == 2) and 48 or ((weapon == 3) and 16 or 22)

  for i, e in ipairs(enemies) do
    if e.alive then
      local dx, dy = e.x - px, e.y - py
      local d = math.sqrt(dx * dx + dy * dy)
      if d < 12.5 and d < best_d then
        local ea = math.atan(dy, dx)
        local diff = ea - pang
        while diff > math.pi do diff = diff - 2 * math.pi end
        while diff < -math.pi do diff = diff + 2 * math.pi end
        if math.abs(diff) < cone + (0.28 / math.max(d, 0.7)) then
          if has_los(px, py, e.x, e.y) then
            best_d = d
            best_idx = i
          end
        end
      end
    end
  end

  if best_idx then
    local e = enemies[best_idx]
    local falloff = (weapon == 2) and math.max(0.4, 1.15 - best_d * 0.08) or 1.0
    e.hp = e.hp - dmg_base * falloff
    e.hit = 0.18
    e.alert = true
    if e.hp <= 0 then
      e.alive = false
      kills = kills + 1
      if e.kind == "trooper" then
        ammo = math.min(99, ammo + 4)
      end
    end
  end
end

local function try_use()
  local fx = px + math.cos(pang) * 1.35
  local fy = py + math.sin(pang) * 1.35
  local m = cell_at(math.floor(fx), math.floor(fy), level)
  if m == 6 then
    if level == 0 then
      show_msg("E1M1 HANGAR CLEARED! WARPING TO E1M2...", 3.0)
      load_level(1, true)
    else
      mode = "victory"
      show_msg("EPISODE CLEARED! PRESS SPACE TO PLAY AGAIN", 99)
    end
    return
  end
  for i = 1, 2 do
    local d = doors[i]
    local dist = math.sqrt((d.x + 0.5 - px)^2 + (d.y + 0.5 - py)^2)
    if dist < 2.2 then
      if d.state == 0 or d.state == 3 then
        d.state = 1
        show_msg("BLAST DOOR OPENING", 1.2)
      end
      return
    end
  end
end

local function move_with_slide(nx, ny)
  local r = 0.24
  if not is_solid(nx - r, py - r) and not is_solid(nx + r, py - r)
     and not is_solid(nx - r, py + r) and not is_solid(nx + r, py + r) then
    px = nx
  end
  if not is_solid(px - r, ny - r) and not is_solid(px + r, ny - r)
     and not is_solid(px - r, ny + r) and not is_solid(px + r, ny + r) then
    py = ny
  end
end

function on_update(dt, now_ms)
  dt = math.min(dt or 0.016, 0.05)
  anim_time = anim_time + dt
  local cfg = module.config()

  -- Offline chord toggle: hold Esc + Enter for 0.45s anywhere to launch/exit DOOM!
  if cfg.chord_launch ~= false then
    if held[K_ESC] and held[K_ENTER] then
      chord_hold = chord_hold + dt
      if chord_hold >= 0.45 and not chord_fired then
        chord_fired = true
        if active then exit_doom() else enter_doom() end
      end
    else
      chord_hold = 0.0
      chord_fired = false
    end
  end

  if not active then return end

  local esc_now = held[K_ESC] and not held[K_ENTER]
  if esc_now and not prev_esc and not chord_fired then
    prev_esc = true
    exit_doom()
    return
  end
  prev_esc = esc_now

  fire_cd = math.max(0, fire_cd - dt)
  muzzle_flash = math.max(0, muzzle_flash - dt * 8.0)
  weapon_kick = math.max(0, weapon_kick - dt * 7.5)
  hurt_flash = math.max(0, hurt_flash - dt * 2.2)
  pickup_flash = math.max(0, pickup_flash - dt * 2.5)
  screen_shake = math.max(0, screen_shake - dt * 45.0)
  grin_timer = math.max(0, grin_timer - dt)
  if msg_timer > 0 then msg_timer = math.max(0, msg_timer - dt) end

  face_timer = face_timer - dt
  if face_timer <= 0 then
    face_timer = 1.2 + math.random() * 1.4
    face_look = math.random(-1, 1)
  end

  local fire_now = held[K_SPACE] or held[K_F] or (held[K_ENTER] and not held[K_ESC])
  local use_now = held[K_E] or held[K_R]

  if mode == "title" then
    pang = pang + dt * 0.22
    if fire_now and not prev_fire then
      mode = "playing"
      pang = 0.0
    end
    prev_fire = fire_now
    prev_use = use_now
    publish_status(now_ms)
    return
  elseif mode == "dead" or mode == "victory" then
    if fire_now and not prev_fire then
      load_level(mode == "victory" and 0 or level, false)
      mode = "playing"
    end
    prev_fire = fire_now
    prev_use = use_now
    publish_status(now_ms)
    return
  end

  if held[K_1] then weapon = 1 end
  if held[K_2] then weapon = 2 end
  if held[K_3] then
    if has_chaingun then weapon = 3 else show_msg("FIND THE CHAINGUN FIRST!", 1.2) end
  end

  local turn_spd = 2.2 * (tonumber(cfg.turn_sensitivity) or 1.2)
  if held[K_LEFT] or held[K_J] or held[K_Q] then pang = pang - turn_spd * dt end
  if held[K_RIGHT] or held[K_L] then pang = pang + turn_spd * dt end

  local move_spd = 3.4
  local fx, fy = math.cos(pang), math.sin(pang)
  local sx, sy = -fy, fx
  local mx, my = 0.0, 0.0
  if held[K_W] or held[K_UP] then mx = mx + fx; my = my + fy end
  if held[K_S] or held[K_DOWN] then mx = mx - fx; my = my - fy end
  if held[K_A] then mx = mx - sx; my = my - sy end
  if held[K_D] then mx = mx + sx; my = my + sy end
  local mlen = math.sqrt(mx * mx + my * my)
  if mlen > 0.01 then
    move_with_slide(px + (mx / mlen) * move_spd * dt, py + (my / mlen) * move_spd * dt)
    walk_phase = walk_phase + dt * 9.5
    walk_bob = math.sin(walk_phase) * 14.0
  else
    walk_bob = walk_bob * (1.0 - math.min(1.0, dt * 10.0))
  end

  if is_nukage(px, py) then
    damage_player(6.0 * dt)
  end

  if fire_now then
    if weapon == 3 or not prev_fire or fire_cd <= 0 then
      fire_weapon()
    end
  end
  if use_now and not prev_use then
    try_use()
  end
  prev_fire = fire_now
  prev_use = use_now

  for i = 1, 2 do
    local d = doors[i]
    if d.state == 1 then
      d.open = math.min(1.0, d.open + dt * 1.4)
      if d.open >= 1.0 then d.state = 2; d.hold = 6.0 end
    elseif d.state == 2 then
      d.hold = d.hold - dt
      if d.hold <= 0 then
        local dist = math.sqrt((d.x + 0.5 - px)^2 + (d.y + 0.5 - py)^2)
        if dist > 1.3 then d.state = 3 end
      end
    elseif d.state == 3 then
      d.open = math.max(0.0, d.open - dt * 1.2)
      if d.open <= 0.0 then d.state = 0 end
    end
  end

  for _, p in ipairs(pickups) do
    if not p.taken then
      local dist = math.sqrt((p.x - px)^2 + (p.y - py)^2)
      if dist < 0.65 then
        local grabbed = false
        if p.kind == "medkit" and health < 100 then
          health = math.min(100, health + 28); grabbed = true; show_msg("PICKED UP A MEDKIT (+28 HP)", 1.8)
        elseif p.kind == "ammo" and ammo < 99 then
          ammo = math.min(99, ammo + 18); grabbed = true; show_msg("PICKED UP AMMO CRATE (+18)", 1.8)
        elseif p.kind == "armor" and armor < 100 then
          armor = math.min(100, armor + 50); grabbed = true; show_msg("PICKED UP SECURITY ARMOR (+50)", 1.8)
        elseif p.kind == "chaingun" then
          has_chaingun = true; weapon = 3; ammo = math.min(99, ammo + 25); grabbed = true
          show_msg("YOU GOT THE CHAINGUN! (KEY 3)", 2.5)
        end
        if grabbed then
          p.taken = true
          pickup_flash = 0.42
          grin_timer = 1.4
        end
      end
    end
  end

  local dscale = difficulty_scale()
  for _, e in ipairs(enemies) do
    if e.alive then
      e.hit = math.max(0, e.hit - dt)
      e.anim = e.anim + dt * 4.5
      local dx, dy = px - e.x, py - e.y
      local dist = math.sqrt(dx * dx + dy * dy)
      if not e.alert and dist < 9.5 and has_los(e.x, e.y, px, py) then
        e.alert = true
      end
      if e.alert then
        local stop_d = (e.kind == "trooper") and 3.4 or 2.5
        if dist > stop_d then
          local spd = (e.kind == "caco") and 1.25 or 1.1
          local nx = e.x + (dx / dist) * spd * dt
          local ny = e.y + (dy / dist) * spd * dt
          if not is_solid(nx, e.y) then e.x = nx end
          if not is_solid(e.x, ny) then e.y = ny end
        end
        e.cd = e.cd - dt
        if e.cd <= 0 and dist < 10.5 and has_los(e.x, e.y, px, py) then
          if e.kind == "trooper" then
            e.cd = (1.55 / dscale) + math.random() * 0.5
            damage_player(math.floor(7 * dscale))
          else
            e.cd = (1.85 / dscale) + math.random() * 0.6
            local pspd = (e.kind == "caco") and 4.8 or 4.2
            table.insert(projectiles, {
              x = e.x, y = e.y,
              vx = (dx / dist) * pspd, vy = (dy / dist) * pspd,
              kind = e.kind,
              dmg = math.floor(((e.kind == "caco") and 16 or 12) * dscale),
              life = 4.0,
            })
          end
        end
      end
    end
  end

  local keep = {}
  for _, pr in ipairs(projectiles) do
    pr.life = pr.life - dt
    pr.x = pr.x + pr.vx * dt
    pr.y = pr.y + pr.vy * dt
    if ((pr.x - px)^2 + (pr.y - py)^2) < 0.22 then
      damage_player(pr.dmg)
    elseif pr.life > 0 and not is_solid(pr.x, pr.y) then
      table.insert(keep, pr)
    end
  end
  projectiles = keep

  publish_status(now_ms)
end

-- Crisp 160-column 3D DDA Raycaster rendered directly to Canvas2D (100% portable across
-- Mali-G52 RK3566, Metal, Vulkan, and DirectX12 — zero shader compiler quirks!)
local function render_3d_world(ctx)
  local horizon = VIEW_Y + VIEW_H * 0.5 + walk_bob + math.sin(anim_time * 48.0) * screen_shake

  -- 1. Phobos crimson mountain sky & bunker ceiling bands
  ctx:rect(0, VIEW_Y, VIEW_W, math.max(0, horizon - VIEW_Y), "#1a0b0e")
  ctx:rect(0, VIEW_Y + (horizon - VIEW_Y) * 0.35, VIEW_W, math.max(0, (horizon - VIEW_Y) * 0.65), "#3b1414")
  ctx:rect(0, VIEW_Y + (horizon - VIEW_Y) * 0.68, VIEW_W, math.max(0, (horizon - VIEW_Y) * 0.32), "#5e1e16")

  -- Distant Phobos jagged mountain silhouette along horizon (16 coarse ridges for fast RK3566 fill!)
  local sky_off = (pang / (2 * math.pi)) * 16.0
  for i = 0, 15 do
    local x0 = i * (VIEW_W / 16.0)
    local h = 28 + math.sin((i + sky_off) * 1.1) * 26 + math.cos((i + sky_off) * 2.3) * 16
    ctx:rect(x0, horizon - h, VIEW_W / 16.0 + 1.0, h, "#1e0c0d")
  end

  -- 2. Textured floor gradient bands (dark horizon -> metallic steel foreground)
  local fh = 1080.0 - horizon
  if fh > 0 then
    ctx:rect(0, horizon, VIEW_W, fh, "#1a1c21")
    ctx:rect(0, horizon + fh * 0.25, VIEW_W, fh * 0.75, "#23262d")
    ctx:rect(0, horizon + fh * 0.55, VIEW_W, fh * 0.45, "#2d313a")
    -- Glowing radioactive green nukage shimmer in E1M1 courtyard / E1M2 reactor channel
    if (level == 0 and px > 5.2 and py < 7.2) or (level == 1 and py > 7.5 and px > 4.2 and px < 11.2) then
      local glow = 0.55 + 0.15 * math.sin(anim_time * 3.5)
      ctx:rect(0, horizon + fh * 0.38, VIEW_W, fh * 0.28, rgba(0.08, 0.48 * glow, 0.12, 0.55))
    end
  end

  -- 3. 160-column DDA raycast walls (also fills exact zbuf[0..159] for sprite occlusion!)
  local dir_x, dir_y = math.cos(pang), math.sin(pang)
  local pln_x, pln_y = -dir_y * FOV_PLANE, dir_x * FOV_PLANE

  for col = 0, RAY_COLS - 1 do
    local vx = (col + 0.5) / RAY_COLS * 2.0 - 1.0
    local rx = dir_x + pln_x * vx
    local ry = dir_y + pln_y * vx
    local mx, my = math.floor(px), math.floor(py)
    local ddx = (math.abs(rx) < 1e-5) and 1e6 or math.abs(1.0 / rx)
    local ddy = (math.abs(ry) < 1e-5) and 1e6 or math.abs(1.0 / ry)
    local sx, sdx
    if rx < 0 then sx = -1; sdx = (px - mx) * ddx else sx = 1; sdx = (mx + 1 - px) * ddx end
    local sy, sdy
    if ry < 0 then sy = -1; sdy = (py - my) * ddy else sy = 1; sdy = (my + 1 - py) * ddy end

    local hit_mat, side, dist, open_f = 0, 0, 22.0, 0.0
    for _ = 1, 26 do
      if sdx < sdy then
        sdx = sdx + ddx; mx = mx + sx; side = 0
      else
        sdy = sdy + ddy; my = my + sy; side = 1
      end
      local m = cell_at(mx, my, level)
      if m > 0 then
        local of = (m == 4 and doors[1].open) or (m == 5 and doors[2].open) or 0.0
        if of < 0.92 then
          hit_mat = m
          open_f = of
          dist = (side == 0) and (sdx - ddx) or (sdy - ddy)
          break
        end
      end
    end

    dist = math.max(0.10, dist)
    zbuf[col] = dist

    if hit_mat > 0 then
      local wall_h = (VIEW_H * 0.94) / dist
      local y_top = horizon - wall_h * 0.5
      local eff_h = wall_h * (1.0 - open_f * 0.95)
      if eff_h > 2.0 then
        local wx = (side == 0) and (py + dist * ry) or (px + dist * rx)
        wx = wx - math.floor(wx)

        -- Material palette + procedural panel seams
        local r, g, b = 0.44, 0.48, 0.54
        if hit_mat == 1 then
          -- STARGR techbase steel
          r, g, b = 0.44, 0.49, 0.56
          if wx < 0.06 or wx > 0.94 then r, g, b = r * 0.55, g * 0.55, b * 0.55 end
        elseif hit_mat == 2 then
          -- STARTAN olive-tan bunker
          r, g, b = 0.52, 0.49, 0.36
          if wx < 0.05 or wx > 0.95 or (wx > 0.48 and wx < 0.52) then r, g, b = r * 0.62, g * 0.62, b * 0.62 end
        elseif hit_mat == 3 then
          -- Hellbrick red-brown
          r, g, b = 0.58, 0.24, 0.16
          if wx < 0.07 or wx > 0.93 or (wx > 0.47 and wx < 0.53) then r, g, b = 0.24, 0.10, 0.08 end
        elseif hit_mat == 4 or hit_mat == 5 then
          -- Sliding hazard blast door (steel + center seam)
          r, g, b = 0.38, 0.42, 0.48
          if math.abs(wx - 0.5) < 0.05 then r, g, b = 0.14, 0.15, 0.18 end
        elseif hit_mat == 6 then
          -- Glowing crimson EXIT switch monolith!
          local pulse = 0.72 + 0.28 * math.sin(anim_time * 6.0)
          r, g, b = 0.32, 0.30, 0.36
          if wx > 0.25 and wx < 0.75 then r, g, b = 0.95 * pulse, 0.14, 0.12 end
        elseif hit_mat == 7 then
          -- Blue-lit computer core server banks
          r, g, b = 0.18, 0.24, 0.34
          if wx > 0.14 and wx < 0.86 then
            local led = 0.65 + 0.35 * math.sin(anim_time * 5.0 + col * 0.4)
            r, g, b = 0.10, 0.56 * led, 0.78 * led
          end
        end

        -- Directional N/S vs E/W shading + distance fog + muzzle flash light!
        local shade = (side == 1) and 0.72 or 1.0
        local fog = clamp(1.0 - dist / 13.5, 0.16, 1.0)
        local flash = muzzle_flash * clamp(1.3 - dist * 0.22, 0.0, 1.0)
        local k = shade * fog
        r = r * k + 0.65 * flash
        g = g * k + 0.36 * flash
        b = b * k + 0.12 * flash

        local x0 = col * COL_W
        local cy_top = math.max(VIEW_Y, y_top)
        local cy_bot = math.min(1080.0, y_top + eff_h)
        if cy_bot > cy_top then
          ctx:rect(x0, cy_top, COL_W + 0.6, cy_bot - cy_top, rgba(r, g, b, 1.0))

          -- Subtle horizontal detail band for doors, tech LEDs, and grime trim
          if hit_mat == 4 or hit_mat == 5 then
            -- Yellow/black hazard stripe at bottom of blast door!
            local band_h = math.min(eff_h * 0.16, 26.0)
            local stripe = ((math.floor(wx * 8.0) % 2) == 0)
            local sy0 = math.max(VIEW_Y, y_top + eff_h - band_h)
            if cy_bot > sy0 then
              ctx:rect(x0, sy0, COL_W + 0.6, cy_bot - sy0, stripe and rgba(0.92 * k, 0.70 * k, 0.08 * k, 1.0) or rgba(0.10, 0.10, 0.12, 1.0))
            end
          elseif hit_mat == 1 and wx > 0.32 and wx < 0.68 then
            local ly = y_top + eff_h * 0.22
            local lh = math.max(3.0, eff_h * 0.045)
            if ly >= VIEW_Y and ly + lh <= 1080.0 then
              ctx:rect(x0, ly, COL_W + 0.6, lh, rgba(0.18 * fog, 0.78 * fog, 0.96 * fog, 1.0))
            end
          elseif hit_mat == 6 and wx > 0.28 and wx < 0.72 then
            local ey = y_top + eff_h * 0.26
            local eh = eff_h * 0.42
            if ey >= VIEW_Y and ey + eh <= 1080.0 then
              ctx:rect(x0, ey, COL_W + 0.6, eh, rgba(1.0, 0.18, 0.14, 1.0))
            end
          end
        end
      end
    end
  end
end

local function project_sprite(wx, wy)
  local dx, dy = wx - px, wy - py
  local dir_x, dir_y = math.cos(pang), math.sin(pang)
  local pln_x, pln_y = -dir_y * FOV_PLANE, dir_x * FOV_PLANE
  local inv_det = 1.0 / (pln_x * dir_y - dir_x * pln_y)
  local tx = inv_det * (dir_y * dx - dir_x * dy)
  local tz = inv_det * (-pln_y * dx + pln_x * dy)
  if tz <= 0.22 or tz > 16.0 then return nil end
  local ndc_x = tx / tz
  if ndc_x < -1.25 or ndc_x > 1.25 then return nil end
  local sx = (ndc_x * 0.5 + 0.5) * VIEW_W
  local col = clamp(math.floor((ndc_x * 0.5 + 0.5) * RAY_COLS), 0, RAY_COLS - 1)
  if tz > (zbuf[col] or 22.0) + 0.14 then return nil end
  local h = (VIEW_H * 0.92) / tz
  local sy = VIEW_Y + VIEW_H * 0.5 + walk_bob + math.sin(anim_time * 48.0) * screen_shake
  return sx, sy, tz, h
end

local function draw_enemy(ctx, e, sx, sy, h)
  local flash = e.hit and e.hit > 0
  if not e.alive then
    local dy = sy + h * 0.38
    local c = (e.kind == "caco") and "#7f1d1d" or "#5c3a28"
    ctx:ellipse(sx, dy, h * 0.34, h * 0.10, c)
    ctx:ellipse(sx + h * 0.08, dy + h * 0.02, h * 0.22, h * 0.06, "#991b1b")
    return
  end
  local bob = math.sin(e.anim) * h * 0.03
  if e.kind == "trooper" then
    local body_c = flash and "#ffffff" or "#4d5d42"
    local skin_c = flash and "#ffffff" or "#d6a47c"
    ctx:rect(sx - h * 0.14, sy + h * 0.14, h * 0.10, h * 0.32, "#2d332c")
    ctx:rect(sx + h * 0.04, sy + h * 0.14, h * 0.10, h * 0.32, "#2d332c")
    ctx:round_rect(sx - h * 0.19, sy - h * 0.18 + bob, h * 0.38, h * 0.34, h * 0.05, body_c)
    ctx:rect(sx - h * 0.24, sy - h * 0.03 + bob, h * 0.48, h * 0.06, "#1f2937")
    ctx:circle(sx, sy - h * 0.28 + bob, h * 0.12, skin_c)
    ctx:rect(sx - h * 0.11, sy - h * 0.38 + bob, h * 0.22, h * 0.09, "#365314")
    ctx:rect(sx - h * 0.06, sy - h * 0.29 + bob, h * 0.04, h * 0.03, "#ef4444")
    ctx:rect(sx + h * 0.02, sy - h * 0.29 + bob, h * 0.04, h * 0.03, "#ef4444")
  elseif e.kind == "imp" then
    local hide = flash and "#ffffff" or "#7c4a2d"
    local dark = flash and "#fed7aa" or "#4a2715"
    ctx:rect(sx - h * 0.16, sy + h * 0.14, h * 0.11, h * 0.33, dark)
    ctx:rect(sx + h * 0.05, sy + h * 0.14, h * 0.11, h * 0.33, dark)
    ctx:round_rect(sx - h * 0.22, sy - h * 0.20 + bob, h * 0.44, h * 0.36, h * 0.08, hide)
    ctx:circle(sx - h * 0.21, sy - h * 0.18 + bob, h * 0.05, "#e5e7eb")
    ctx:circle(sx + h * 0.21, sy - h * 0.18 + bob, h * 0.05, "#e5e7eb")
    ctx:circle(sx + h * 0.24, sy - h * 0.04 + bob, h * 0.07, "#f97316")
    ctx:circle(sx, sy - h * 0.30 + bob, h * 0.13, hide)
    ctx:circle(sx - h * 0.045, sy - h * 0.32 + bob, h * 0.028, "#ff2222")
    ctx:circle(sx + h * 0.045, sy - h * 0.32 + bob, h * 0.028, "#ff2222")
    ctx:rect(sx - h * 0.06, sy - h * 0.24 + bob, h * 0.12, h * 0.03, "#fde68a")
  else
    local cy = sy - h * 0.14 + bob * 1.8
    local r = h * 0.28
    ctx:circle(sx, cy, r, flash and "#ffffff" or "#b91c1c")
    ctx:circle(sx, cy - r * 0.12, r * 0.85, flash and "#fee2e2" or "#dc2626")
    ctx:circle(sx - r * 0.72, cy - r * 0.65, r * 0.22, "#fef3c7")
    ctx:circle(sx + r * 0.72, cy - r * 0.65, r * 0.22, "#fef3c7")
    ctx:circle(sx, cy - r * 0.18, r * 0.30, "#22c55e")
    ctx:circle(sx, cy - r * 0.18, r * 0.13, "#052e16")
    ctx:ellipse(sx, cy + r * 0.36, r * 0.56, r * 0.26, "#1e1b4b")
    ctx:rect(sx - r * 0.38, cy + r * 0.20, r * 0.76, r * 0.10, "#f8fafc")
  end
end

local function draw_pickup(ctx, p, sx, sy, h)
  local by = sy + h * 0.34
  local s = h * 0.24
  if p.kind == "medkit" then
    ctx:round_rect(sx - s * 0.65, by - s * 0.45, s * 1.3, s * 0.9, 4, "#f1f5f9")
    ctx:rect(sx - s * 0.16, by - s * 0.32, s * 0.32, s * 0.64, "#dc2626")
    ctx:rect(sx - s * 0.36, by - s * 0.12, s * 0.72, s * 0.24, "#dc2626")
  elseif p.kind == "ammo" then
    ctx:round_rect(sx - s * 0.65, by - s * 0.4, s * 1.3, s * 0.8, 4, "#92400e")
    ctx:rect(sx - s * 0.55, by - s * 0.12, s * 1.1, s * 0.24, "#facc15")
  elseif p.kind == "armor" then
    ctx:round_rect(sx - s * 0.6, by - s * 0.55, s * 1.2, s * 1.05, 8, "#2563eb")
    ctx:round_rect(sx - s * 0.38, by - s * 0.35, s * 0.76, s * 0.65, 5, "#60a5fa")
  elseif p.kind == "chaingun" then
    ctx:round_rect(sx - s * 0.85, by - s * 0.30, s * 1.7, s * 0.52, 6, "#64748b")
    ctx:rect(sx - s * 0.95, by - s * 0.18, s * 0.9, s * 0.28, "#e2e8f0")
    ctx:rect(sx + s * 0.15, by - s * 0.22, s * 0.6, s * 0.36, "#f59e0b")
  end
end

local function draw_weapon(ctx)
  local bx = VIEW_W * 0.5 + math.sin(walk_phase * 0.5) * 24.0
  local by = 1080.0 + math.abs(math.cos(walk_phase * 0.5)) * 18.0 + weapon_kick * 54.0

  if muzzle_flash > 0.12 then
    local mr = 55.0 + muzzle_flash * 68.0
    local my = by - ((weapon == 2) and 295 or 265)
    ctx:circle(bx, my, mr, "#f97316")
    ctx:circle(bx, my, mr * 0.64, "#fde047")
    ctx:circle(bx, my, mr * 0.32, "#ffffff")
  end

  if weapon == 1 then
    ctx:round_rect(bx - 42, by - 230, 84, 155, 10, "#475569")
    ctx:rect(bx - 28, by - 245, 56, 36, "#94a3b8")
    ctx:rect(bx - 12, by - 255, 24, 18, "#0f172a")
    ctx:round_rect(bx - 56, by - 95, 112, 110, 18, "#c28e65")
  elseif weapon == 2 then
    ctx:round_rect(bx - 36, by - 295, 72, 200, 12, "#334155")
    ctx:rect(bx - 22, by - 310, 44, 48, "#94a3b8")
    ctx:rect(bx - 14, by - 316, 28, 18, "#020617")
    ctx:round_rect(bx - 48, by - 160, 96, 70, 10, "#78350f")
    ctx:round_rect(bx - 62, by - 98, 124, 115, 20, "#c28e65")
  else
    ctx:round_rect(bx - 92, by - 245, 184, 165, 14, "#334155")
    for i = -2, 2 do
      local ox = i * 28 + math.sin(walk_phase * 4.0) * (fire_cd > 0 and 5 or 0)
      ctx:rect(bx + ox - 8, by - 312, 16, 95, "#94a3b8")
    end
    ctx:rect(bx - 76, by - 256, 152, 24, "#1e293b")
    ctx:rect(bx - 66, by - 210, 132, 20, "#f59e0b")
    ctx:round_rect(bx - 72, by - 88, 144, 105, 18, "#b45309")
  end
end

local function draw_doomguy_face(ctx, cx, cy)
  ctx:round_rect(cx - 72, cy - 88, 144, 176, 10, "#1e2026", 3, "#64748b")
  if health <= 0 then
    ctx:circle(cx, cy - 10, 44, "#e2e8f0")
    ctx:rect(cx - 24, cy + 20, 48, 28, "#e2e8f0")
    ctx:circle(cx - 16, cy - 14, 11, "#0f172a")
    ctx:circle(cx + 16, cy - 14, 11, "#0f172a")
    ctx:rect(cx - 16, cy + 32, 32, 6, "#0f172a")
    return
  end
  local skin = (hurt_flash > 0.15) and "#fca5a5" or "#e0ac84"
  ctx:round_rect(cx - 44, cy - 62, 88, 36, 12, "#451a03")
  ctx:round_rect(cx - 40, cy - 42, 80, 96, 22, skin)
  if health < 50 then
    ctx:circle(cx + 18, cy + 10, 10, "#b91c1c")
    ctx:rect(cx - 22, cy - 28, 14, 6, "#991b1b")
  end
  local ex = face_look * 6
  ctx:rect(cx - 26, cy - 14, 18, 10, "#f8fafc")
  ctx:rect(cx + 8,  cy - 14, 18, 10, "#f8fafc")
  ctx:rect(cx - 20 + ex, cy - 13, 8, 8, "#0f172a")
  ctx:rect(cx + 14 + ex, cy - 13, 8, 8, "#0f172a")
  ctx:rect(cx - 28, cy - 22, 22, 5, "#451a03")
  ctx:rect(cx + 6,  cy - 22, 22, 5, "#451a03")
  if grin_timer > 0 then
    ctx:round_rect(cx - 20, cy + 20, 40, 14, 5, "#f8fafc")
  elseif hurt_flash > 0.12 then
    ctx:round_rect(cx - 16, cy + 20, 32, 18, 6, "#7f1d1d")
  else
    ctx:rect(cx - 16, cy + 24, 32, 6, "#5c2d16")
  end
end

local function draw_automap(ctx, x0, y0, size)
  ctx:round_rect(x0 - 6, y0 - 6, size + 12, size + 12, 8, "#0b1116", 2, "#475569")
  local cell_px = size / 16.0
  for cy = 0, 15 do
    for cx = 0, 15 do
      local m = cell_at(cx, cy, level)
      if m > 0 then
        local c = "#475569"
        if m == 4 or m == 5 then c = "#eab308"
        elseif m == 6 then c = "#ef4444"
        elseif m == 7 then c = "#38bdf8" end
        ctx:rect(x0 + cx * cell_px, y0 + cy * cell_px, cell_px - 0.5, cell_px - 0.5, c)
      elseif is_nukage(cx + 0.5, cy + 0.5) then
        ctx:rect(x0 + cx * cell_px, y0 + cy * cell_px, cell_px - 0.5, cell_px - 0.5, "#15803d")
      end
    end
  end
  for _, e in ipairs(enemies) do
    if e.alive then
      ctx:circle(x0 + e.x * cell_px, y0 + e.y * cell_px, 3.2, "#ef4444")
    end
  end
  local pxx = x0 + px * cell_px
  local pyy = y0 + py * cell_px
  ctx:circle(pxx, pyy, 4.2, "#22c55e")
  ctx:line(pxx, pyy, pxx + math.cos(pang) * 11.0, pyy + math.sin(pang) * 11.0, 2.5, "#86efac")
end

local function draw_status_bar(ctx)
  ctx:rect(0, 0, 1920, HUD_H, "#13151a")
  ctx:rect(0, HUD_H - 4, 1920, 4, "#64748b")

  ctx:round_rect(20, 18, 290, 218, 10, "#1c1f26", 2, "#475569")
  ctx:text(165, 34, "AMMO", 26, "#94a3b8", "center")
  ctx:text(165, 76, tostring(ammo), 86, "#ef4444", "center")
  local wname = (weapon == 1 and "1 PISTOL") or (weapon == 2 and "2 SHOTGUN") or "3 CHAINGUN"
  ctx:text(165, 190, wname, 22, "#facc15", "center")

  ctx:round_rect(330, 18, 290, 218, 10, "#1c1f26", 2, "#475569")
  ctx:text(475, 34, "HEALTH", 26, "#94a3b8", "center")
  local hcol = (health > 50 and "#ef4444") or (health > 25 and "#f59e0b") or "#ff2222"
  ctx:text(475, 86, string.format("%d%%", math.floor(health)), 82, hcol, "center")

  draw_doomguy_face(ctx, 725, 127)

  ctx:round_rect(828, 18, 280, 218, 10, "#1c1f26", 2, "#475569")
  ctx:text(968, 34, "ARMOR", 26, "#94a3b8", "center")
  ctx:text(968, 86, string.format("%d%%", math.floor(armor)), 82, "#38bdf8", "center")

  ctx:round_rect(1128, 18, 490, 218, 10, "#1c1f26", 2, "#475569")
  ctx:text(1373, 34, level == 0 and "E1M1: HANGAR" or "E1M2: NUCLEAR PLANT", 30, "#f97316", "center")
  ctx:text(1373, 92, string.format("KILLS  %d / %d", kills, total_enemies), 34, "#e2e8f0", "center")
  ctx:text(1373, 152, "WASD MOVE  |  <-/-> TURN  |  SPACE FIRE  |  E USE", 19, "#94a3b8", "center")
  ctx:text(1373, 190, "ESC TO EXIT DOOM", 19, "#f87171", "center")

  draw_automap(ctx, 1656, 22, 210)
end

function on_render(ctx, stage)
  if stage == "tile" then
    if active then return end
    local r = module.slot_rect()
    if not r then return end
    local cx = r.x + r.w * 0.5
    ctx:clip(r.x, r.y, r.w, r.h)
    ctx:round_rect(r.x + 8, r.y + 8, r.w - 16, r.h - 16, 16, "#1f1215", 2, "#b91c1c")
    ctx:text(cx, r.y + 42, "DOOM", 58, "#ef4444", "center")
    ctx:text(cx, r.y + 114, "KEYBOARD EDITION", 20, "#fca5a5", "center")
    ctx:text(cx, r.y + 162, "ESC + ENTER TO PLAY", 18, "#94a3b8", "center")
    ctx:clear_clip()
    return
  end

  if not active then return end

  if stage == "under_key" then
    -- Render 3D raycasted world right beneath keycaps so control legends stay legible on top!
    render_3d_world(ctx)
    return
  end

  if stage == "world_overlay" then
    -- Z-sorted sprites (clipped cleanly behind walls via exact 160-column zbuf!)
    local sprites = {}
    for _, e in ipairs(enemies) do
      local sx, sy, tz, h = project_sprite(e.x, e.y)
      if sx then table.insert(sprites, { tz = tz, kind = "enemy", ref = e, sx = sx, sy = sy, h = h }) end
    end
    for _, p in ipairs(pickups) do
      if not p.taken then
        local sx, sy, tz, h = project_sprite(p.x, p.y)
        if sx then table.insert(sprites, { tz = tz, kind = "pickup", ref = p, sx = sx, sy = sy, h = h }) end
      end
    end
    for _, pr in ipairs(projectiles) do
      local sx, sy, tz, h = project_sprite(pr.x, pr.y)
      if sx then table.insert(sprites, { tz = tz, kind = "proj", ref = pr, sx = sx, sy = sy, h = h }) end
    end
    table.sort(sprites, function(a, b) return a.tz > b.tz end)

    for _, sp in ipairs(sprites) do
      if sp.kind == "enemy" then
        draw_enemy(ctx, sp.ref, sp.sx, sp.sy, sp.h)
      elseif sp.kind == "pickup" then
        draw_pickup(ctx, sp.ref, sp.sx, sp.sy, sp.h)
      elseif sp.kind == "proj" then
        local rad = math.max(8, sp.h * 0.14)
        local c1 = (sp.ref.kind == "caco") and "#38bdf8" or "#f97316"
        local c2 = (sp.ref.kind == "caco") and "#e0f2fe" or "#fef08a"
        ctx:circle(sp.sx, sp.sy, rad, c1)
        ctx:circle(sp.sx, sp.sy, rad * 0.55, c2)
      end
    end

    -- Hurt / pickup full-viewport color flash
    if hurt_flash > 0.02 then
      ctx:rect(0, VIEW_Y, VIEW_W, VIEW_H, rgba(0.92, 0.06, 0.04, hurt_flash * 0.55))
    elseif pickup_flash > 0.02 then
      ctx:rect(0, VIEW_Y, VIEW_W, VIEW_H, rgba(0.95, 0.88, 0.30, pickup_flash * 0.35))
    end

    if mode == "playing" then
      draw_weapon(ctx)
      local cx, cy = VIEW_W * 0.5, VIEW_Y + VIEW_H * 0.5
      ctx:line(cx - 14, cy, cx - 5, cy, 3, "#f8fafc")
      ctx:line(cx + 5, cy, cx + 14, cy, 3, "#f8fafc")
      ctx:line(cx, cy - 14, cx, cy - 5, 3, "#f8fafc")
      ctx:line(cx, cy + 5, cx, cy + 14, 3, "#f8fafc")
    end

    draw_status_bar(ctx)

    if msg_timer > 0 and #msg_text > 0 then
      ctx:round_rect(VIEW_W * 0.5 - 420, VIEW_Y + 20, 840, 56, 10, "#0b0d12", 2, "#ef4444")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 34, msg_text, 28, "#fef08a", "center")
    end

    if mode == "title" then
      ctx:round_rect(VIEW_W * 0.5 - 440, VIEW_Y + 150, 880, 360, 18, "#0d090a", 4, "#dc2626")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 178, "DOOM", 118, "#ef4444", "center")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 312, "KEYBOARD EDITION  -  100% ON-DEVICE", 30, "#facc15", "center")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 372, "PRESS SPACE OR F TO START", 34, "#ffffff", "center")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 440, "ESC TO EXIT  |  WASD MOVE  |  <-/-> TURN  |  E OPEN DOORS", 22, "#94a3b8", "center")
    elseif mode == "dead" then
      ctx:round_rect(VIEW_W * 0.5 - 380, VIEW_Y + 210, 760, 240, 16, "#1f0808", 4, "#ef4444")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 245, "YOU DIED", 96, "#ef4444", "center")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 370, "PRESS SPACE TO RESTART  |  ESC TO EXIT", 28, "#f8fafc", "center")
    elseif mode == "victory" then
      ctx:round_rect(VIEW_W * 0.5 - 420, VIEW_Y + 190, 840, 270, 16, "#091710", 4, "#22c55e")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 225, "EPISODE CLEARED!", 76, "#4ade80", "center")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 332, string.format("KILLS: %d / %d  |  HEALTH: %d%%", kills, total_enemies, math.floor(health)), 32, "#fef08a", "center")
      ctx:text(VIEW_W * 0.5, VIEW_Y + 394, "PRESS SPACE TO PLAY AGAIN  |  ESC TO EXIT", 26, "#e2e8f0", "center")
    end
  end
end
