# Prusa Connect

`v2.1.2` · **Optional Module** · **Beta** · Host Helper (`host/prusa_poller.py`)

![Prusa Connect preview](preview.png)

Shows live 3D printer telemetry (nozzle, bed, progress, ETA) in a top-bar slot and opens a live camera glance overlay while you hold the key you bind **Prusa Camera Glance** to.

## Requirements

- **Python 3** on the computer running Keyglass (the helper uses only the standard library).
- A **Prusa Connect** API token (cloud, `https://connect.prusa3d.com`) or a **PrusaLink** API key (set **Prusa Connect / PrusaLink URL** to the printer's LAN address).
- For an **RTSP camera** (e.g. Buddy3D `rtsp://…`): FFmpeg. Keyglass uses the FFmpeg it bundles when it has one; otherwise install FFmpeg on `PATH` (e.g. `brew install ffmpeg`, `winget install ffmpeg`). HTTP snapshot cameras don't need it.
- **macOS:** reaching a printer on your LAN needs Local Network access for Keyglass (System Settings → Privacy & Security → Local Network). The tile shows "Local Network blocked" when macOS denies it.

## Settings

- **Prusa Connect / PrusaLink URL** (`printer_url`, string)
- **Printer UUID (for Prusa Connect Cloud)** (`printer_uuid`, string)
- **API Token / Key** (`api_token`, string, secret: never exported in presets)
- **Camera URL (Buddy3D rtsp://... or HTTP JPEG)** (`camera_url`, string)
- **Show the live camera while printing** (`video_while_printing`, select): choose **In this widget's top-bar tile** (`tile`) to keep the RTSP video in the Prusa widget throughout a print. Other choices are **Only while holding Camera Glance**, **Centered over the keys**, and **As the whole keyboard background**. Set the printer API token/key and an RTSP Camera URL, then sync the changes to your keyboard. HTTP cameras provide snapshots, not live video.
- **Accent Color** (`accent`, color)
- **Telemetry Poll Interval (sec)** (`poll_seconds`, number)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Prusa Camera Glance** (`camera_glance`, hold): image-only key face; opens the larger camera view while held.
- **Show Camera Preview** (`peek_on`, tap)
- **Hide Camera Preview** (`peek_off`, tap)

The widget says **Computer not connected** when Keyglass on the computer is unavailable. Camera actions are then dimmed with a crossed-out monitor by the built-in Keys Renderer (2.3.3 or newer).

## Runtime & Permissions

- Runs a computer-side helper script (`host/prusa_poller.py`, `host_requirement = "required"`) with your user permissions. Keyglass Studio shows a full permission disclosure before installing or updating.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Prusa Connect**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-prusa-connect` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
