# WoW Key Faces

`v0.1.1` · **Optional Module** · **Alpha** · Sandboxed Lua (runs on keyboard) + host importer (`host/binding_import.py`)

Import your World of Warcraft action bars from a Myslot export. Keyglass puts spell and item icons on the keys you already use. Holding Shift, Ctrl, or Alt selects the matching bindings; switching to another app brings back your normal key faces. Nothing is written to WoW and no game input is sent.

## Import a layout

1. In WoW, open [Myslot](https://github.com/tg123/myslot), choose **Export**, and save the text to a `.txt` file. Include action bars and keybindings; macros aren't needed.
2. Open **WoW Key Faces** in Studio, choose the file, and import it. Review the keys, modifiers, and ability names in **Imported bindings**.
3. Enable the module and choose **Sync to Keyboard**. Studio can show the imported bindings before they are synced.

The CLI uses the same installed module and layout:

```sh
fluxctl modules binding-layout wow-key-faces --import ~/Downloads/myslot.txt
fluxctl modules binding-layout wow-key-faces
fluxctl modules enable wow-key-faces
fluxctl keyboard sync
```

## Requirements

- **Python 3** with **Pillow** for the importer, in the Python Keyglass runs (`python3` on `PATH`): `python3 -m pip install -r host/requirements.txt`. The import reports when Pillow is missing.
- Internet access during import, to fetch spell and item art.

After import, faces show while the computer is connected (WoW focus comes from it), including on the keyboard itself once synced.

## How import works

The importer writes the layout and icons into the installed module's `data/` folder, which is kept across module updates. It downloads icons once, using the WoW version in the export to select the icon catalog. It centers the art on each key with a rounded edge that fades between about 50% and 70% of a standard key's width. Missing icons fall back to text. The loaded module does not make network requests. Import again and sync if you change your bindings in WoW. Running `host/import_myslot.py` directly needs `--target /path/to/wow-key-faces` and is only for preparing a separate folder, such as the isolated preview below.

This first version supports spells and items on the default action bars, with the main bar on page one. Addon-specific bindings, macros, form or stance paging, and live cooldowns aren't interpreted. A hand-edited layout UI is a separate follow-up.

## Profile activation and preview

The module shows faces only when WoW is focused by default. In **Profiles**, set this module's **Show spell and item faces** override to **Always show** or **Hide** as needed. Pin the profile to try it immediately, or associate it with the app that should activate it. **Return to Auto** restores automatic profile matching.

To try without WoW, import the synthetic [Forever Mage fixture](tests/fixtures/forever-mage.txt), then pin a profile that has **Always show** for this module. Look at `Q` for Frostbolt and hold Shift to see Arcane Intellect.

For an isolated preview, point `KEYGLASS` at a checkout of the core repo with `fluxctl` built. Run from this module folder:

```sh
sandbox=$(mktemp -d)
mkdir "$sandbox/modules"
cp -R "$KEYGLASS/modules/keys-renderer" "$KEYGLASS/modules/keys-keymap" "$sandbox/modules/"
python3 host/import_myslot.py tests/fixtures/forever-mage.txt \
  --target "$sandbox/modules/wow-key-faces"
for frames in 6 18 29 40 53 65 77 92 104 116; do
  "$KEYGLASS/target/debug/fluxctl" --offline --data-dir "$sandbox/data" \
    --bundled-dir "$sandbox/modules" preview render --scenario none \
    --module keys-renderer --module keys-keymap --module wow-key-faces \
    --events-file tests/fixtures/focus-replay.json --frames "$frames" \
    --width 960 --height 540 --out "$sandbox/frame-$frames.png"
done
```

The frames show browser → WoW → Shift held → Shift released → browser → Windows WoW → disconnect → pinned profile without WoW → return to automatic → profile hides faces in WoW. This doesn't touch Studio, the running keyboard, or WoW. The initial import needs internet for game art. Importer tests themselves are offline:

```sh
PYTHONPATH=host python3 -m unittest discover -s tests -v
```

Myslot files are parsed as data using the [published format](https://github.com/tg123/myslot/blob/master/protobuf/MySlot.proto). Spell and item art is fetched at import and is not bundled in this source module.
