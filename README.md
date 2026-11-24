# Keyglass Official Modules

> [!IMPORTANT]
> ## Keyglass is an independent project, not affiliated with or endorsed by Flux.

Official first-party optional modules for **Keyglass Studio** (`keyglass-dev/keyglass`), maintained and versioned independently from the core app.

## Installing

- **From Keyglass Studio:** Open **Manage Modules → Browse Registries** and click **Install**.
- **Direct install (without a list):** Paste `github:keyglass-dev/keyglass-modules//<module-id>` under **Manage Modules → Lists & Direct Install**.
- **Fork to Local:** Click **Fork to Local** on any installed module to create an editable local copy under `~/.local/share/openflux/v2/modules/local/`.

## Modules

| ID | Name | Version | Runtime | Description |
|---|---|---|---|---|
| `bg-aurora-shader` | **Aurora Velvet Shader** | `2.0.0` | Sandboxed Lua | Animated bioluminescent aurora background shader designed to showcase 3D water refraction |
| `bg-stream` | **Live Stream Background** | `2.0.0` | Host Helper | Streams live YouTube, Twitch, HLS, or RTSP video onto your keyboard background (100% transparent when idle/offline so your normal background plays underneath!) |
| `companion-idle-pet` | **Idle Pet Companion** | `2.0.0` | Sandboxed Lua | Lives in a top-bar slot, swipes at upper-row typing, gets startled by ripples, and climbs onto keys when idle—sending surface impulses on every paw landing |
| `fx-analog-depth-glow` | **Analog Depth & Velocity Glow** | `2.0.0` | Sandboxed Lua | Spreads wider and brighter beneath neighboring keys on the way down, and contracts gently on the way up |
| `fx-classic-glow` | **Classic Key Glow** | `2.0.0` | Sandboxed Lua | Classic v1 solid highlight and warm glow around pressed keys (now stackable) |
| `fx-classic-rings` | **Classic Glowing Rings** | `2.0.0` | Sandboxed Lua | Classic v1 expanding glowing rings radiating from pressed keys (now stackable) |
| `fx-classic-ripple` | **Classic 2D Ripple** | `2.0.0` | Sandboxed Lua | Classic v1 expanding 2D line ripple across the keyboard (now stackable) |
| `fx-key-particles` | **Key-Bouncing & Refracting Particles** | `2.0.0` | Sandboxed Lua | Sparks burst upward, ricochet inside clear keycaps, then fall, pile up and spill off the sides |
| `fx-water-ripple-3d` | **3D Water Ripple** | `2.1.0` | Sandboxed Lua | Refracts live video and backgrounds with a 60 Hz viscosity-damped water simulation (Ripple per key or Gentle Swell per key) and warm sunlit glints |
| `host-volume-osd` | **macOS Volume HUD** | `2.0.0` | Host Helper | Watches macOS system volume and mute in real time via CoreAudio (zero subprocess overhead) and shows a live meter pill via `ui/toast` |
| `streamdeck-bridge` | **Stream Deck** | `2.0.0` | Host Helper | Import Elgato .streamDeckPlugin / .sdPlugin packages or create live programmable Stream Deck buttons and bind them to ANY key on ANY QMK layer (Base, Fn, Gaming, Layer 3+) with live dynamic icons, titles, and multi-state toggles |
| `widget-media` | **Now Playing Widget** | `2.0.0` | Host Helper | Displays live host media track, artist, animated equalizer, and playback progress |
| `widget-pomodoro` | **Pomodoro Timer** | `2.0.0` | Sandboxed Lua | Keyboard-standalone Pomodoro focus timer that emits a celebratory surface impulse when a session completes |
| `widget-prusa-connect` | **Prusa Connect** | `2.0.0` | Host Helper | Shows live 3D printer telemetry (nozzle, bed, progress, ETA) in a top-bar slot and opens a live camera glance overlay while holding a key |
| `widget-system-load` | **System Load Widget** | `2.0.0` | Host Helper | Hybrid CPU, RAM, and GPU telemetry bar that gracefully shows standalone status when host disconnects |
| `widget-weather` | **Weather Widget** | `2.0.0` | Host Helper | Classic v1-style weather tile with city, local time, sunrise/sunset/AQI, temperature, condition icon, and 3-hour forecast |

## License

Dual-licensed under MIT ([LICENSE-MIT](LICENSE-MIT)) or Apache-2.0 ([LICENSE-APACHE](LICENSE-APACHE)).
