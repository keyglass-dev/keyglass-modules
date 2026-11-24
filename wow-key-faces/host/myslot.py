"""Read-only Myslot v42 decoder for default WoW action-bar bindings.

Wire format: https://github.com/tg123/myslot/blob/master/protobuf/MySlot.proto
Legacy key/binding numbers: https://github.com/tg123/myslot/blob/master/keys.lua
"""

import base64
import binascii
from dataclasses import dataclass
import re
import zlib

MAX_EXPORT_BYTES = 512 * 1024


class ExportError(ValueError):
    """The input is not a supported Myslot export."""


@dataclass(frozen=True)
class Face:
    key: str
    mods: int
    kind: str
    action_id: int


@dataclass(frozen=True)
class Export:
    faces: tuple[Face, ...]
    game_version: str | None
    skipped: int


def _varint(data, pos):
    result = 0
    for shift in range(0, 64, 7):
        if pos == len(data):
            break
        byte = data[pos]
        pos += 1
        if shift == 63 and byte > 1:
            break
        result |= (byte & 127) << shift
        if byte < 128:
            return result, pos
    raise ExportError("Truncated or oversized Myslot field")


def _fields(data):
    pos = 0
    while pos < len(data):
        tag, pos = _varint(data, pos)
        number, wire = tag >> 3, tag & 7
        if not 1 <= number < 1 << 29:
            raise ExportError("Invalid Myslot field number")
        if wire == 0:
            value, pos = _varint(data, pos)
        elif wire in (1, 2, 5):
            size = 8 if wire == 1 else 4
            if wire == 2:
                size, pos = _varint(data, pos)
            end = pos + size
            if end > len(data):
                raise ExportError("Truncated Myslot field")
            value, pos = data[pos:end], end
        else:
            raise ExportError(f"Unsupported Myslot field type {wire}")
        yield number, value


# (First legacy binding number, first action slot) for Action Bars 1–8.
_BARS = (
    (26, 1),
    (198, 61),
    (210, 49),
    (222, 25),
    (234, 37),
    (324, 145),
    (336, 157),
    (348, 169),
)


def _slot_for(binding):
    command = binding.get(15)
    if isinstance(command, bytes):
        match = re.fullmatch(
            rb"(?:ACTIONBUTTON|MULTIACTIONBAR([1-7])BUTTON)([1-9]|1[0-2])", command
        )
        if match:
            bar, position = match.groups()
            return _BARS[int(bar or b"0")][1] + int(position) - 1
        return None
    number = binding.get(1)
    if isinstance(number, int):
        for start, slot in _BARS:
            if start <= number < start + 12:
                return slot + number - start
    return None


# Myslot modifier bits are Alt, Ctrl, Shift, Meta; KeyGlass uses Ctrl, Shift, Alt, Cmd.
_LEGACY_MASK = {
    0: 0,
    1: 4,
    2: 2,
    3: 1,
    4: 8,
    100: 6,
    101: 5,
    106: 3,
    107: 6,
    108: 3,
    109: 5,
    **dict.fromkeys(range(110, 116), 7),
    116: 9,
    117: 10,
    118: 12,
    119: 11,
    120: 13,
    121: 14,
}
_PUNCT = dict(
    zip(
        "`-=[];'\\,./",
        (
            "GRV",
            "MINS",
            "EQL",
            "LBRC",
            "RBRC",
            "SCLN",
            "QUOT",
            "BSLS",
            "COMM",
            "DOT",
            "SLSH",
        ),
    )
)
_NAV = {
    "CAPSLOCK": "CAPS",
    "PAGEDOWN": "PGDN",
    "PAGEUP": "PGUP",
    "END": "END",
    "HOME": "HOME",
    "DELETE": "DEL",
    "INSERT": "INS",
    "DOWN": "DOWN",
    "RIGHT": "RGHT",
    "UP": "UP",
    "LEFT": "LEFT",
    "TAB": "TAB",
    "BACKSPACE": "BSPC",
    "ENTER": "ENT",
    "ESCAPE": "ESC",
    "SPACE": "SPC",
    "PRINTSCREEN": "PSCR",
}
_LEGACY_KEYS = {
    **{n: f"F{n}" for n in range(1, 13)},
    **{55 + n: str(n) for n in range(10)},
    **{n: chr(n) for n in range(65, 91)},
    **dict(enumerate(_PUNCT, 91)),
    **dict(zip((102, *range(104, 118), 125, 129), _NAV)),
}


def _physical_key(data):
    fields = dict(_fields(data))
    mask = fields.get(3, _LEGACY_MASK.get(fields.get(2)))
    if not isinstance(mask, int) or not 0 <= mask <= 15:
        return None
    key = _LEGACY_KEYS.get(fields.get(1))
    if fields.get(1) == 0 and isinstance(fields.get(15), bytes):
        key = fields[15].decode("ascii", errors="replace").upper()
    if not key:
        return None
    if not re.fullmatch(r"[A-Z0-9]|F(?:[1-9]|1[0-2])", key):
        key = _PUNCT.get(key) or _NAV.get(key)
    if key is None:
        return None
    mods = ((mask & 1) << 2) | ((mask & 6) >> 1) | (mask & 8)
    return f"KC_{key}", mods


def decode_export(text: str) -> Export:
    """Decode an export without executing its Lua or importing anything into WoW."""
    if len(text) > MAX_EXPORT_BYTES:
        raise ExportError("Myslot export exceeds 512 KiB")
    version = re.search(
        r"^#\s*Wow Version:\s*([\d.]+)", text, re.MULTILINE | re.IGNORECASE
    )
    body = "".join(
        line.strip()
        for line in text.lstrip("\ufeff").splitlines()
        if not line.lstrip().startswith(("#", "@"))
    )
    try:
        data = base64.b64decode(body, validate=True)
    except (ValueError, binascii.Error) as exc:
        raise ExportError("Expected text copied from Myslot's Export panel") from exc
    if len(data) < 8 or data[0] != 42:
        raise ExportError("Expected a Myslot v42 export")
    if int.from_bytes(data[4:8], "big") != zlib.crc32(data[:4] + b"\0" * 4 + data[8:]):
        raise ExportError("Myslot checksum mismatch; export is incomplete or modified")

    actions = {}
    bindings = []
    for number, value in _fields(data[8:]):
        if not isinstance(value, bytes):
            continue
        if number == 1:
            slot = dict(_fields(value))
            kind = {1: "spell", 2: "item"}.get(slot.get(2))
            ident = slot.get(3)
            if kind and isinstance(ident, int) and 0 < ident <= 0xFFFFFFFF:
                actions[slot.get(1)] = (kind, ident)
        elif number == 2:
            bindings.append(value)

    assigned = {}
    ambiguous = set()
    skipped = 0
    for data in bindings:
        parts = list(_fields(data))
        slot = _slot_for(dict(parts))
        if slot is None:
            continue  # Movement, menus, addon-specific commands, etc. are not default action bars.
        action = actions.get(slot)
        for number, data in parts:
            if number not in (2, 3, 4) or not isinstance(data, bytes):
                continue
            key = _physical_key(data)
            if key is None or action is None:
                skipped += 1
                continue
            face = Face(*key, *action)
            if key in assigned and assigned[key] != face:
                ambiguous.add(key)
            assigned[key] = face
    faces = tuple(assigned[key] for key in sorted(assigned.keys() - ambiguous))
    return Export(faces, version[1] if version else None, skipped + len(ambiguous))
