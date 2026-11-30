# Idle Pet Companion

`v2.0.1` · **Optional Module** · **Beta** · Sandboxed Lua (runs on keyboard)

![Idle Pet Companion animated preview](preview.gif)

Lives in a top-bar slot, swipes at upper-row typing, gets startled by ripples, and climbs onto keys when idle—sending surface impulses on every paw landing

## Settings

- **Pet Name** (`pet_name`, string)
- **Fur Color** (`fur_color`, color)
- **Seconds Before Roaming** (`idle_seconds`, number)

## Bindable Key Actions

Bind any of these actions to a physical key in **Keyglass Studio → QMK Keymap → Module Actions**:

- **Send Mochi Roaming** (`roam`, tap)
- **Call Mochi Home** (`home`, tap)

## Runtime & Permissions

- **Sandboxed Lua 5.4 only** — runs directly on the keyboard with a 150 ms execution watchdog and no shell or filesystem write access.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Idle Pet Companion**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//companion-idle-pet` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
