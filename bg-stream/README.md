# Live Stream Background

`v2.1.0` · **Optional Module** · **Beta** · Host Helper (`host/stream_bridge.py`)

Streams live YouTube, Twitch, HLS, or RTSP video onto your keyboard background. While no stream is live, the module draws nothing, so your normal background shows through.

## Requirements

- **Python 3** on the computer running Keyglass (the helper uses only the standard library).
- **FFmpeg.** Keyglass uses the FFmpeg it bundles when it has one; otherwise install FFmpeg so it's on `PATH` (e.g. `brew install ffmpeg`, `winget install ffmpeg`, or your Linux package manager).
- **yt-dlp** for YouTube/Twitch page URLs (e.g. `brew install yt-dlp` or `pipx install yt-dlp`). Direct HLS (`.m3u8`), RTSP, RTMP, SRT, and video file URLs don't need it.

If something is missing, the module log says what to install, and `modules/bg-stream/state` reports `error`.

Encoding uses Apple VideoToolbox on macOS and `libx264` elsewhere.

## Settings

- **Stream URL (YouTube, Twitch, HLS, RTSP)** (`stream_url`, string)
- **Stream Enabled** (`active`, boolean)
- **Target FPS (Hardware H.264)** (`fps`, number)
- **Stream Dimming (%)** (`bg_dimming`, number)

## Bindable Key Actions

Bind these actions to keys in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Stop Stream (Transparent)** (`stop`, tap): stops streaming until you press Reconnect.
- **Reconnect Stream** (`reconnect`, tap): starts the stream again.

## Status

`modules/bg-stream/state` (retained) is `{ "state": "idle" | "streaming" | "stopped" | "offline" | "error", ... }` with the URL, the input path (`direct` or `yt-dlp`), or the error.

## Runtime & Permissions

- Runs a computer-side helper script (`host/stream_bridge.py`, `host_requirement = "required"`) with your user permissions. It reads the stream URL you set, runs FFmpeg/yt-dlp, and sends video only to Keyglass on this computer. Keyglass Studio shows a full permission disclosure before installing or updating.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Live Stream Background**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//bg-stream` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
