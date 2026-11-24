local topic = "keys/providers/wow-key-faces"
local rules = {}
local active_app = nil
local connected = true
local shown = nil

local wow_process = {
  wow = true, wowclassic = true, wowclassict = true, wowforever = true,
  ["world of warcraft"] = true,
  ["world of warcraft classic"] = true,
  ["world of warcraft forever"] = true,
}

local function display_faces_for(app)
  if type(app) ~= "table" then return false end
  local id = string.lower(tostring(app.app_id or ""))
  if id == "com.blizzard.worldofwarcraft" or id:match("^com%.blizzard%.worldofwarcraft%.[%w.%-]+$") then
    return true
  end
  local process = string.lower(tostring(app.process_name or "")):match("[^/\\]+$") or ""
  process = process:gsub("%.exe$", ""):gsub("%.app$", "")
  -- Only app identity counts; a browser tab with a WoW title isn't the game.
  return wow_process[process] == true
end

local function refresh()
  -- module.config includes the active profile's overrides. Pinning a profile
  -- exercises exactly the same setting as letting its app match activate it.
  local visibility = module.config().visibility
  local visible = visibility ~= "Hide" and (visibility == "Always show" or display_faces_for(active_app))
  local active = connected and visible and #rules > 0
  if active == shown then return end
  shown = active
  if active then
    bus.publish(topic, { priority = 65, mode = "replace", rules = rules }, true)
  else
    bus.publish(topic, nil, true)
  end
end

function on_init()
  local text = fs.read_text(module.dir() .. "/data/layout.json")
  if text then
    local ok, layout = pcall(json.decode, text)
    if ok and type(layout) == "table" and layout.schema == 1 and type(layout.faces) == "table" then
      for _, face in ipairs(layout.faces) do
        if type(face) == "table" and type(face.key) == "string" and face.key:match("^KC_[A-Z0-9]+$")
            and type(face.mods) == "number" and face.mods >= 0 and face.mods <= 15
            and math.floor(face.mods) == face.mods and type(face.name) == "string" then
          local rule = { key = face.key, mods = face.mods, label = face.name, color = "#edd8a5" }
          if type(face.icon) == "string" and face.icon:match("^[a-z]+%-[a-z]+%-%d+%.png$") then
            rule.image = "module://wow-key-faces/data/icons/" .. face.icon
            rule.ability_name = face.name
            rule.label = "" -- Uncaptioned art stays centered in the key's image slot.
          elseif type(face.icon) == "string" and face.icon:match("^[a-z]+%-[a-z]+%-%d+%.jpg$") then
            rule.image = "module://wow-key-faces/data/icons/" .. face.icon
          end
          rules[#rules + 1] = rule
        end
      end
    else
      module.log("warn", "The imported WoW layout is invalid. Run the Myslot import again.")
    end
  end
  active_app = bus.get("host/app/active")
  local link = bus.get("host/connection")
  connected = type(link) ~= "table" or link.connected ~= false
  refresh()
end

function on_event(name, payload)
  if name == "host/app/active" then
    active_app = payload
  elseif name == "host/connection" and type(payload) == "table" then
    connected = payload.connected ~= false
    active_app = connected and bus.get("host/app/active") or nil
  end
  refresh()
end
