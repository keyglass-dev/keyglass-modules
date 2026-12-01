# System Load Widget

`v2.0.2` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![System Load Widget preview](preview.png)

CPU, RAM, GPU, and network telemetry from your computer, with a clear offline state when the computer disconnects or is unavailable at startup. Keyglass on the computer publishes the readings on `host/system/metrics`.

## Settings

- **Bar Color** (`accent`, color)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **System Load Widget**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-system-load` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
