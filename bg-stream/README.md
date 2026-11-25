# Live Stream Background

`v2.0.0` · **Optional Module** · **Beta** · Host Helper (`host/stream_bridge.py`)

Streams live YouTube, Twitch, HLS, or RTSP video onto your keyboard background (100% transparent when idle/offline so your normal background plays underneath!)

## Settings

- **Stream URL (YouTube, Twitch, HLS, RTSP)** (`stream_url`, string)
- **Stream Enabled** (`active`, boolean)
- **Target FPS (Hardware H.264)** (`fps`, number)
- **JPEG Quality (2=Sharp, 12=Fast)** (`quality`, number)
- **Stream Dimming (%)** (`bg_dimming`, number)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Stop Stream (Transparent)** (`stop`, tap)
- **Reconnect Stream** (`reconnect`, tap)

## Runtime & Permissions

- Runs a computer-side helper script (`host/stream_bridge.py`, `host_requirement = "required"`) with your user permissions. Keyglass Studio shows a full permission disclosure before installing or updating.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Live Stream Background**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//bg-stream` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
