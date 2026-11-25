# System Load Widget

`v2.0.0` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![System Load Widget preview](preview.png)

Hybrid CPU, RAM, and GPU telemetry bar that gracefully shows standalone status when host disconnects

## Settings

- **Bar Color** (`accent`, color)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **System Load Widget**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-system-load` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
