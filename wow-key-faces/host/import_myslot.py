#!/usr/bin/env python3
"""Prepare a WoW Key Faces module folder from a plain-text Myslot export.

Studio and `fluxctl modules binding-layout wow-key-faces --import` run this through
`binding_import.py` against the installed module. Run it directly only to prepare a separate
folder, e.g. an isolated preview sandbox (`--target`).
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
from urllib.request import Request, urlopen

from icon_style import soft_key_icon
from myslot import ExportError, MAX_EXPORT_BYTES, decode_export

MODULE_ID = "wow-key-faces"
SOURCE = Path(__file__).resolve().parents[1]
FLAVORS = {"forever", "retail", "classic", "tbc", "wrath", "cata", "mop"}
MAX_ASSET_BYTES = 128 * 1024


def detect_flavor(version):
    if not version:
        return "forever"  # Raw Myslot payloads omit the WoW client comment.
    if version.startswith("1.60."):
        return "forever"
    return {"1": "classic", "2": "tbc", "3": "wrath", "4": "cata", "5": "mop"}.get(
        version.split(".")[0], "retail"
    )


def _fetch(url):
    request = Request(url, headers={"User-Agent": "KeyGlass WowKeyFaces/0.1"})
    with urlopen(request, timeout=6) as response:
        data = response.read(MAX_ASSET_BYTES + 1)
    if len(data) > MAX_ASSET_BYTES:
        raise ValueError("Icon response exceeds size limit")
    return data


def _atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        tmp = Path(temp.name)
        try:
            temp.write(data)
            temp.close()
            os.replace(tmp, path)
        finally:
            tmp.unlink(missing_ok=True)


def _icon_for(target, flavor, kind, action_id, cache):
    stem = f"{flavor}-{kind}-{action_id}"
    filename = f"{stem}.png"
    path = target / "data/icons" / filename
    if filename in cache and path.is_file():
        return cache[filename], filename

    # Existing imports can upgrade their art without fetching it again.
    old_name = f"{stem}.jpg"
    old_path = path.with_name(old_name)
    if old_name in cache and old_path.is_file():
        try:
            _atomic_write(path, soft_key_icon(old_path.read_bytes()))
            return cache[old_name], filename
        except (OSError, ValueError):
            pass

    prefix = "" if flavor == "retail" else f"/{flavor}"
    name = f"{kind.title()} {action_id}"
    try:
        info = json.loads(
            _fetch(f"https://nether.wowhead.com{prefix}/tooltip/{kind}/{action_id}")
        )
        if not isinstance(info, dict):
            raise ValueError("Expected icon metadata")
        if isinstance(info.get("name"), str) and info["name"]:
            name = info["name"][:100]
        icon = info.get("icon")
        if not isinstance(icon, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{1,100}", icon):
            raise ValueError("No usable icon name")
        data = _fetch(
            f"https://wow.zamimg.com/images/wow/icons/large/{icon.lower()}.jpg"
        )
        _atomic_write(path, soft_key_icon(data))
        return name, filename
    except (OSError, ValueError):
        return name, None


def _read_cache(path):
    try:
        with path.open("rb") as source:
            old = json.loads(source.read(MAX_EXPORT_BYTES))
        return {face["icon"]: face["name"] for face in old["faces"] if "icon" in face}
    except (OSError, ValueError, TypeError, KeyError):
        return {}


def import_layout(source: Path, target: Path, flavor: str | None = None):
    """Validate a file, cache its display assets, and atomically replace the imported layout."""
    with source.open("rb") as file:
        data = file.read(MAX_EXPORT_BYTES + 1)
    if len(data) > MAX_EXPORT_BYTES:
        raise ExportError("Myslot export exceeds 512 KiB")
    export = decode_export(data.decode("utf-8-sig"))
    if not export.faces:
        raise ExportError(
            "No bound spells or items on the default WoW action bars in this export"
        )
    flavor = flavor or detect_flavor(export.game_version)
    if flavor not in FLAVORS:
        raise ExportError(f"Unsupported WoW icon source: {flavor}")
    if target.name != MODULE_ID:
        raise ExportError(f"Destination folder must be named {MODULE_ID}")
    manifest = target / "module.toml"
    if target.exists() and not (
        manifest.is_file()
        and re.search(
            r'^id\s*=\s*"wow-key-faces"\s*$', manifest.read_text(), re.MULTILINE
        )
    ):
        raise ExportError(
            "Destination already exists and is not an installed WoW Key Faces module"
        )

    layout_path = target / "data/layout.json"
    cache = _read_cache(layout_path)
    actions = sorted({(face.kind, face.action_id) for face in export.faces})
    with ThreadPoolExecutor(max_workers=4) as pool:
        assets = dict(
            zip(
                actions,
                pool.map(lambda pair: _icon_for(target, flavor, *pair, cache), actions),
            )
        )
    faces = []
    for face in export.faces:
        name, icon = assets[face.kind, face.action_id]
        rule = {"key": face.key, "mods": face.mods, "name": name}
        if icon:
            rule["icon"] = icon
        faces.append(rule)

    _atomic_write(
        layout_path,
        (
            json.dumps(
                {
                    "schema": 1,
                    "faces": faces,
                    "flavor": flavor,
                    "skipped": export.skipped,
                },
                ensure_ascii=False,
                indent=2,
            )
            + "\n"
        ).encode(),
    )
    # On a first install, publish the manifest last so module discovery sees the finished data.
    script = target / "script.lua"
    if not script.exists():
        shutil.copyfile(SOURCE / "script.lua", script)
    else:
        # Keyglass reloads a module when its manifest or entrypoint changes, not its data/; touch
        # the entrypoint so the running module picks up the new layout.
        script.touch()
    if not manifest.exists():
        shutil.copyfile(SOURCE / "module.toml", manifest)
    return {
        "faces": len(faces),
        "icons": sum("icon" in f for f in faces),
        "skipped": export.skipped,
        "flavor": flavor,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "export", type=Path, help=".txt file saved from Myslot's Export panel"
    )
    parser.add_argument(
        "--target",
        type=Path,
        required=True,
        help="destination wow-key-faces directory (to import into the installed module, use "
        "`fluxctl modules binding-layout wow-key-faces --import FILE` instead)",
    )
    parser.add_argument(
        "--flavor",
        choices=sorted(FLAVORS),
        help="override detected WoW client for icon lookup",
    )
    args = parser.parse_args()
    target = args.target.expanduser().absolute()
    try:
        print(
            json.dumps(
                {
                    "module": str(target),
                    **import_layout(args.export, target, args.flavor),
                },
                indent=2,
            )
        )
    except (OSError, ValueError) as exc:
        parser.exit(1, f"WoW Key Faces: {exc}\n")


if __name__ == "__main__":
    main()
