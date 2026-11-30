# Keyglass Official Modules

> [!IMPORTANT]
> ## Keyglass is an independent project, not affiliated with or endorsed by Flux.

Official first-party optional modules for **Keyglass Studio** (`keyglass-dev/keyglass`), maintained and released independently from the core app. Click any module below for its README, preview GIF/screenshot, settings, and permissions.

## Installing

- **From Keyglass Studio:** Open **Manage Modules → Browse Registries** and click **Install**.
- **Direct install (without a list):** Paste `github:keyglass-dev/keyglass-modules//<module-id>` under **Manage Modules → Lists & Direct Install**.
- **Fork to Local:** Click **Fork to Local** on any installed module to create an editable local copy under `~/.local/share/keyglass/v2/modules/local/`.

## Modules

| ID | Name | Version | Maturity | Runtime | Preview | Description |
|---|---|---|---|---|---|---|
| [`bg-aurora-shader`](bg-aurora-shader/README.md) | **Aurora Velvet Shader** | `2.0.0` | Beta | Sandboxed Lua | PNG | Animated bioluminescent aurora background shader designed to showcase 3D water refraction |
| [`bg-stream`](bg-stream/README.md) | **Live Stream Background** | `2.0.0` | Beta | Host Helper | — | Streams live YouTube, Twitch, HLS, or RTSP video onto your keyboard background (100% transparent when idle/offline so your normal background plays underneath!) |
| [`companion-idle-pet`](companion-idle-pet/README.md) | **Idle Pet Companion** | `2.0.0` | Beta | Sandboxed Lua | GIF | Lives in a top-bar slot, swipes at upper-row typing, gets startled by ripples, and climbs onto keys when idle—sending surface impulses on every paw landing |
| [`fx-analog-depth-glow`](fx-analog-depth-glow/README.md) | **Analog Depth & Velocity Glow** | `2.0.0` | Beta | Sandboxed Lua | GIF | Spreads wider and brighter beneath neighboring keys on the way down, and contracts gently on the way up |
| [`fx-classic-glow`](fx-classic-glow/README.md) | **Classic Key Glow** | `2.0.0` | Stable | Sandboxed Lua | GIF | Classic v1 solid highlight and warm glow around pressed keys (now stackable) |
| [`fx-classic-rings`](fx-classic-rings/README.md) | **Classic Glowing Rings** | `2.0.0` | Stable | Sandboxed Lua | GIF | Classic v1 expanding glowing rings radiating from pressed keys (now stackable) |
| [`fx-classic-ripple`](fx-classic-ripple/README.md) | **Classic 2D Ripple** | `2.0.0` | Stable | Sandboxed Lua | GIF | Classic v1 expanding 2D line ripple across the keyboard (now stackable) |
| [`fx-water-ripple-3d`](fx-water-ripple-3d/README.md) | **3D Water Ripple** | `2.1.0` | Stable | Sandboxed Lua | GIF | Refracts live video and backgrounds with a 60 Hz viscosity-damped water simulation (Ripple per key or Gentle Swell per key) and warm sunlit glints |
| [`host-volume-osd`](host-volume-osd/README.md) | **macOS Volume HUD** | `2.0.0` | Stable | Host Helper | — | Watches macOS system volume and mute in real time via CoreAudio (zero subprocess overhead) and shows a live meter pill via `ui/toast` |
| [`mqtt-bridge`](mqtt-bridge/README.md) | **MQTT Buttons & Status** | `0.3.0` | Alpha | Lua + Host Network | — | Bind MQTT buttons to any key on any layer, show live MQTT state on the keycaps and a top-bar tile, and appear in Home Assistant as a device with one event entity per button |
| [`streamdeck-bridge`](streamdeck-bridge/README.md) | **Stream Deck** | `2.1.0` | Beta | Host Helper | — | Import Elgato .streamDeckPlugin / .sdPlugin packages or create live programmable Stream Deck buttons and bind them to ANY key on ANY QMK layer (Base, Fn, Gaming, Layer 3+) with live dynamic icons, titles, and multi-state toggles |
| [`widget-media`](widget-media/README.md) | **Now Playing Widget** | `2.0.0` | Stable | Sandboxed Lua | PNG | Displays live host media track, artist, animated equalizer, and playback progress |
| [`widget-pomodoro`](widget-pomodoro/README.md) | **Pomodoro Timer** | `2.0.1` | Stable | Sandboxed Lua | PNG | Keyboard-standalone Pomodoro focus timer that emits a celebratory surface impulse when a session completes |
| [`widget-prusa-connect`](widget-prusa-connect/README.md) | **Prusa Connect** | `2.1.0` | Beta | Host Helper | PNG | Shows live 3D printer telemetry (nozzle, bed, progress, ETA) in a top-bar slot and opens a live camera glance overlay while you hold the key you bind its Camera Glance action to |
| [`widget-system-load`](widget-system-load/README.md) | **System Load Widget** | `2.0.0` | Stable | Sandboxed Lua | PNG | Hybrid CPU, RAM, and GPU telemetry bar that gracefully shows standalone status when host disconnects |
| [`widget-weather`](widget-weather/README.md) | **Weather Widget** | `2.0.0` | Stable | Sandboxed Lua | PNG | Classic v1-style weather tile with city, local time, sunrise/sunset/AQI, temperature, condition icon, and 3-hour forecast |
| [`wow-key-faces`](wow-key-faces/README.md) | **WoW Key Faces** | `0.1.0` | Alpha | Sandboxed Lua | — | Show your imported World of Warcraft spell and item icons on the keys they are already bound to |

## License

Dual-licensed under MIT ([LICENSE-MIT](LICENSE-MIT)) or Apache-2.0 ([LICENSE-APACHE](LICENSE-APACHE)).
