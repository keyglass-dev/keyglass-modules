# System Volume HUD

`v3.0.1` · **Optional Module** · Sandboxed Lua (runs on keyboard)

Shows a live volume & mute meter pill on the keyboard whenever your computer's system volume changes.

## Platform support

Keyglass publishes `host/audio/volume` on **macOS** (CoreAudio) and **Windows** (Core Audio). **Linux** computers don't report volume yet, so the module shows nothing there. No Python or helper script is needed.

## Settings

- **Volume Bar Color** (`accent`, color)
- **Display Duration (ms)** (`duration_ms`, number)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only.** It subscribes to `host/audio/volume` and publishes `ui/toast` (drawn by the toast renderer). No shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **System Volume HUD**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//host-volume-osd` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
