"""Prepare transparent key-cap art from a downloaded spell or item icon."""

from io import BytesIO
import math

from PIL import Image, ImageOps

# KeyGlass's centered image slot is about 81% of the short side of a standard
# key (105.5px minus 20px padding). Fractions below are in units of a whole key.
IMAGE_SLOT = 0.81
OPAQUE_SPAN = 0.50
OUTER_SPAN = 0.70
CORNER_RADIUS = 0.14
TEXTURE_SIZE = 96


def soft_key_icon(source: bytes) -> bytes:
    """Return a centered PNG with rounded corners and a 50–70% alpha feather."""
    with Image.open(BytesIO(source), formats=["JPEG"]) as art:
        if max(art.size) > 512:
            raise ValueError("Icon dimensions exceed 512 pixels")
        art_size = round(TEXTURE_SIZE * OUTER_SPAN / IMAGE_SLOT)
        pad = (TEXTURE_SIZE - art_size) // 2
        canvas = Image.new("RGBA", (TEXTURE_SIZE, TEXTURE_SIZE))
        canvas.paste(
            ImageOps.fit(
                art.convert("RGB"), (art_size, art_size), Image.Resampling.LANCZOS
            ),
            (pad, pad),
        )

    feather = (OUTER_SPAN - OPAQUE_SPAN) / 2
    straight_half = OUTER_SPAN / 2 - CORNER_RADIUS
    axis = [
        abs((i + 0.5) / TEXTURE_SIZE - 0.5) * IMAGE_SLOT for i in range(TEXTURE_SIZE)
    ]
    alpha = bytearray()
    for y in axis:
        for x in axis:
            dx, dy = x - straight_half, y - straight_half
            distance = (
                math.hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - CORNER_RADIUS
            )
            t = max(0.0, min(1.0, -distance / feather))
            alpha.append(round(255 * t * t * (3 - 2 * t)))
    canvas.putalpha(Image.frombytes("L", canvas.size, bytes(alpha)))
    result = BytesIO()
    canvas.save(result, format="PNG", optimize=True)
    return result.getvalue()
