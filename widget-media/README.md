# Now Playing Widget

`v2.0.1` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![Now Playing Widget preview](preview.png)

Displays your computer's now-playing track, artist, animated equalizer, and playback progress (from `host/media/now_playing`). Shows "Computer not connected" while the computer is away.

## Settings

- **Accent Color** (`accent`, color)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Now Playing Widget**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-media` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
