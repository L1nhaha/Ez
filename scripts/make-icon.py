#!/usr/bin/env python3
"""Generate the Ez易压 .icns without Xcode (Pillow + iconutil)."""
from pathlib import Path
import math
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
ICONSET = ROOT / ".build" / "AppIcon.iconset"
SOURCE = RESOURCES / "AppIcon-Source.png"

BASE = 1024
SCALE = 4
S = BASE * SCALE


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def rgb(hex_value):
    hex_value = hex_value.lstrip("#")
    return tuple(int(hex_value[i:i + 2], 16) for i in (0, 2, 4))


def rounded_mask(size, box, radius):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle(box, radius=radius, fill=255)
    return mask


def vertical_gradient(size, top, bottom):
    gradient = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(gradient)
    for y in range(size):
        t = y / max(1, size - 1)
        d.line((0, y, size, y), fill=lerp(top, bottom, t))
    return gradient


def radial_glow(size, center, radius, color):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    steps = 40
    for i in range(steps, 0, -1):
        r = radius * i / steps
        alpha = int(22 * (1 - i / steps) ** 1.7)
        d.ellipse((center[0] - r, center[1] - r, center[0] + r, center[1] + r), fill=color + (alpha,))
    return layer


def build_master():
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    margin = int(74 * SCALE)
    radius = int(214 * SCALE)
    mask = rounded_mask(S, (margin, margin, S - margin, S - margin), radius)

    grad = vertical_gradient(S, rgb("#4154EE"), rgb("#00B6AF"))
    canvas.paste(grad, (0, 0), mask)

    # Soft light from the upper left.
    glow = radial_glow(S, (int(S * 0.25), int(S * 0.2)), int(S * 0.55), (255, 255, 255))
    canvas.alpha_composite(Image.composite(glow, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask))

    # Inner border for depth.
    border = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(border)
    bd.rounded_rectangle(
        (margin + int(5 * SCALE), margin + int(5 * SCALE), S - margin - int(5 * SCALE), S - margin - int(5 * SCALE)),
        radius=radius - int(5 * SCALE),
        outline=(255, 255, 255, 52),
        width=int(3 * SCALE),
    )
    canvas.alpha_composite(border)

    # Shadow beneath the archive.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        (int(250 * SCALE), int(390 * SCALE), int(790 * SCALE), int(785 * SCALE)),
        radius=int(48 * SCALE),
        fill=(8, 32, 82, 74),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(int(24 * SCALE)))
    canvas.alpha_composite(shadow)

    white = (250, 252, 255, 255)
    white_soft = (226, 237, 255, 255)
    ink = rgb("#173577")
    accent = rgb("#00AFA8")

    # Archive handle.
    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle(
        (int(413 * SCALE), int(292 * SCALE), int(611 * SCALE), int(382 * SCALE)),
        radius=int(30 * SCALE), fill=white,
    )

    # Lid and body.
    d.rounded_rectangle(
        (int(232 * SCALE), int(346 * SCALE), int(792 * SCALE), int(482 * SCALE)),
        radius=int(36 * SCALE), fill=white,
    )
    body = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(body)
    bd.rounded_rectangle(
        (int(272 * SCALE), int(454 * SCALE), int(752 * SCALE), int(754 * SCALE)),
        radius=int(38 * SCALE), fill=white,
    )
    # Subtle body shading.
    shade = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shade)
    sd.rectangle((int(272 * SCALE), int(650 * SCALE), int(752 * SCALE), int(754 * SCALE)), fill=(206, 222, 249, 60))
    shade = shade.filter(ImageFilter.GaussianBlur(int(20 * SCALE)))
    body.alpha_composite(Image.composite(shade, Image.new("RGBA", (S, S), (0, 0, 0, 0)), rounded_mask(S, (int(272 * SCALE), int(454 * SCALE), int(752 * SCALE), int(754 * SCALE)), int(38 * SCALE))))
    canvas.alpha_composite(body)

    # Lid/base divider.
    d.line((int(250 * SCALE), int(482 * SCALE), int(774 * SCALE), int(482 * SCALE)), fill=(216, 228, 249, 255), width=int(4 * SCALE))

    # Zipper channel and teeth.
    d.rounded_rectangle(
        (int(483 * SCALE), int(470 * SCALE), int(541 * SCALE), int(724 * SCALE)),
        radius=int(18 * SCALE), fill=(220, 232, 251, 255),
    )
    for index, y in enumerate(range(502, 712, 26)):
        width = int(19 * SCALE)
        offset = int(8 * SCALE) if index % 2 == 0 else int(31 * SCALE)
        d.rounded_rectangle(
            (int(483 * SCALE) + offset, int(y * SCALE), int(483 * SCALE) + offset + width, int((y + 11) * SCALE)),
            radius=int(5 * SCALE), fill=ink,
        )
    # Zipper pull.
    d.rounded_rectangle(
        (int(495 * SCALE), int(420 * SCALE), int(529 * SCALE), int(492 * SCALE)),
        radius=int(17 * SCALE), fill=accent,
    )
    d.ellipse(
        (int(500 * SCALE), int(428 * SCALE), int(524 * SCALE), int(452 * SCALE)),
        fill=(238, 255, 253, 255),
    )

    # Magnifying glass shadow.
    lens_center = (int(724 * SCALE), int(620 * SCALE))
    lens_r = int(166 * SCALE)
    glass = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glass)
    gd.line(
        (int(824 * SCALE), int(734 * SCALE), int(920 * SCALE), int(836 * SCALE)),
        fill=(7, 44, 98, 64), width=int(68 * SCALE)
    )
    glass = glass.filter(ImageFilter.GaussianBlur(int(18 * SCALE)))
    canvas.alpha_composite(glass)

    # Handle.
    d.line(
        (int(820 * SCALE), int(728 * SCALE), int(908 * SCALE), int(824 * SCALE)),
        fill=white, width=int(60 * SCALE)
    )
    d.line(
        (int(820 * SCALE), int(728 * SCALE), int(908 * SCALE), int(824 * SCALE)),
        fill=(238, 246, 255, 255), width=int(44 * SCALE)
    )

    # Lens.
    d.ellipse(
        (lens_center[0] - lens_r, lens_center[1] - lens_r, lens_center[0] + lens_r, lens_center[1] + lens_r),
        fill=white,
    )
    inner_r = lens_r - int(26 * SCALE)
    lens_fill = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lens_fill)
    ld.ellipse(
        (lens_center[0] - inner_r, lens_center[1] - inner_r, lens_center[0] + inner_r, lens_center[1] + inner_r),
        fill=(214, 238, 255, 255),
    )
    canvas.alpha_composite(lens_fill)

    # Eye inside the lens: an eye shape with teal iris and dark pupil.
    eye_w = int(210 * SCALE)
    eye_h = int(112 * SCALE)
    ex, ey = lens_center
    points = []
    for i in range(61):
        t = math.pi * i / 60
        points.append((ex - eye_w // 2 + eye_w * i / 60, ey - int(eye_h * 0.45 * math.sin(t))))
    for i in range(61):
        t = math.pi * i / 60
        points.append((ex + eye_w // 2 - eye_w * i / 60, ey + int(eye_h * 0.45 * math.sin(t))))
    d.polygon(points, fill=(255, 255, 255, 255))

    iris_r = int(50 * SCALE)
    d.ellipse((ex - iris_r, ey - iris_r, ex + iris_r, ey + iris_r), fill=accent)
    pupil_r = int(23 * SCALE)
    d.ellipse((ex - pupil_r, ey - pupil_r, ex + pupil_r, ey + pupil_r), fill=ink)
    d.ellipse((ex - int(8 * SCALE), ey - int(29 * SCALE), ex + int(2 * SCALE), ey - int(19 * SCALE)), fill=(255, 255, 255, 230))

    # Glass highlight.
    highlight = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(highlight)
    hd.arc(
        (lens_center[0] - inner_r + int(16 * SCALE), lens_center[1] - inner_r + int(16 * SCALE),
         lens_center[0] + inner_r - int(16 * SCALE), lens_center[1] + inner_r - int(16 * SCALE)),
        start=205, end=280, fill=(255, 255, 255, 150), width=int(12 * SCALE)
    )
    canvas.alpha_composite(highlight)

    return canvas


def main():
    if SOURCE.exists():
        with Image.open(SOURCE) as source:
            master = source.convert("RGBA").resize((S, S), Image.LANCZOS)
    else:
        master = build_master()
    RESOURCES.mkdir(exist_ok=True)
    master.resize((BASE, BASE), Image.LANCZOS).save(RESOURCES / "AppIcon-1024.png")

    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    ICONSET.mkdir(parents=True)

    specs = [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
    ]
    for name, size in specs:
        master.resize((size, size), Image.LANCZOS).save(ICONSET / name)

    subprocess.run(["iconutil", "-c", "icns", str(ICONSET), "-o", str(RESOURCES / "AppIcon.icns")], check=True)
    print(f"Wrote {RESOURCES / 'AppIcon.icns'}")


if __name__ == "__main__":
    main()
