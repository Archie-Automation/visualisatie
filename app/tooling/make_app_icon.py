"""Generate Archie OS app icons with iOS-style rounded corners.

Adaptive + legacy icons: logo scaled into the safe zone (not full-bleed),
anders oogt het alsof er is ingezoomd / de masker knipt de mark af.
"""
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

# Android adaptive safe zone ≈ 66% van het canvas. Bron-JPG vult zelf al
# het vierkant, dus schaal lager dan 66% voor ademruimte onder de masker.
LOGO_SCALE = 0.58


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


def sample_bg(src: Image.Image) -> tuple[int, int, int, int]:
    """Hoekkleur van de bron, zodat inset geen zichtbaar ‘binnenkader’ geeft."""
    pix = src.load()
    w, h = src.size
    samples = [
        pix[2, 2],
        pix[w - 3, 2],
        pix[2, h - 3],
        pix[w - 3, h - 3],
        pix[w // 2, 2],
        pix[2, h // 2],
    ]
    rs = sorted(p[0] for p in samples)
    gs = sorted(p[1] for p in samples)
    bs = sorted(p[2] for p in samples)
    m = len(samples) // 2
    a = samples[0][3] if len(samples[0]) > 3 else 255
    return (rs[m], gs[m], bs[m], a)


def fit_logo(src: Image.Image, size: int) -> Image.Image:
    """Logo centered, scaled to LOGO_SCALE; canvas = bron-achtergrond."""
    bg = sample_bg(src)
    canvas = Image.new("RGBA", (size, size), bg)
    logo_side = max(1, int(round(size * LOGO_SCALE)))
    logo = src.resize((logo_side, logo_side), Image.Resampling.LANCZOS)
    ox = (size - logo_side) // 2
    oy = (size - logo_side) // 2
    canvas.paste(logo, (ox, oy))
    return canvas


def make_icon(src: Image.Image, size: int, rounded: bool) -> Image.Image:
    base = fit_logo(src, size)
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

    # Adaptive foreground: padded square (launcher mask); not full-bleed.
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
        # Web PWA-icons (A + "Home") en splash-logo.png (A + "Archie OS")
        # zijn aparte assets — niet overschrijven vanuit deze launcher-pipeline.
        print("skip web/icons (Home PWA + Archie OS splash zijn handmatig)")

    # Adaptive background = bronhoek (hex), zodat er geen rand zichtbaar is.
    bg = sample_bg(src)
    hex_bg = f"#{bg[0]:02x}{bg[1]:02x}{bg[2]:02x}"
    colors = ANDROID_RES / "values" / "colors.xml"
    if colors.exists():
        import re

        text = colors.read_text(encoding="utf-8")
        hex_plain = hex_bg.lstrip("#")
        text = re.sub(
            r'(name="ic_launcher_background">)#?[0-9A-Fa-f]{6}',
            lambda m: f"{m.group(1)}#{hex_plain}",
            text,
        )
        text = re.sub(
            r'(name="launch_background">)#?[0-9A-Fa-f]{6}',
            lambda m: f"{m.group(1)}#{hex_plain}",
            text,
        )
        colors.write_text(text, encoding="utf-8")
        print(f"launcher backgrounds -> {hex_bg}")

    print("done")


if __name__ == "__main__":
    main()
