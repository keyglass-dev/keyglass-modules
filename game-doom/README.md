# DOOM (Real 1993 Engine)

The genuine **1993 id Software DOOM C engine** (`doomgeneric`, GPL-2.0) running **100% locally on your Flux keyboard's ARM64 processor** with **Freedoom Phase 1** (`freedoom1.wad`, BSD-3-Clause — all 4 episodes, 36 maps), or your own `DOOM1.WAD` / `DOOM.WAD`. Works completely unplugged from any computer on plain USB-C power.

## Starting & Exiting

- **Start / Exit:** Bind **Play / Exit DOOM** (`game-doom.toggle`) to any key on any QMK layer in Keyglass Studio (persisted offline on the keyboard so it works unplugged), or trigger **Play / Exit DOOM** from Keyglass Studio.
- **Quit inside DOOM:** Press **`Esc` → Quit Game → `Y`** — the keyboard automatically returns to your normal display.

## Controls

- `W / S` or `↑ / ↓`: Move forward / backward
- `A / D`: Strafe left / right
- `← / →` or `J / L`: Turn left / right
- `F` or `Ctrl`: **Fire**
- `Space` or `E`: **Open doors / Use switches**
- `Shift`: Run
- `Tab`: **DOOM Automap**
- `1 – 7`: Switch weapons
- `Esc`: Real DOOM Menu
- Cheat codes (`IDDQD`, `IDKFA`, etc.) work!

## Using Original `DOOM1.WAD` or `DOOM.WAD`

Drop your own `DOOM1.WAD` (Shareware) or retail `DOOM.WAD` into this module's installed folder (`~/.local/share/keyglass/v2/modules/installed/game-doom/` on macOS or `%LOCALAPPDATA%\keyglass\v2\modules\installed\game-doom\` on Windows), set **IWAD File** to `DOOM1.WAD`, and sync to your keyboard.

## Licenses & Source

- **Engine:** `doomgeneric` (based on id Software's DOOM, licensed under **GPL-2.0-only**; Keyglass backend source included in `src/doomgeneric_keyglass.c`).
- **Default IWAD:** Freedoom Phase 1 v0.13.0 (`freedoom1.wad`, **BSD-3-Clause** — see `COPYING.txt`).
