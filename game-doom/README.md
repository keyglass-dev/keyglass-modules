# DOOM (Keyboard Edition)

A playable 3D DOOM-style first-person shooter that runs **100% locally on your Flux keyboard** (pure sandboxed Lua 5.4 raycaster). Works even when unplugged from any computer and powered only by a USB-C charger.

## Features

- **100% Standalone & Sandboxed:** Zero host process, zero Python, zero network, zero computer required.
- **On-Device 3D Raycaster:** Textured techbase & bunker walls, glowing green nukage pits, sliding hazard blast doors, crimson Phobos sky, muzzle-flash wall lighting, and two levels (**E1M1: Hangar** & **E1M2: Nuclear Plant**).
- **Combat & Pickups:** Troopers, fireball-throwing Imps, floating Cacodemons, Pistol / Pump Shotgun / Chaingun, Medkits, Armor, and Ammo Crates.
- **Classic Status Bar & Automap:** Top-bar HUD with Ammo, Health, Armor, Kill counter, animated Doomguy portrait, and live top-down radar.
- **Tactical Keycap Overlay:** Highlights only the control keys on your keycaps while leaving the rest of the 3D viewport clear.

## Starting & Controls

- **Launch / Exit:**
  - Click **Play / Exit DOOM** in Keyglass Studio, OR
  - Bind the **Play / Exit DOOM** action (`game-doom.toggle`) to any key on any QMK layer (persisted offline on the keyboard), OR
  - Hold **`Esc + Enter`** for ~0.5 seconds anywhere (works offline without binding a key; toggleable in settings).
- **Controls:**
  - `W / A / S / D` (or `↑ / ↓`): Move & strafe
  - `← / →` (or `J / L` or `Q`): Turn
  - `Space` / `F` / `Enter`: Fire
  - `E` / `R`: Open blast doors / activate red EXIT switch
  - `1 / 2 / 3`: Pistol / Shotgun / Chaingun
  - `Esc`: Exit DOOM immediately

> **Tip when plugged into a computer:** Switch to a blank QMK layer (or bind keys on a dedicated gaming layer to `KC_NO`) so `WASD` and `Space` don't type into your desktop apps — DOOM reads physical key positions directly from the keyboard scanner.
