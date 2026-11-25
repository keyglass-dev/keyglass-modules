# macOS Volume HUD

`v2.0.0` · **Optional Module** · Host Helper (`host/volume_watcher.py`)

Watches macOS system volume and mute in real time via CoreAudio (zero subprocess overhead) and shows a live meter pill via `ui/toast`

## Settings

- **Volume Bar Color** (`accent`, color)
- **Display Duration (ms)** (`duration_ms`, number)

## Runtime & Permissions

- Runs a computer-side helper script (`host/volume_watcher.py`, `host_requirement = "required"`) with your user permissions. Keyglass Studio shows a full permission disclosure before installing or updating.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **macOS Volume HUD**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//host-volume-osd` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
