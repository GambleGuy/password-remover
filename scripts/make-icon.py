#!/usr/bin/env python3
"""Creates Support/AppIcon.icns and Support/AppIcon-1024.png.

Needs Pillow: python3 -m pip install pillow
Run from the project root: python3 scripts/make-icon.py
"""

from io import BytesIO
from pathlib import Path
import struct

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SUPPORT = ROOT / "Support"
S = 4  # supersampling factor
SIZE = 1024


def px(value):
    return int(round(value * S))


def box_px(box):
    return [px(v) for v in box]


def rounded_mask(box, radius):
    mask = Image.new("L", (px(SIZE), px(SIZE)), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box_px(box), radius=px(radius), fill=255)
    return mask


def paste_mask(canvas, color, mask):
    layer = Image.new("RGBA", canvas.size, color)
    layer.putalpha(mask)
    canvas.alpha_composite(layer)


def gradient_layer(mask, box, top_color, bottom_color):
    x0, y0, x1, y1 = box
    width, height = px(x1 - x0), px(y1 - y0)
    strip = Image.new("RGB", (1, max(height, 1)))
    for y in range(height):
        t = y / max(height - 1, 1)
        strip.putpixel(
            (0, y),
            tuple(int(round(a + (b - a) * t)) for a, b in zip(top_color, bottom_color)),
        )
    gradient = strip.resize((width, height), Image.Resampling.NEAREST).convert("RGBA")
    layer = Image.new("RGBA", (px(SIZE), px(SIZE)), (0, 0, 0, 255))
    layer.paste(gradient, (px(x0), px(y0)))
    layer.putalpha(mask)
    return layer


def build_icon():
    canvas = Image.new("RGBA", (px(SIZE), px(SIZE)), (0, 0, 0, 0))

    # --- Tile -------------------------------------------------------------
    tile_box = (98, 90, 926, 918)
    tile_radius = 208
    tile_mask = rounded_mask(tile_box, tile_radius)

    shadow_mask = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(shadow_mask).rounded_rectangle(
        box_px((106, 122, 918, 942)), radius=px(tile_radius), fill=115
    )
    shadow_mask = shadow_mask.filter(ImageFilter.GaussianBlur(px(22)))
    paste_mask(canvas, (16, 22, 70, 255), shadow_mask)

    tile = gradient_layer(tile_mask, (90, 82, 934, 926), (58, 134, 246), (45, 40, 170))
    canvas.alpha_composite(tile)

    # Soft light glow at the top.
    glow = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(glow).ellipse(box_px((-60, -200, 1084, 400)), fill=52)
    glow = glow.filter(ImageFilter.GaussianBlur(px(90)))
    glow = ImageChops.multiply(glow, tile_mask)
    paste_mask(canvas, (255, 255, 255, 255), glow)

    # Thin light rim inside the tile.
    rim = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        box_px((112, 104, 912, 904)),
        radius=px(tile_radius - 14),
        outline=(255, 255, 255, 48),
        width=px(4),
    )
    canvas.alpha_composite(rim)

    # --- Document ---------------------------------------------------------
    sheet_box = (352, 172, 672, 818)
    sheet_radius = 38
    fold = 96

    sheet_mask = rounded_mask(sheet_box, sheet_radius)
    cut = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(cut).polygon(
        [
            (px(sheet_box[2] - fold - 160), px(sheet_box[1] - 160)),
            (px(sheet_box[2] + 160), px(sheet_box[1] - 160)),
            (px(sheet_box[2] + 160), px(sheet_box[1] + fold + 160)),
        ],
        fill=255,
    )
    sheet_mask = ImageChops.subtract(sheet_mask, cut)

    sheet_shadow = sheet_mask.filter(ImageFilter.GaussianBlur(px(20)))
    shifted = Image.new("L", canvas.size, 0)
    shifted.paste(sheet_shadow, (0, px(18)))
    paste_mask(canvas, (12, 16, 60, 110), shifted)

    sheet = gradient_layer(sheet_mask, sheet_box, (255, 255, 255), (232, 239, 255))
    canvas.alpha_composite(sheet)

    draw = ImageDraw.Draw(canvas)

    # Folded corner.
    fold_tip_x = sheet_box[2]
    fold_tip_y = sheet_box[1]
    draw.polygon(
        [
            (px(fold_tip_x - fold), px(fold_tip_y + 2)),
            (px(fold_tip_x - 2), px(fold_tip_y + fold)),
            (px(fold_tip_x - fold), px(fold_tip_y + fold)),
        ],
        fill=(191, 207, 250, 255),
    )
    draw.line(
        [
            (px(fold_tip_x - fold + 4), px(fold_tip_y + 4)),
            (px(fold_tip_x - fold + 4), px(fold_tip_y + fold - 4)),
        ],
        fill=(255, 255, 255, 140),
        width=px(4),
    )

    # Two text lines.
    for x, y, width in ((392, 268, 150), (392, 316, 216)):
        draw.rounded_rectangle(
            (px(x), px(y), px(x + width), px(y + 18)),
            radius=px(9),
            fill=(206, 215, 230, 255),
        )

    # --- Open padlock -----------------------------------------------------
    # Open padlock: an arc with two legs. The left leg reaches into the
    # body, the right leg is a short capsule above the body.
    shackle_color = (240, 152, 12, 255)
    stroke = 44
    half = stroke / 2
    arc_box = (416, 420, 608, 612)
    draw.arc(box_px(arc_box), start=180, end=360, fill=shackle_color, width=px(stroke))

    # Rounded joints at the ends of the arc.
    draw.ellipse(box_px((416, 516 - half, 416 + stroke, 516 + half)), fill=shackle_color)
    draw.ellipse(
        box_px((608 - stroke, 516 - half, 608, 516 + half)), fill=shackle_color
    )

    # Left leg goes down into the lock body.
    draw.rectangle(
        (px(416), px(516), px(416 + stroke), px(604)), fill=shackle_color
    )
    # Right leg is short and ends above the body: the lock is open.
    draw.rounded_rectangle(
        (px(608 - stroke), px(516), px(608), px(548)),
        radius=px(half),
        fill=shackle_color,
    )

    # Lock body.
    body_box = (384, 574, 640, 762)
    body_mask = rounded_mask(body_box, 52)
    body_shadow = body_mask.filter(ImageFilter.GaussianBlur(px(14)))
    shifted_body = Image.new("L", canvas.size, 0)
    shifted_body.paste(body_shadow, (0, px(12)))
    paste_mask(canvas, (14, 16, 56, 125), shifted_body)

    body = gradient_layer(body_mask, body_box, (254, 240, 138), (243, 156, 10))
    canvas.alpha_composite(body)

    highlight = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(highlight).rounded_rectangle(
        box_px((398, 588, 626, 748)),
        radius=px(40),
        outline=(255, 255, 255, 84),
        width=px(4),
    )
    canvas.alpha_composite(highlight)

    # Keyhole.
    draw = ImageDraw.Draw(canvas)
    keyhole = (49, 46, 129, 255)
    draw.ellipse(box_px((485, 622, 539, 676)), fill=keyhole)
    draw.rounded_rectangle(
        box_px((500, 660, 524, 712)), radius=px(12), fill=keyhole
    )

    return canvas


def png_bytes(image, size):
    resized = image.resize((size, size), Image.Resampling.LANCZOS)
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
