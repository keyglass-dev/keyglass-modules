# Analog Depth & Velocity Glow

`v2.0.0` · **Optional Module** · **Beta** · Sandboxed Lua (runs on keyboard)

![Analog Depth & Velocity Glow animated preview](preview.gif)

Spreads wider and brighter beneath neighboring keys on the way down, and contracts gently on the way up

## Settings

- **Press-Down Color** (`down_color`, color)
- **Release-Up Color** (`up_color`, color)
- **Max Neighbor Spread (px)** (`max_spread_px`, number)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Analog Depth & Velocity Glow**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//fx-analog-depth-glow` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
