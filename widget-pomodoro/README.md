# Pomodoro Timer

`v2.0.1` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![Pomodoro Timer preview](preview.png)

Keyboard-standalone Pomodoro focus timer that emits a celebratory surface impulse when a session completes

## Settings

- **Focus Duration (min)** (`work_minutes`, number)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Start / Pause** (`toggle`, tap)
- **Reset Timer** (`reset`, tap)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Pomodoro Timer**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-pomodoro` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
