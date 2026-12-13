"""Generate iOS AppIcon set from assets/images/app_icon.png."""
from __future__ import annotations

from pathlib import Path

from PIL import Image

APP = Path(__file__).resolve().parents[1]
SRC = APP / "assets" / "images" / "app_icon.png"
OUT = APP / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"

# idiom, size pt, scale → filename suffix used by Flutter template
SIZES = [
    ("iphone", 20, 2),
    ("iphone", 20, 3),
    ("iphone", 29, 1),
    ("iphone", 29, 2),
    ("iphone", 29, 3),
    ("iphone", 40, 2),
    ("iphone", 40, 3),
    ("iphone", 60, 2),
    ("iphone", 60, 3),
    ("ipad", 20, 1),
    ("ipad", 20, 2),
    ("ipad", 29, 1),
    ("ipad", 29, 2),
    ("ipad", 40, 1),
    ("ipad", 40, 2),
    ("ipad", 76, 1),
    ("ipad", 76, 2),
    ("ipad", 83.5, 2),
    ("ios-marketing", 1024, 1),
]


def main() -> None:
    src = Image.open(SRC).convert("RGBA")
    # App Store marketing icon must be opaque RGB (no alpha).
    def save(path: Path, px: int, *, marketing: bool = False) -> None:
        im = src.resize((px, px), Image.Resampling.LANCZOS)
        if marketing:
            bg = Image.new("RGB", (px, px), (41, 38, 33))
            bg.paste(im, mask=im.split()[3] if im.mode == "RGBA" else None)
            bg.save(path, "PNG", optimize=True)
        else:
            im.save(path, "PNG", optimize=True)

    images = []
    for idiom, pt, scale in SIZES:
        px = int(round(pt * scale))
        if idiom == "ios-marketing":
            name = "Icon-App-1024x1024@1x.png"
        else:
            name = f"Icon-App-{pt}x{pt}@{scale}x.png"
        save(OUT / name, px, marketing=(idiom == "ios-marketing"))
        entry = {
            "size": f"{pt}x{pt}" if pt != 83.5 else "83.5x83.5",
            "idiom": idiom,
            "filename": name,
            "scale": f"{scale}x",
        }
        images.append(entry)
        print(name, px)

    import json

    contents = {"images": images, "info": {"version": 1, "author": "xcode"}}
    (OUT / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8")
    print("done", OUT)


if __name__ == "__main__":
    main()
