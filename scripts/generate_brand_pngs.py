#!/usr/bin/env python3
"""Render anti-aliased PNG app icon and splash assets for Kotto from exact geometric primitives."""
import math
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAND_DIR = os.path.join(ROOT, "assets", "brand")

COBALT = (30, 79, 214, 255)      # #1E4FD6 Deep Aizome Cobalt
ALABASTER = (247, 249, 252, 255) # #F7F9FC Cool Alabaster White
TRANSPARENT = (0, 0, 0, 0)


def draw_thick_arc(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    radius: float,
    start_deg: float,
    end_deg: float,
    width: float,
    color: tuple[int, int, int, int],
) -> None:
    """Draw a smooth circular arc with round endcaps via dense high-res polygon sampling."""
    steps = 120
    half_w = width / 2.0
    outer_pts = []
    inner_pts = []
    for i in range(steps + 1):
        angle = math.radians(start_deg + (end_deg - start_deg) * (i / steps))
        cos_a = math.cos(angle)
        sin_a = math.sin(angle)
        outer_pts.append((cx + (radius + half_w) * cos_a, cy + (radius + half_w) * sin_a))
        inner_pts.append((cx + (radius - half_w) * cos_a, cy + (radius - half_w) * sin_a))
    draw.polygon(outer_pts + list(reversed(inner_pts)), fill=color)

    for deg in (start_deg, end_deg):
        angle = math.radians(deg)
        ex = cx + radius * math.cos(angle)
        ey = cy + radius * math.sin(angle)
        draw.ellipse((ex - half_w, ey - half_w, ex + half_w, ey + half_w), fill=color)


def render_kotto_mark(
    size: int,
    bg: tuple[int, int, int, int],
    fg: tuple[int, int, int, int],
    scale: float,
    out_path: str,
) -> None:
    ss = 4
    w = size * ss
    img = Image.new("RGBA", (w, w), bg)
    draw = ImageDraw.Draw(img)

    # Geometry defined in 512x512 unit space, optically centered around (256, 256).
    unit = (w / 512.0) * scale
    ox = (w - 512.0 * unit) / 2.0
    oy = (w - 512.0 * unit) / 2.0

    def tx(v: float) -> float:
        return ox + v * unit

    def ty(v: float) -> float:
        return oy + v * unit

    # Left architectural speech monolith (rounded vertical bar)
    draw.rounded_rectangle(
        (tx(112), ty(112), tx(176), ty(400)),
        radius=32 * unit,
        fill=fg,
    )

    # Focal speech origin dot
    cx = tx(232)
    cy = ty(256)
    r_dot = 30 * unit
    draw.ellipse((cx - r_dot, cy - r_dot, cx + r_dot, cy + r_dot), fill=fg)

    # Concentric acoustic wave arcs (matching kotto_mark.svg proportions)
    draw_thick_arc(draw, cx, cy, 94 * unit, -52, 52, 42 * unit, fg)
    draw_thick_arc(draw, cx, cy, 162 * unit, -52, 52, 42 * unit, fg)

    final = img.resize((size, size), Image.Resampling.LANCZOS)
    final.save(out_path, format="PNG")
    print(f"Rendered {out_path} ({size}x{size})")


def main() -> None:
    os.makedirs(BRAND_DIR, exist_ok=True)
    # 1024x1024 iOS & legacy Android full-bleed Cobalt icon with Alabaster mark
    render_kotto_mark(1024, COBALT, ALABASTER, 0.86, os.path.join(BRAND_DIR, "kotto_icon_1024.png"))
    # 1024x1024 Android adaptive foreground (safe 66dp/108dp ~ 61% inner zone)
    render_kotto_mark(1024, TRANSPARENT, ALABASTER, 0.58, os.path.join(BRAND_DIR, "kotto_android_fg_1024.png"))
    # 512x512 Minimalist splash emblem (Cobalt mark on transparent over #F7F9FC splash)
    render_kotto_mark(512, TRANSPARENT, COBALT, 0.72, os.path.join(BRAND_DIR, "kotto_splash_512.png"))


if __name__ == "__main__":
    main()
