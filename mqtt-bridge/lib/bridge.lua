-- mqtt-bridge host side (runs in keyglassd's host Lua runtime, where `net` exists).
--
-- Bridges the Keyglass bus and an MQTT broker:
-- - Each configured button is declared to Keyglass as a key action (bindable on any key/layer).
--   Pressing it publishes `{"event_type": "press"|"release"}` on `<base>/<node>/button/<id>`, and
--   optionally a command payload on a topic you choose (e.g. `zigbee2mqtt/office/set`).
-- - A button's `state_topic` drives how its keycap looks: active from the observed value, a
--   "pending" breath between a press and the next observed update, optional value text.
-- - With Home Assistant discovery on, the keyboard appears in HA as a device with one `event`
--   entity per button, so HA automations (on stable entity ids) decide what a press means.
--
-- Nothing it publishes for presses or commands is retained (a retained command would fire again
-- whenever a client reconnects); only discovery configs and availability are retained.
-- Everything it knows is on retained Keyglass topics: `modules/mqtt-bridge/status` (connection,
-- errors, per-button detail) and `modules/mqtt-bridge/faces` (what keycaps and the tile draw).

local mqtt = require("lib.mqtt")

local B = {}

local KEY_TOPIC = "modules/mqtt-bridge/key"
local FACES_TOPIC = "modules/mqtt-bridge/faces"
local STATUS_TOPIC = "modules/mqtt-bridge/status"
local DECLARE_TOPIC = "system/actions/declared/" .. module.id()
local PENDING_TIMEOUT_S = 6.0      -- HA recalls take ~2.5 s
local REPUBLISH_S = 30.0           -- re-assert retained declarations/faces now and then

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function slug(s) return (string.lower(trim(s)):gsub("[^a-z0-9_-]+", "_"):gsub("^_+", ""):gsub("_+$", "")) end
local function as_bool(v, default)
  if type(v) == "boolean" then return v end
  if type(v) == "string" then return ({ ["1"] = true, ["true"] = true, yes = true, on = true })[string.lower(v)] == true end
  if v == nil then return default == true end
  return v ~= 0
end
local function str(v) return v == nil and "" or tostring(v) end

local function load_config()
  local cfg = module.config() or {}
  local node = slug(cfg.node_id or "")
  if #node == 0 then node = "keyglass" end
  local buttons, problems, seen = {}, {}, {}
  local raw = cfg.buttons
  if type(raw) == "string" then
    local ok, v = pcall(json.decode, raw)
    if ok then raw = v else problems[#problems + 1] = "buttons is not valid JSON"; raw = {} end
  end
  for i, row in ipairs(type(raw) == "table" and raw or {}) do
    if type(row) == "table" then
      local label = trim(row.label)
      local bid = slug(row.id or "")
      if #bid == 0 then bid = slug(label) end
      if #bid == 0 then
        problems[#problems + 1] = "button " .. i .. " has no id or label"
      elseif seen[bid] then
        problems[#problems + 1] = "button id '" .. bid .. "' is used twice; only the first is active"
      else
        seen[bid] = true
        buttons[#buttons + 1] = {
          id = bid,
          label = #label > 0 and label or bid,
          short_label = trim(row.short_label),
          icon = trim(row.icon),
          color = #trim(row.color) > 0 and trim(row.color) or "#5ce1ff",
          command_topic = trim(row.command_topic),
          command_payload = str(row.command_payload),
          release_payload = str(row.release_payload),
          state_topic = trim(row.state_topic),
          state_path = trim(row.state_path),
          active_value = str(row.active_value),
          active_color = #trim(row.active_color) > 0 and trim(row.active_color) or "#ffd166",
          show_value = as_bool(row.show_value, false),
          unit = str(row.unit),
        }
      end
    end
  end
  local base = trim(cfg.base_topic or "keyglass"):gsub("^/+", ""):gsub("/+$", "")
  local prefix = trim(cfg.ha_prefix or "homeassistant"):gsub("^/+", ""):gsub("/+$", "")
  return {
    host = trim(cfg.broker_host),
    port = tonumber(cfg.broker_port) or 1883,
    tls = as_bool(cfg.tls, false),
    tls_insecure = as_bool(cfg.tls_insecure, false),
    username = str(cfg.username),
    password = str(cfg.password),
    client_id = #trim(cfg.client_id) > 0 and trim(cfg.client_id) or (node .. "_" .. string.format("%06x", math.random(0, 0xffffff))),
    base = #base > 0 and base or "keyglass",
    node = node,
    device_name = #trim(cfg.device_name) > 0 and trim(cfg.device_name) or "Keyglass",
    ha_discovery = as_bool(cfg.ha_discovery, true),
    ha_prefix = #prefix > 0 and prefix or "homeassistant",
    toast_on_press = as_bool(cfg.toast_on_press, false),
    buttons = buttons,
    problems = problems,
  }
end

--- Display string for a state message: the raw text, or `path` inside JSON (nil if absent).
local function extract(payload, path)
  local text = trim(payload)
  if #path == 0 then return text end
  local ok, node = pcall(json.decode, text)
  if not ok then return nil end
  for part in path:gmatch("[^%.]+") do
    if type(node) ~= "table" then return nil end
    local n = tonumber(part)
    if n ~= nil and node[n + 1] ~= nil then node = node[n + 1] else node = node[part] end
    if node == nil then return nil end
  end
  if type(node) == "boolean" then return node and "true" or "false" end
  if type(node) == "number" then
    if node == math.floor(node) then return string.format("%d", node) end
    return string.format("%g", node)
  end
  if type(node) == "string" then return node end
  return json.encode(node)
end

function B.start()
  local self = { cfg = load_config(), values = {}, updated = {}, pending = {}, dirty = true,
    since_publish = 0, since_assert = 0, now = 0, last_key = "" }
  local cfg = self.cfg
  self.base = cfg.base .. "/" .. cfg.node
  self.availability = self.base .. "/status"
  self.discovery_pattern = cfg.ha_prefix .. "/event/" .. cfg.node .. "/+/config"

  local function discovery_topic(b) return cfg.ha_prefix .. "/event/" .. cfg.node .. "/" .. b.id .. "/config" end
  local current_discovery = {}
  for _, b in ipairs(cfg.buttons) do current_discovery[discovery_topic(b)] = true end

  local function device()
    return { identifiers = { cfg.node }, name = cfg.device_name, manufacturer = "Keyglass", model = "Flux keyboard (mqtt-bridge)" }
  end

  local function publish_discovery()
    for _, b in ipairs(cfg.buttons) do
      self.client:publish(discovery_topic(b), json.encode({
        name = b.label,
        unique_id = cfg.node .. "_" .. b.id,
        default_entity_id = "event." .. cfg.node .. "_" .. b.id,
        state_topic = self.base .. "/button/" .. b.id,
        event_types = { "press", "release" },
        availability_topic = self.availability,
        device_class = "button",
        icon = "mdi:keyboard",
        device = device(),
      }), true)
    end
  end

  self.declare = function()
    local actions = {}
    for _, b in ipairs(cfg.buttons) do
      local act = {
        id = b.id,
        label = b.label,
        topic = KEY_TOPIC,
        payload = { button_id = b.id, pressed = true },
        release_payload = { button_id = b.id, pressed = false },
        mode = "hold", -- always deliver releases; each button decides what to do with them
        accent = b.color,
      }
      if #b.short_label > 0 then act.short_label = b.short_label:sub(1, 10) end
      if #b.icon > 0 then act.icon = b.icon end
      actions[#actions + 1] = act
    end
    bus.publish(DECLARE_TOPIC, { actions = actions }, true)
  end

  if #cfg.host > 0 then
    self.client = mqtt.new({
      host = cfg.host, port = cfg.port, client_id = cfg.client_id,
      username = cfg.username, password = cfg.password,
      tls = cfg.tls, verify = not cfg.tls_insecure, keepalive = 30,
      will = { topic = self.availability, payload = "offline", retain = true },
      on_connect = function()
        module.log("info", "connected to " .. cfg.host .. ":" .. cfg.port)
        self.client:publish(self.availability, "online", true)
        if cfg.ha_discovery then publish_discovery() end
        self.dirty = true
      end,
      on_disconnect = function(reason, was)
        if was then module.log("warn", "disconnected: " .. tostring(reason)) end
        self.dirty = true
      end,
      on_message = function(topic, payload, retain)
        if cfg.ha_discovery and topic == cfg.ha_prefix .. "/status" then
          if trim(payload) == "online" then publish_discovery() end
          return
        end
        if cfg.ha_discovery and mqtt.topic_matches(self.discovery_pattern, topic) then
          if #payload > 0 and not current_discovery[topic] then
            -- One of our own event entities that is no longer configured: remove it from HA.
            self.client:publish(topic, "", true)
          end
          return
        end
        if topic:sub(1, #cfg.ha_prefix + 1) == cfg.ha_prefix .. "/" then return end
        for _, b in ipairs(cfg.buttons) do
          if #b.state_topic > 0 and mqtt.topic_matches(b.state_topic, topic) then
            self.values[b.id] = extract(payload, b.state_path)
            self.updated[b.id] = self.now
            self.pending[b.id] = nil
            self.dirty = true
          end
        end
      end,
    })
    for _, b in ipairs(cfg.buttons) do
      if #b.state_topic > 0 then self.client:subscribe(b.state_topic) end
    end
    if cfg.ha_discovery then
      self.client:subscribe(self.discovery_pattern) -- our own earlier configs; stale ones get cleared
      self.client:subscribe(cfg.ha_prefix .. "/status") -- HA's birth message: re-announce
    end
  end

  module.log("info", #cfg.buttons .. " button(s); broker " .. (#cfg.host > 0 and (cfg.host .. ":" .. cfg.port) or "not configured") .. "; node " .. cfg.node)
  for _, p in ipairs(cfg.problems) do module.log("warn", "config: " .. p) end
  self.declare()
  return setmetatable(self, { __index = B })
end

function B:handle_key(bid, pressed)
  local b = nil
  for _, x in ipairs(self.cfg.buttons) do if x.id == bid then b = x break end end
  if not b then return end
  local kind = pressed and "press" or "release"
  local c = self.client
  local published = {}
  if c and c:publish(self.base .. "/button/" .. bid, json.encode({ event_type = kind })) then
    published[#published + 1] = self.base .. "/button/" .. bid
  end
  local payload = pressed and b.command_payload or b.release_payload
  if #b.command_topic > 0 and (pressed or #payload > 0) then
    if c and c:publish(b.command_topic, payload, false) then
      published[#published + 1] = b.command_topic
      if pressed and #b.state_topic > 0 then self.pending[bid] = self.now + PENDING_TIMEOUT_S end
    end
  end
  local connected = c ~= nil and c:status().connected
  if pressed and self.cfg.toast_on_press then
    bus.publish("ui/toast", {
      id = "mqtt-bridge-" .. bid,
      title = b.label,
      message = (not connected) and "MQTT broker not connected" or nil,
      level = connected and "info" or "warn",
      duration_ms = 1200,
    }, false)
  end
  if pressed and not connected then module.log("info", bid .. " pressed while disconnected; nothing sent") end
  self.last_press = { button_id = bid, kind = kind, published = published }
  self.dirty = true
end

function B:snapshot()
  local cfg = self.cfg
  local mq = self.client and self.client:status() or { connected = false }
  local problems = {}
  if #cfg.host == 0 then problems[#problems + 1] = "Set the broker host to connect" end
  for _, p in ipairs(cfg.problems) do problems[#problems + 1] = p end
  local buttons, faces, order = {}, {}, {}
  for _, b in ipairs(cfg.buttons) do
    local value = self.values[b.id]
    local active = nil
    if #b.state_topic > 0 and b.active_value ~= "" then
      active = value ~= nil and string.lower(trim(value)) == string.lower(trim(b.active_value))
    end
    local pending = self.pending[b.id] ~= nil
    local face = {
      label = #b.short_label > 0 and b.short_label or b.label,
      color = active and b.active_color or b.color,
      icon = #b.icon > 0 and b.icon or nil,
      connected = mq.connected,
      active = active,
      pending = pending or nil,
    }
    if b.show_value and value ~= nil then face.value_text = value .. b.unit end
    faces[b.id] = face
    order[#order + 1] = b.id
    buttons[#buttons + 1] = {
      id = b.id, label = b.label, action_id = module.id() .. "." .. b.id,
      state_topic = #b.state_topic > 0 and b.state_topic or nil,
      value = value, active = active, pending = pending,
      command_topic = #b.command_topic > 0 and b.command_topic or nil,
      event_topic = self.base .. "/button/" .. b.id,
    }
  end
  local status = {
    connected = mq.connected, server = mq.server, tls = mq.tls, last_error = mq.last_error,
    problems = problems, node_id = cfg.node, availability_topic = self.availability,
    ha_discovery = cfg.ha_discovery, buttons = buttons, last_press = self.last_press, runtime = "lua",
  }
  return status, { connected = mq.connected, error = mq.last_error, order = order, buttons = faces }
end

function B:step(dt)
  self.now = self.now + dt
  if self.client then self.client:step(dt) end
  for bid, deadline in pairs(self.pending) do
    if self.now >= deadline then self.pending[bid] = nil; self.dirty = true end
  end
  self.since_publish = self.since_publish + dt
  self.since_assert = self.since_assert + dt
  if self.since_assert >= REPUBLISH_S then
    -- Another runtime instance reloading can purge this module's retained topics; re-assert.
    self.since_assert = 0
    self.declare()
    self.dirty = true
    self.last_key = ""
  end
  if self.dirty and self.since_publish >= 0.05 then
    self.dirty = false
    self.since_publish = 0
    local status, faces = self:snapshot()
    local key = json.encode({ status, faces })
    if key ~= self.last_key then
      self.last_key = key
      bus.publish(FACES_TOPIC, faces, true)
      bus.publish(STATUS_TOPIC, status, true)
    end
  end
end

function B:stop()
  if self.client then self.client:close() end
end

return B
