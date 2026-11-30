# MQTT Buttons & Status (`mqtt-bridge`)

`v0.3.1` · **Maturity:** Alpha · **Runtime:** Lua, with host network access (no Python; works on any computer running Keyglass)

Turn any key on any layer into an MQTT button. Its keycap shows live MQTT state. The keyboard also appears in Home Assistant as a device with one `event` entity per button.

## What it does

- **Buttons.** Every row in **Buttons** becomes a key action you can bind in **Keymap**, like any built-in action.
  - Every press and release publishes `{"event_type": "press"}` / `{"event_type": "release"}` on `<base>/<node>/button/<id>`.
  - It can also publish a command, e.g. `Dim` on `keyglass/desk/lighting/recall`, or `{"state":"TOGGLE"}` on `zigbee2mqtt/desk_lamp/set`.
- **Status on keycaps.** Give a button a **State Topic**, plus a **JSON path** if the state is JSON.
  - **Active When State Is:** when the observed value matches, a soft glow fades in behind the key's icon (in the active color) and fades out when it stops matching.
  - **Pending:** after a press the glow breathes gently until the observed state updates, or 6 s pass, so a request never looks like a confirmation.
  - **Show Value on Key:** puts the value in the corner, e.g. `21.5°`.
- **Top-bar tile.** Shows broker connection, plus every button that observes something.
- **Home Assistant.** With **Home Assistant Discovery** on:
  - Each button appears as `event.<node>_<id>` (HA's suggested id on first registration), available while the helper is connected.
  - Automations should trigger on those entities, not on device triggers.
  - When HA restarts, discovery is re-sent (`homeassistant/status` → `online`).
  - Buttons you remove are removed from HA too.

## Safety

- **Nothing retained but discovery and availability.** Press, release and command messages are never retained, so a reconnect can never replay a command.
- **No queuing while disconnected.** A press while the broker is down sends nothing. The key and tile show `offline`, and the status topic says why.
- **Stays in its own lane.** It only writes under `<base>/<node>/`, its own `homeassistant/event/<node>/…` configs, and the command topics you configure.

## Settings

| Setting | Default | Notes |
|---|---|---|
| Broker Host / Port | — / 1883 | e.g. the Home Assistant Mosquitto add-on |
| Username / Password | | Password is a secret setting (never exported in presets) |
| Use TLS / Skip TLS Certificate Check | off / off | |
| Node ID | `keyglass` | Names this keyboard in topics and HA. Give each keyboard its own if you have several, and keep it stable |
| Device Name in Home Assistant | `Keyglass` | |
| Base Topic | `keyglass` | |
| Home Assistant Discovery / Discovery Prefix | on / `homeassistant` | |
| Toast on Press | off | |
| Buttons | | Label, ID, Keycap Text, Icon, Color, Command Topic/Payload, Release Payload, State Topic, State JSON Path, Active When State Is, Active Color, Show Value, Unit |

**IDs.** A button's **ID** (default: from its label) is its identity everywhere: topics, the HA entity, and the key binding. Set one explicitly if you might rename the label.

### From the command line

```sh
fluxctl modules config mqtt-bridge --set broker_host=192.168.1.10 --set username=keyglass --set password=...
fluxctl modules config mqtt-bridge --set buttons='[{"id":"dim","label":"Dim","command_topic":"keyglass/office/lighting/recall","command_payload":"Dim","state_topic":"lighting/office/observed","active_value":"Dim"}]'
fluxctl bus sub "modules/mqtt-bridge/#"     # live status: connection, last error, per-button value/active/pending
```

## Example: Home Assistant scene keys

1. Add four buttons with **Command Topic** `keyglass/<node>/lighting/recall`.
   - **Command Payload:** `On`, `Dim`, `Meeting Bright` and `Medium`, one per button.
   - **State Topic:** a topic HA publishes the *observed* scene to, with **Active When State Is** matching each payload.
2. In HA, trigger an automation on that MQTT topic and map each payload to a scene.
3. Bind the four actions to F1–F4 in **Keymap**, and move the plain F keys to your Fn layer.

## Topics

| Topic | Retained | Payload |
|---|---|---|
| `<base>/<node>/status` | yes (LWT) | `online` / `offline` |
| `<base>/<node>/button/<id>` | no | `{"event_type": "press" \| "release"}` |
| `<ha_prefix>/event/<node>/<id>/config` | yes | HA discovery |
| Keyglass `modules/mqtt-bridge/status` | yes | connection, errors, per-button detail |
| Keyglass `modules/mqtt-bridge/faces` | yes | what the keycaps and tile draw |

Needs a Keyglass build with `dynamic_actions`, `kind = "list"` settings and host Lua networking (`[permissions] network = true`). The MQTT client is `lib/mqtt.lua`; the bridge is `lib/bridge.lua`; `script.lua` draws keycaps and the tile.
