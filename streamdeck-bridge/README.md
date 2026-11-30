# Stream Deck

`v2.2.0` · **Optional Module** · **Beta** · Host Helper (`host/sd_host.py`)

Import Elgato `.streamDeckPlugin` / `.sdPlugin` packages or create programmable Stream Deck buttons, and bind them to any key on any layer with live icons, titles, and multi-state toggles.

## How it works

- Manage buttons and imported plugins in Studio's **Stream Deck** view.
- Each button becomes a key action. Bind it in **Keyglass Studio → QMK Keymap → Module Actions**. Its face appears only on keys bound to it on the active layer.
- The helper runs imported plugins and speaks Elgato's Stream Deck WebSocket protocol with them (including Property Inspectors). `setTitle`, `setImage`, `setState`, `showAlert` and `showOk` update the keycap live.
- Built-in buttons: **Open URL**, **Launch App**, **Run Command**, **Toggle Command** and **Counter**.

## Platform support

| | macOS | Windows | Linux |
|---|---|---|---|
| Built-in buttons | Yes | Yes | Yes (Launch App takes a command on `PATH` or a `.desktop` id) |
| Imported plugins | Plugins with `CodePathMac` or `CodePath` | Plugins with `CodePathWin` or `CodePath` | Best effort: Node/Python plugins with a plain `CodePath`. Elgato doesn't ship Stream Deck for Linux, and many plugins assume macOS or Windows. |

Plugins are told the real platform (`mac`, `windows` or `linux`). A plugin with no code for your OS is skipped, and the module log says so. HTML-only plugins aren't started as processes.

## Requirements

- **Python 3** on the computer running Keyglass (the helper uses only the standard library).
- **Node.js** on `PATH` for JavaScript plugins (most current Elgato plugins), e.g. `brew install node` or `winget install OpenJS.NodeJS`. The module log says when it's missing.

## Where data lives

- Imported plugins and `buttons.json`: the Stream Deck folder inside Keyglass's data folder (`KEYGLASS_DATA_DIR`), managed by Studio's Stream Deck view.
- Plugins' global settings: this module's `data/` folder, kept across updates.

## Runtime & Permissions

- Runs a computer-side helper script (`host/sd_host.py`, `host_requirement = "required"`) with your user permissions. It starts the plugins you import, and Run/Toggle Command buttons run the command lines you enter. Keyglass Studio shows a full permission disclosure before installing or updating.
- The plugin WebSocket listens only on `127.0.0.1`.

## Installing & Customizing

- **Install in Keyglass Studio:** Open **Manage Modules → Browse Registries**, find **Stream Deck**, and click **Install**.
- **Direct install:** Paste `github:keyglass-dev/keyglass-modules//streamdeck-bridge` under **Manage Modules → Lists & Direct Install**.
- **Customize:** Click **Fork to Local** inside the module view to edit your own local copy with live hot-reload.
