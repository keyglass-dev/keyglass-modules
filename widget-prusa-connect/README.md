# Prusa Connect

`v2.0.0` · **Optional Module** · **Beta** · Host Helper (`host/prusa_poller.py`)

![Prusa Connect preview](preview.png)

Shows live 3D printer telemetry (nozzle, bed, progress, ETA) in a top-bar slot and opens a live camera glance overlay while holding a key

## Settings

- **Prusa Connect / PrusaLink URL** (`printer_url`, string)
- **Printer UUID (for Prusa Connect Cloud)** (`printer_uuid`, string)
- **API Token / Key** (`api_token`, string)
- **Camera URL (Buddy3D rtsp://... or HTTP JPEG)** (`camera_url`, string)
- **Enable Hold-to-Peek Camera Key** (`peek_key_enabled`, boolean)
- **Hold-to-Peek Camera Key** (`peek_key_index`, key)
- **Show Live Video While Printing** (`video_while_printing`, select)
- **Accent Color** (`accent`, color)
- **Telemetry Poll Interval (sec)** (`poll_seconds`, number)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Prusa Camera Glance** (`camera_glance`, hold)
- **Show Camera Preview** (`peek_on`, tap)
- **Hide Camera Preview** (`peek_off`, tap)

## Runtime & Permissions

- Runs a computer-side helper script (`host/prusa_poller.py`, `host_requirement = "required"`) with your user permissions. Keyglass Studio shows a full permission disclosure before installing or updating.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Prusa Connect**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-prusa-connect` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
