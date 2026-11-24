#!/usr/bin/env python3
"""KeyGlass binding-import hook: import a UTF-8 Myslot export from stdin."""

from pathlib import Path
import sys
import tempfile


def main():
    try:
        from import_myslot import MAX_EXPORT_BYTES, import_layout
    except ModuleNotFoundError as exc:
        if exc.name == "PIL":
            sys.exit(
                "WoW Key Faces needs Pillow. Install host/requirements.txt with Python."
            )
        raise

    contents = sys.stdin.buffer.read(MAX_EXPORT_BYTES + 1)
    if len(contents) > MAX_EXPORT_BYTES:
        sys.exit("Myslot export exceeds 512 KiB")
    target = Path(__file__).resolve().parents[1]
    try:
        with tempfile.TemporaryDirectory() as scratch:
            source = Path(scratch) / "export.txt"
            source.write_bytes(contents)
            import_layout(source, target)
    except (OSError, ValueError) as exc:
        sys.exit(f"WoW Key Faces: {exc}")


if __name__ == "__main__":
    main()
