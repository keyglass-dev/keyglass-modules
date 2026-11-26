-- Small MQTT 3.1.1 client for Keyglass host Lua (`net.tcp_*`, needs [permissions] network = true).
--
-- Covers what a status/control bridge needs: plain or TLS, username/password, a last-will,
-- QoS 0 publish, QoS 0/1 subscribe, retained messages, keepalive pings, and reconnect with
-- backoff (subscriptions are restored on every connect). Call `client:step(dt)` every frame.
--
--   local c = mqtt.new{ host, port, client_id, username, password, tls, verify, keepalive,
--                       will = { topic, payload, retain },
--                       on_message = fn(topic, payload, retain), on_connect = fn(), on_disconnect = fn(reason) }
--   c:subscribe("zigbee2mqtt/+")     -- remembered across reconnects
--   c:publish("a/b", "ON", true)     -- false while disconnected (nothing is queued)
--   c:status()                       -- { connected, server, tls, last_error, connected_since_s }

local M = {}
M.__index = M

local CONNECT, CONNACK, PUBLISH, PUBACK, SUBSCRIBE, SUBACK, PINGREQ, PINGRESP, DISCONNECT =
  1, 2, 3, 4, 8, 9, 12, 13, 14

local CONNACK_REASONS = {
  [1] = "broker refused: unacceptable protocol version",
  [2] = "broker refused: client id rejected",
  [3] = "broker refused: server unavailable",
  [4] = "broker refused: bad username or password",
  [5] = "broker refused: not authorized",
}

-- Connecting blocks the shared host Lua thread, so keep it short and back off on failure.
local CONNECT_TIMEOUT_MS = 1500
local CONNACK_TIMEOUT_S = 5

