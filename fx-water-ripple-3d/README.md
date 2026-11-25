# 3D Water Ripple

`v2.1.0` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![3D Water Ripple animated preview](preview.gif)

Refracts live video and backgrounds with a 60 Hz viscosity-damped water simulation (Ripple per key or Gentle Swell per key) and warm sunlit glints

## Settings

- **Water Mode** (`mode`, select)
- **Refraction Strength** (`refraction`, number)
- **Sunlit Glint** (`specular`, number)
- **Wave Persistence** (`damping`, number)
- **Glint Color** (`tint`, color)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Trigger Test Drop** (`test_ripple`, tap)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **3D Water Ripple**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//fx-water-ripple-3d` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
