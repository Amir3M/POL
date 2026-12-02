"""Regenerate derived AMiR VPN icons from the approved desktop resources.

Android, Flutter, Windows, Linux, and the web dashboard each keep their
checked-in logo resources. The Android themed launcher uses the same bridge
silhouette as its adaptive foreground. This tool derives the desktop tray variants, the
standalone executable icon, and the documentation logo from those resources.

Run with Pillow installed:

    python app/tool/app_icons.py
    python app/tool/app_icons.py --tray-only
"""

from argparse import ArgumentParser
from pathlib import Path
from shutil import copyfile

from PIL import Image, ImageDraw


APP = Path(__file__).resolve().parents[1]
ROOT = APP.parent
DESKTOP_TILE = APP / "linux/runner/resources/app_icon.png"
WINDOWS_ICON = APP / "windows/runner/resources/app_icon.ico"
CORE_DESKTOP = ROOT / "core/internal/desktop"

TRAY_SIZES = (16, 20, 24, 32, 48, 64)
CONNECTED = (63, 225, 176)
SYSTEM_PROXY = (96, 165, 250)
ERROR = (226, 40, 80)
CONNECTING = ((138, 94, 35), (187, 126, 37), (239, 166, 45), (255, 209, 111))


def asleep(color):
    return tuple(round(c * 0.45 + g * 0.55) for c, g in zip(color, (150, 160, 158)))


def tray_icon(tile, dot):
    image = tile.copy()
    if dot is not None:
        size = image.width
        x, y = size * 0.79, size * 0.78
        radius = size * 0.094
        outline = radius + size * 0.016
        draw = ImageDraw.Draw(image)
        draw.ellipse(
            (x - outline, y - outline, x + outline, y + outline),
            fill=(3, 3, 3, 255),
        )
        draw.ellipse(
            (x - radius, y - radius, x + radius, y + radius),
            fill=(*dot, 255),
        )
    return image


def save_ico(path, icon):
    sizes = [(size, size) for size in TRAY_SIZES]
    images = [icon.resize(size, Image.Resampling.BOX) for size in sizes]
    images[-1].save(path, format="ICO", sizes=sizes, append_images=images[:-1])


def write_tray_icons():
    with Image.open(DESKTOP_TILE) as image:
        tile = image.convert("RGBA")
    app = {
        "off": None,
        "on": CONNECTED,
        "idle": asleep(CONNECTED),
        "error": ERROR,
        **{f"busy{frame}": dot for frame, dot in enumerate(CONNECTING, 1)},
    }
    core = {
        "off": None,
        "running": CONNECTED,
        "running-asleep": asleep(CONNECTED),
        "set": SYSTEM_PROXY,
        "set-asleep": asleep(SYSTEM_PROXY),
        "waiting": CONNECTING[0],
        "error": ERROR,
    }
    for folder, states, size in (
        (APP / "assets/tray", app, 64),
        (CORE_DESKTOP / "tray", core, 32),
    ):
        folder.mkdir(parents=True, exist_ok=True)
        for name, dot in states.items():
            icon = tray_icon(tile, dot)
            save_ico(folder / f"{name}.ico", icon)
            icon.resize((size, size), Image.Resampling.BOX).save(
                folder / f"{name}.png", optimize=True
            )


def main():
    parser = ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--tray-only", action="store_true", help="update only the tray icons")
    args = parser.parse_args()
    write_tray_icons()
    if not args.tray_only:
        copyfile(WINDOWS_ICON, CORE_DESKTOP / "appicon.ico")
        copyfile(DESKTOP_TILE, ROOT / "docs/images/logo.png")


if __name__ == "__main__":
    main()
