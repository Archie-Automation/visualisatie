"""Generate Archie OS app icons with iOS-style rounded corners."""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

SRC = Path(
    r"C:\Users\gebruiker\.grok\agent-host-daemon\projects\C-Users-gebruiker-KNX-app"
    r"\assets\Archie_app_logo-6a2d931f-df97-49c4-a075-8f87092f4a87.jpg"
)
APP = Path(__file__).resolve().parents[1]
ASSETS = APP / "assets" / "images"
ANDROID_RES = APP / "android" / "app" / "src" / "main" / "res"
WEB = APP / "web"


def ios_squircle_mask(size: int) -> Image.Image:
    # Modern iOS icon corner radius ≈ 22.37% of side length.
    r = size * 0.2237
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, size - 1, size - 1), radius=r, fill=255)
    return mask


def square_crop(img: Image.Image) -> Image.Image:
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    return img.crop((left, top, left + side, top + side))


def make_icon(src: Image.Image, size: int, rounded: bool) -> Image.Image:
    base = src.resize((size, size), Image.Resampling.LANCZOS)
    if not rounded:
        return base
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(base, (0, 0))
    out.putalpha(ios_squircle_mask(size))
    return out


def main() -> None:
    src = square_crop(Image.open(SRC).convert("RGBA"))

    master = make_icon(src, 1024, True)
    ASSETS.mkdir(parents=True, exist_ok=True)
    master.save(ASSETS / "app_icon.png", optimize=True)
    master.save(ASSETS / "logo.png", optimize=True)
    print("assets/images: app_icon.png, logo.png")

    # Adaptive foreground: full-bleed square (launcher applies its own mask).
    fg = make_icon(src, 432, False)
    (ANDROID_RES / "drawable").mkdir(parents=True, exist_ok=True)
    fg.save(ANDROID_RES / "drawable" / "ic_launcher_foreground.png", optimize=True)
    print("drawable/ic_launcher_foreground.png")

    sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, px in sizes.items():
        path = ANDROID_RES / folder / "ic_launcher.png"
        path.parent.mkdir(parents=True, exist_ok=True)
        make_icon(src, px, True).save(path, optimize=True)
        print(f"{folder}/ic_launcher.png ({px})")

    if WEB.exists():
        make_icon(src, 192, True).save(WEB / "favicon.png", optimize=True)
        print("web/favicon.png")

    # Match adaptive background to logo charcoal.
    colors = ANDROID_RES / "values" / "colors.xml"
    if colors.exists():
        text = colors.read_text(encoding="utf-8")
        text = text.replace(
            "#312C28",
            "#141414",
        )
        # Also replace common previous values if present.
        colors.write_text(text, encoding="utf-8")
        print("ic_launcher_background -> #141414")

    print("done")


if __name__ == "__main__":
    main()