local function enc_str(s)
  s = tostring(s)
  return string.pack(">I2", #s) .. s
end

local function enc_len(n)
  local out = {}
  repeat
    local byte = n % 128
    n = n // 128
    if n > 0 then byte = byte | 0x80 end
    out[#out + 1] = string.char(byte)
  until n == 0
  return table.concat(out)
end

local function packet(ptype, flags, body)
  return string.char((ptype << 4) | flags) .. enc_len(#body) .. body
end

--- MQTT wildcard match (`+` one level, `#` the rest).
function M.topic_matches(pattern, topic)
  local p, t = {}, {}
  for part in (pattern .. "/"):gmatch("(.-)/") do p[#p + 1] = part end
  for part in (topic .. "/"):gmatch("(.-)/") do t[#t + 1] = part end
  for i, part in ipairs(p) do
    if part == "#" then return true end
    if i > #t or (part ~= "+" and part ~= t[i]) then return false end
  end
  return #p == #t
end

--- Pops one complete packet off the front of `buf`: returns type, flags, body, rest (or nil).
local function take_packet(buf)
  if #buf < 2 then return nil end
  local len, mult, i = 0, 1, 2
  while true do
    if i > #buf then return nil end
    local b = buf:byte(i)
    len = len + (b & 0x7F) * mult
    i = i + 1
    if b & 0x80 == 0 then break end
    mult = mult * 128
    if i > 5 then error("malformed packet from broker (remaining length over 4 bytes)") end
  end
  if #buf < i - 1 + len then return nil end
  local first = buf:byte(1)
  return first >> 4, first & 0x0F, buf:sub(i, i - 1 + len), buf:sub(i + len)
end

function M.new(opts)
  local self = setmetatable({}, M)
  self.host = opts.host
  self.port = tonumber(opts.port) or 1883
  self.client_id = opts.client_id or "keyglass"
  self.username = (opts.username and #opts.username > 0) and opts.username or nil
  self.password = (opts.password and #opts.password > 0) and opts.password or nil
  self.tls = opts.tls == true
  self.verify = opts.verify ~= false
  self.keepalive = opts.keepalive or 30
  self.will = opts.will
  self.on_message, self.on_connect, self.on_disconnect = opts.on_message, opts.on_connect, opts.on_disconnect
  self.subs = {}       -- pattern -> qos
  self.sub_order = {}
  self.sock = nil
  self.inbuf = ""
  self.state = "idle"  -- idle | waiting_connack | connected
  self.now = 0
  self.next_try = 0
  self.backoff = 1
  self.last_tx = 0
  self.ping_sent = nil
  self.next_id = 1
  self.last_error = nil
  self.connected_since = nil
  return self
end

function M:status()
  return {
    connected = self.state == "connected",
    server = tostring(self.host) .. ":" .. tostring(self.port),
    tls = self.tls,
    last_error = self.last_error,
    connected_since_s = self.connected_since,
  }
end

function M:_packet_id()
  local id = self.next_id
  self.next_id = id % 65535 + 1
  return id
end

function M:_send(data)
  if not self.sock then return false end
  local n, err = net.tcp_send(self.sock, data)
  if not n then
    self:_fail("send failed: " .. tostring(err))
    return false
  end
  self.last_tx = self.now
  return true
end

function M:_fail(reason, backoff)
  local was = self.state == "connected"
  self.last_error = reason
  if self.sock then net.tcp_close(self.sock) end
  self.sock, self.inbuf, self.state, self.ping_sent = nil, "", "idle", nil
  self.next_try = self.now + (backoff or self.backoff)
  self.backoff = math.min((backoff or self.backoff) * 2, 30)
  if self.on_disconnect then self.on_disconnect(reason, was) end
end

function M:_subscribe_packet(items)
  local body = string.pack(">I2", self:_packet_id())
  for _, it in ipairs(items) do body = body .. enc_str(it[1]) .. string.char(it[2]) end
  return packet(SUBSCRIBE, 2, body)
end

function M:subscribe(pattern, qos)
  qos = qos or 0
  if self.subs[pattern] == nil then self.sub_order[#self.sub_order + 1] = pattern end
  self.subs[pattern] = qos
  if self.state == "connected" then self:_send(self:_subscribe_packet({ { pattern, qos } })) end
end

--- Publishes on the current connection. Returns false (and queues nothing) if disconnected.
function M:publish(topic, payload, retain)
  if self.state ~= "connected" then return false end
  local flags = retain and 1 or 0
  return self:_send(packet(PUBLISH, flags, enc_str(topic) .. tostring(payload or "")))
end

function M:close()
  if self.sock then
    if self.state == "connected" then net.tcp_send(self.sock, packet(DISCONNECT, 0, "")) end
    net.tcp_close(self.sock)
  end
  self.sock, self.state = nil, "idle"
end

function M:_connect()
  local id, err = net.tcp_connect(self.host, self.port, {
    tls = self.tls,
    verify = self.verify,
    server_name = self.host,
    timeout_ms = CONNECT_TIMEOUT_MS,
  })
  if not id then
    self:_fail(tostring(err or "connection failed"))
    return
  end
  self.sock, self.inbuf = id, ""
  local flags = 0x02 -- clean session
  local payload = enc_str(self.client_id)
  if self.will then
    flags = flags | 0x04 | (self.will.retain and 0x20 or 0)
    payload = payload .. enc_str(self.will.topic) .. enc_str(self.will.payload)
  end
  if self.username then
    flags = flags | 0x80
    payload = payload .. enc_str(self.username)
    if self.password then
      flags = flags | 0x40
      payload = payload .. enc_str(self.password)
    end
  end
  local body = enc_str("MQTT") .. string.char(4, flags) .. string.pack(">I2", self.keepalive) .. payload
  if self:_send(packet(CONNECT, 0, body)) then
    self.state = "waiting_connack"
    self.connack_deadline = self.now + CONNACK_TIMEOUT_S
  end
end

function M:_handle(ptype, flags, body)
  if ptype == CONNACK then
    if self.state ~= "waiting_connack" or #body < 2 then return end
    local rc = body:byte(2)
    if rc ~= 0 then
      -- Bad credentials won't fix themselves quickly; back off hard.
      self:_fail(CONNACK_REASONS[rc] or ("broker refused: code " .. rc), 30)
      return
    end
    self.state, self.last_error, self.backoff = "connected", nil, 1
    self.connected_since = self.now
    if #self.sub_order > 0 then
      local items = {}
      for _, p in ipairs(self.sub_order) do items[#items + 1] = { p, self.subs[p] } end
      self:_send(self:_subscribe_packet(items))
    end
    if self.on_connect then self.on_connect() end
  elseif ptype == PUBLISH then
    local tlen = string.unpack(">I2", body)
    local topic = body:sub(3, 2 + tlen)
    local pos = 3 + tlen
    local qos = (flags >> 1) & 0x03
    if qos > 0 then
      local pid = body:sub(pos, pos + 1)
      pos = pos + 2
      if qos == 1 then self:_send(packet(PUBACK, 0, pid)) end
    end
    if self.on_message then
      local ok, err = pcall(self.on_message, topic, body:sub(pos), (flags & 1) == 1)
      if not ok then module.log("warn", "mqtt on_message error for " .. topic .. ": " .. tostring(err)) end
    end
  elseif ptype == PINGRESP then
    self.ping_sent = nil
  elseif ptype == SUBACK then
    for i = 3, #body do
      if body:byte(i) == 0x80 then self.last_error = "broker rejected a subscription (check ACLs)" end
    end
  end
end

--- Advances the client: connects when due, reads everything available, keeps the link alive.
function M:step(dt)
  self.now = self.now + dt
  if not self.host or #tostring(self.host) == 0 then return end
  if self.state == "idle" then
    if self.now >= self.next_try then self:_connect() end
    return
  end
  -- Read whatever has arrived. If the broker then closed, handle what it sent first (a
  -- refusing CONNACK usually arrives right before the close and says why).
  local read_err = nil
  for _ = 1, 64 do
    if not self.sock then return end
    local bytes, err = net.tcp_recv(self.sock, 65536)
    if bytes then
      self.inbuf = self.inbuf .. bytes
    elseif err then
      read_err = err
      break
    else
      break
    end
  end
  while self.sock do
    local ok, ptype, flags, body, rest = pcall(take_packet, self.inbuf)
    if not ok then self:_fail(tostring(ptype)) return end
    if not ptype then break end
    self.inbuf = rest
    self:_handle(ptype, flags, body)
  end
  if read_err and self.sock then
    self:_fail(read_err == "closed" and "connection closed by broker" or tostring(read_err))
    return
  end
  if not self.sock then return end
  if self.state == "waiting_connack" and self.now > self.connack_deadline then
    self:_fail("broker didn't answer CONNECT")
  elseif self.state == "connected" then
    -- Keepalive counts what we send (MQTT 3.1.1 §3.1.2.10).
    if self.ping_sent == nil and self.now - self.last_tx >= self.keepalive / 2 then
      if self:_send(packet(PINGREQ, 0, "")) then self.ping_sent = self.now end
    elseif self.ping_sent and self.now - self.ping_sent > self.keepalive then
      self:_fail("broker stopped answering pings")
    end
  end
end

return M
