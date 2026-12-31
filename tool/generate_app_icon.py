#!/usr/bin/env python3
"""Generate replaceable concept-A launcher assets for Oh My AstrBot.

Geometry follows docs/prototype/index.html `#i-mascot-a`:
cream #FAF9F5 background, terracotta speech bubble, cream face, dark eyes,
gold star. iOS marketing icons are opaque. Android adaptive foreground stays
inside the 66/108 safe zone.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
CREAM = (250, 249, 245, 255)
FACE = (255, 247, 239, 255)
TERRACOTTA = (201, 100, 66, 255)
INK = (49, 40, 33, 255)
GOLD = (232, 184, 102, 255)
WHITE = (255, 255, 255, 255)
SAFE_RATIO = 66 / 108


def _scale(size: int, value: float) -> float:
    return value * size / 160


def _draw_mascot(
    draw: ImageDraw.ImageDraw,
    size: int,
    *,
    bubble,
    face,
    eye,
    smile,
    star,
) -> None:
    s = size / 160

    def xy(x: float, y: float) -> tuple[float, float]:
        return (x * s, y * s)

    # Speech-bubble body from the prototype path, approximated with a rounded
    # rectangle plus the left-bottom tail.
    draw.rounded_rectangle(
        [_scale(size, 35), _scale(size, 24), _scale(size, 125), _scale(size, 117)],
        radius=_scale(size, 23),
        fill=bubble,
    )
    draw.polygon(
        [
            xy(83, 117),
            xy(59, 137),
            xy(64, 117),
        ],
        fill=bubble,
    )
    draw.rounded_rectangle(
        [_scale(size, 49), _scale(size, 49), _scale(size, 111), _scale(size, 92)],
        radius=_scale(size, 15),
        fill=face,
    )
    draw.ellipse(
        [_scale(size, 61.5), _scale(size, 63.5), _scale(size, 72.5), _scale(size, 74.5)],
        fill=eye,
    )
    draw.ellipse(
        [_scale(size, 87.5), _scale(size, 63.5), _scale(size, 98.5), _scale(size, 74.5)],
        fill=eye,
    )
    draw.arc(
        [_scale(size, 70), _scale(size, 78), _scale(size, 90), _scale(size, 90)],
        start=20,
        end=160,
        fill=smile,
        width=max(2, int(round(_scale(size, 4)))),
    )
    draw.polygon(
        [
            xy(121, 31),
            xy(125.5, 42.5),
            xy(137, 47),
            xy(125.5, 51.5),
            xy(121, 63),
            xy(116.5, 51.5),
            xy(105, 47),
            xy(116.5, 42.5),
        ],
        fill=star,
    )


def render_master(size: int = 1024, *, opaque: bool = True) -> Image.Image:
    image = Image.new("RGBA", (size, size), CREAM if opaque else (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    _draw_mascot(
        draw,
        size,
        bubble=TERRACOTTA,
        face=FACE,
        eye=INK,
        smile=TERRACOTTA,
        star=GOLD,
    )
    return image


def render_monochrome(size: int) -> Image.Image:
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    _draw_mascot(
        draw,
        size,
        bubble=WHITE,
        face=WHITE,
        eye=(0, 0, 0, 0),
        smile=(0, 0, 0, 0),
        star=WHITE,
    )
    # Punch eye holes after the face plate so themed icons keep a readable mask.
    punch = ImageDraw.Draw(image)
    punch.ellipse(
        [_scale(size, 61.5), _scale(size, 63.5), _scale(size, 72.5), _scale(size, 74.5)],
        fill=(0, 0, 0, 0),
    )
    punch.ellipse(
        [_scale(size, 87.5), _scale(size, 63.5), _scale(size, 98.5), _scale(size, 74.5)],
        fill=(0, 0, 0, 0),
    )
    return image


def fit_adaptive(image: Image.Image, canvas: int) -> Image.Image:
    bbox = image.getbbox()
    if bbox is None:
        raise SystemExit("adaptive icon has no visible pixels")
    cropped = image.crop(bbox)
    safe = int(round(canvas * SAFE_RATIO)) - 4
    cropped.thumbnail((safe, safe), Image.Resampling.LANCZOS)
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    x = (canvas - cropped.width) // 2
    y = (canvas - cropped.height) // 2
    out.paste(cropped, (x, y), cropped)
    return out


def save_png(image: Image.Image, path: Path, *, opaque: bool) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    out = image.convert("RGB") if opaque else image
    out.save(path, format="PNG")


def _assert_safe_zone(path: Path) -> None:
    image = Image.open(path)
    bbox = image.getchannel("A").getbbox()
    if bbox is None:
        raise SystemExit(f"{path} is empty")
    inset = image.size[0] * (1 - SAFE_RATIO) / 2
    left, top, right, bottom = bbox
    if left < inset - 0.5 or top < inset - 0.5:
        raise SystemExit(f"{path} overflows adaptive safe zone: {bbox}")
    if right > image.size[0] - inset + 0.5 or bottom > image.size[1] - inset + 0.5:
        raise SystemExit(f"{path} overflows adaptive safe zone: {bbox}")


def main() -> None:
    master = render_master(1024, opaque=True)
    save_png(master, ROOT / "assets/icon/app-icon-master-1024.png", opaque=True)

    android_legacy = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    res = ROOT / "android/app/src/main/res"
    for folder, size in android_legacy.items():
        save_png(
            render_master(size, opaque=True),
            res / folder / "ic_launcher.png",
            opaque=True,
        )

    foreground = fit_adaptive(render_master(1024, opaque=False), 432)
    monochrome = fit_adaptive(render_monochrome(1024), 432)
    save_png(foreground, res / "drawable/ic_launcher_foreground.png", opaque=False)
    save_png(monochrome, res / "drawable/ic_launcher_monochrome.png", opaque=False)
    _assert_safe_zone(res / "drawable/ic_launcher_foreground.png")
    _assert_safe_zone(res / "drawable/ic_launcher_monochrome.png")

    ios = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    ios_sizes = {
        "Icon-App-20x20@1x.png": 20,
        "Icon-App-20x20@2x.png": 40,
        "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29,
        "Icon-App-29x29@2x.png": 58,
        "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40,
        "Icon-App-40x40@2x.png": 80,
        "Icon-App-40x40@3x.png": 120,
        "Icon-App-60x60@2x.png": 120,
        "Icon-App-60x60@3x.png": 180,
        "Icon-App-76x76@1x.png": 76,
        "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167,
        "Icon-App-1024x1024@1x.png": 1024,
    }
    for name, size in ios_sizes.items():
        save_png(render_master(size, opaque=True), ios / name, opaque=True)

    preview = render_master(24, opaque=True)
    terracotta = 0
    for pixel in preview.getdata():
        if pixel[0] > 160 and pixel[1] < 140:
            terracotta += 1
    if terracotta < 8:
        raise SystemExit("24 px icon lost the terracotta silhouette")


if __name__ == "__main__":
    main()
