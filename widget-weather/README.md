# Weather Widget

`v2.0.1` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![Weather Widget preview](preview.png)

Classic v1-style weather tile with city, local time, sunrise/sunset/AQI, temperature, condition icon, and 3-hour forecast

## Settings

- **City** (`city`, string)
- **Use Celsius** (`celsius`, boolean)

Keyglass on your computer fetches the weather for **City** in the chosen units and publishes it on `host/weather/current`; the tile draws it. It needs the computer connected, and no API key.

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Weather Widget**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-weather` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
