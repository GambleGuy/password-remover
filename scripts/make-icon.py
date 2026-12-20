#!/usr/bin/env python3
"""Creates Support/AppIcon.icns and Support/AppIcon-1024.png.

Needs Pillow: python3 -m pip install pillow
Run from the project root: python3 scripts/make-icon.py
"""

from pathlib import Path
import struct

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SUPPORT = ROOT / "Support"
S = 4  # supersampling factor
SIZE = 1024


def px(value):
    return int(round(value * S))


def rounded_mask(box, radius, size=SIZE):
    mask = Image.new("L", (px(size), px(size)), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        tuple(px(v) for v in box), radius=px(radius), fill=255
    )
    return mask


def diagonal_gradient(size, top_left, bottom_right):
    image = Image.new("RGB", (size, size))
    pixels = image.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            pixels[x, y] = tuple(
                int(round(a + (b - a) * t)) for a, b in zip(top_left, bottom_right)
            )
    return image.resize((px(SIZE), px(SIZE)), Image.Resampling.BICUBIC)


def vertical_gradient_mask(mask, top_color, bottom_color, box):
    x0, y0, x1, y1 = box
    width, height = px(x1 - x0), px(y1 - y0)
    strip = Image.new("RGB", (1, max(height, 1)))
    strip_pixels = strip.load()
    for y in range(height):
        t = y / max(height - 1, 1)
        strip_pixels[0, y] = tuple(
            int(round(a + (b - a) * t)) for a, b in zip(top_color, bottom_color)
        )
    gradient = strip.resize((width, height), Image.Resampling.NEAREST).convert("RGBA")
    layer = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    layer.paste(gradient, (px(x0), px(y0)))
    layer.putalpha(mask)
    return layer


def paste_mask(canvas, color, mask, offset=(0, 0)):
    layer = Image.new("RGBA", canvas.size, color)
    layer.putalpha(mask)
    if offset != (0, 0):
        shifted = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        shifted.paste(layer, (px(offset[0]), px(offset[1])))
        layer = shifted
    canvas.alpha_composite(layer)


def build_icon():
    canvas = Image.new("RGBA", (px(SIZE), px(SIZE)), (0, 0, 0, 0))

    # Rounded-square app tile.
    tile_box = (92, 86, 932, 926)
    tile_mask = rounded_mask(tile_box, 214)

    # Soft shadow under the tile.
    shadow_mask = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(shadow_mask).rounded_rectangle(
        tuple(px(v) for v in (102, 116, 922, 944)), radius=px(214), fill=105
    )
    shadow_mask = shadow_mask.filter(ImageFilter.GaussianBlur(px(24)))
    paste_mask(canvas, (20, 24, 70, 255), shadow_mask)

    gradient = diagonal_gradient(256, (59, 130, 246), (49, 46, 129)).convert("RGBA")
    gradient.putalpha(tile_mask)
    canvas.alpha_composite(gradient)

    # Subtle light rim and top sheen.
    rim = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    rim_draw = ImageDraw.Draw(rim)
    rim_draw.rounded_rectangle(
        tuple(px(v) for v in (104, 98, 920, 914)),
        radius=px(202),
        outline=(255, 255, 255, 42),
        width=px(5),
    )
    canvas.alpha_composite(rim)

    # White document with a folded corner.
    doc_box = (346, 186, 678, 802)
    doc_mask = rounded_mask(doc_box, 36)
    cut = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(cut).polygon(
        [(px(580), px(180)), (px(684), px(180)), (px(684), px(288))], fill=255
    )
    doc_mask = ImageChops.subtract(doc_mask, cut)

    doc_shadow = doc_mask.filter(ImageFilter.GaussianBlur(px(20)))
    paste_mask(canvas, (15, 18, 60, 120), doc_shadow, offset=(0, 16))

    doc_layer = vertical_gradient_mask(doc_mask, (255, 255, 255), (235, 240, 255), doc_box)
    canvas.alpha_composite(doc_layer)

    draw = ImageDraw.Draw(canvas)
    # Folded corner triangle.
    draw.polygon(
        [(px(580), px(186)), (px(580), px(284)), (px(678), px(284))],
        fill=(191, 207, 250, 255),
    )
    draw.line(
        [(px(584), px(188)), (px(584), px(280))],
        fill=(255, 255, 255, 150),
        width=px(4),
    )

    # Document text lines.
    for y, width in ((278, 184), (322, 226), (366, 132)):
        draw.rounded_rectangle(
            (px(392), px(y), px(392 + width), px(y + 16)),
            radius=px(8),
            fill=(203, 213, 225, 255),
        )

    # Open padlock shackle.
    amber = (251, 191, 36, 255)
    shackle_width = px(46)
    draw.arc(
        (px(424), px(398), px(600), px(574)),
        start=180,
        end=360,
        fill=amber,
        width=shackle_width,
    )
    # Left leg goes into the lock body.
    draw.rounded_rectangle(
        (px(401), px(486), px(447), px(590)), radius=px(23), fill=amber
    )
    # Right leg is lifted out of the body, so the lock is visibly open.
    draw.rounded_rectangle(
        (px(577), px(432), px(623), px(500)), radius=px(23), fill=amber
    )

    # Lock body shadow and body.
    lock_box = (376, 552, 648, 746)
    body_mask = rounded_mask(lock_box, 46)
    body_shadow = body_mask.filter(ImageFilter.GaussianBlur(px(14)))
    paste_mask(canvas, (18, 18, 55, 135), body_shadow, offset=(0, 12))

    body_layer = vertical_gradient_mask(body_mask, (254, 240, 138), (245, 158, 11), lock_box)
    canvas.alpha_composite(body_layer)

    body_highlight = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(body_highlight).rounded_rectangle(
        tuple(px(v) for v in (396, 568, 628, 730)),
        radius=px(34),
        outline=(255, 255, 255, 70),
        width=px(4),
    )
    canvas.alpha_composite(body_highlight)

    # Keyhole.
    draw = ImageDraw.Draw(canvas)
    draw.ellipse((px(486), px(604), px(538), px(656)), fill=(49, 46, 129, 255))
    draw.rounded_rectangle(
        (px(500), px(640), px(524), px(696)), radius=px(12), fill=(49, 46, 129, 255)
    )

    return canvas


def png_bytes(image, size):
    resized = image.resize((size, size), Image.Resampling.LANCZOS)
    from io import BytesIO

    buffer = BytesIO()
    resized.save(buffer, format="PNG", optimize=True)
    return buffer.getvalue()


def write_icns(icon):
    chunks = [
        (b"icp4", 16),
        (b"icp5", 32),
        (b"icp6", 64),
        (b"ic07", 128),
        (b"ic08", 256),
        (b"ic09", 512),
        (b"ic10", 1024),
        (b"ic11", 32),
        (b"ic12", 64),
        (b"ic13", 256),
        (b"ic14", 512),
    ]
    payload = b""
    for kind, size in chunks:
        data = png_bytes(icon, size)
        payload += kind + struct.pack(">I", len(data) + 8) + data
    data = b"icns" + struct.pack(">I", len(payload) + 8) + payload
    (SUPPORT / "AppIcon.icns").write_bytes(data)


def main():
    SUPPORT.mkdir(exist_ok=True)
    icon = build_icon()
    icon.resize((1024, 1024), Image.Resampling.LANCZOS).save(
        SUPPORT / "AppIcon-1024.png", optimize=True
    )
    write_icns(icon)
    print("Created Support/AppIcon.icns and Support/AppIcon-1024.png")


if __name__ == "__main__":
    main()
