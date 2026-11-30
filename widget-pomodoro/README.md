# Pomodoro Timer

`v2.1.0` · **Optional Module** · Sandboxed Lua (runs on keyboard)

![Pomodoro Timer preview](preview.png)

Keyboard-standalone Pomodoro focus timer that emits a celebratory surface impulse when a session completes

## Settings

- **Focus Duration (min)** (`work_minutes`, number)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Start / Pause** (`toggle`, tap): starts a session, pauses or resumes it, or starts the next one after a session completes.
- **Reset Timer** (`reset`, tap): stops the timer and resets it to the full focus duration.

The timer starts paused. Its state is on retained `modules/widget-pomodoro/state`: `{ status = "ready" | "running" | "paused" | "completed", remaining_sec, total_sec }`.

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Pomodoro Timer**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//widget-pomodoro` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
