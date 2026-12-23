"""Generate launcher assets from assets/branding/app_icon.png (requires Pillow).

Run from any directory: python3 tool/generate_app_icons.py
"""

import json
from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "android/app/src/main/res"
MASTER = Image.open(ROOT / "assets/branding/app_icon.png").convert("RGB")
IOS = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"


def generate():
    for density, size in {
        "mdpi": 48,
        "hdpi": 72,
        "xhdpi": 96,
        "xxhdpi": 144,
        "xxxhdpi": 192,
    }.items():
        MASTER.resize((size, size), Image.Resampling.LANCZOS).save(
            RES / f"mipmap-{density}/ic_launcher.png", optimize=True
        )

    # Keep the old resource consistent for tools referencing its original name.
    MASTER.resize((768, 768), Image.Resampling.LANCZOS).save(
        RES / "drawable-nodpi/hqwallet_launcher.jpg", quality=98, subsampling=0
    )

    # Adaptive icons use a 108dp layer, with 18dp overscan on each side.
    # Fit the master into the central 72dp area to keep the logo safely inside
    # launcher masks, including circles. The background is a separate resource.
    foreground = Image.new("RGBA", (432, 432))
    mask = MASTER.convert("L").point(
        lambda value: round(max(0, min(1, (value - 11) / 244)) * 255)
    )
    mask = mask.resize((288, 288), Image.Resampling.LANCZOS)
    logo = Image.new("RGBA", mask.size, "white")
    logo.putalpha(mask)
    foreground.paste(logo, (72, 72))
    foreground.save(RES / "drawable-nodpi/ic_launcher_foreground.png", optimize=True)

    for entry in json.loads((IOS / "Contents.json").read_text())["images"]:
        size = round(float(entry["size"].split("x")[0]) * float(entry["scale"][:-1]))
        MASTER.resize((size, size), Image.Resampling.LANCZOS).save(
            IOS / entry["filename"], optimize=True
        )


if __name__ == "__main__":
    generate()
