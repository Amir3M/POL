"""Generates application icons and AMiR VPN tray icons.

The tray uses the committed AMiR desktop tile and adds connection badges.
Use the tray-only command to update those assets without regenerating the
inherited launcher artwork:

    python app/tool/app_icons.py --tray-only

The original full icon generator draws four linked rings. Its outputs are:

- Android (android/app/src/main/res): an adaptive icon for Android 8+, a
  black background layer and the symbol as the foreground layer, 108 dp
  each, which the launcher crops to its own shape; and ic_launcher.png for
  older Android, the same tile, rounded. The status bar icon
  (res/drawable/ic_stat_logo.xml) is the symbol in white, by hand. The
  Android TV banner (res/drawable-xhdpi/banner.png, 320 x 180 px): the
  symbol and the name in white on the night theme's navy.
- macOS (macos/Runner/Assets.xcassets/AppIcon.appiconset): the black tile
  in Apple's grid, a rounded square of 824 in 1024 with room for its
  shadow, the symbol in its middle, in the sizes the icon set lists.
- Windows (windows/runner/resources/app_icon.ico): the tile, in every size
  Explorer and the taskbar use; the small sizes sharpened, since the
  taskbar shows 24 or 32 px.
- The core (core/internal/desktop): appicon.ico, the same for its
  executable (tools/winres).
- The web dashboard (core/internal/service/web/icon.png): the tile, for
  the page icon and the logo.
- The app's logo (assets/logo.png): the tile, beside its name.
- The tray icons: the AMiR tile, plain while off, with four amber frames
  while connecting, green while connected and red on an error. The core
  also uses blue while Windows uses the system proxy and softer shades
  while asleep. Each variant is saved as a Windows ICO and a desktop PNG.

The fox shield of the documentation is docs/images/logo.png, kept as is.

Run from app/ after changing the symbol or the colors (needs Pillow):

    python tool/app_icons.py
"""
from argparse import ArgumentParser
import os

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.join(HERE, '..')
CORE = os.path.join(APP, '..', 'core')
RES = os.path.join(APP, 'android', 'app', 'src', 'main', 'res')

# The symbol's height as a share of the 108 dp canvas. Launchers show about
# the middle 72 dp (67%), so 0.46 makes it about 70% of the tile.
ART = 0.46
BLACK = (0, 0, 0, 255)
DENSITY = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
WINDOWS_SIZES = [16, 20, 24, 32, 40, 48, 64, 128, 256]

ADAPTIVE = '''<?xml version="1.0" encoding="utf-8"?>
<!-- The launcher icon on Android 8+: the symbol over black;
     the launcher crops both layers to its own shape. Made by
     tool/app_icons.py. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
'''


# The symbol in a 24 grid: four rings (radius 2.8, 1.6 thick) at the left,
# top, bottom, and right, joined left-top, top-bottom, bottom-right.
NODES = [(7, 12), (12, 7), (12, 17), (17, 12)]
EDGES = [(0, 1), (1, 2), (2, 3)]
RING, STROKE = 2.8, 1.6
WHITE = (255, 255, 255, 255)


def symbol(size):
    """The inherited symbol on a transparent square, drawn at 4x."""
    k = 4
    s = size * k / 24
    img = Image.new('RGBA', (size * k, size * k), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for i, j in EDGES:
        d.line([(NODES[i][0] * s, NODES[i][1] * s), (NODES[j][0] * s, NODES[j][1] * s)],
               fill=WHITE, width=round(STROKE * s))
    hole = Image.new('L', img.size, 0)
    holes = ImageDraw.Draw(hole)
    r, w = RING * s, STROKE * s
    for x, y in NODES:
        x, y = x * s, y * s
        d.ellipse([x - r, y - r, x + r, y + r], fill=WHITE)
        holes.ellipse([x - r + w, y - r + w, x + r - w, y + r - w], fill=255)
    img.paste((0, 0, 0, 0), (0, 0), hole)
    return img.resize((size, size), Image.LANCZOS)


def tile_art():
    """The tile (512 px): a black rounded square of 412 px, the symbol 300
    px wide in its middle."""
    size, body = 512, 412
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    off = (size - body) // 2
    ImageDraw.Draw(out).rounded_rectangle([off, off, off + body - 1, off + body - 1], radius=round(body * 0.2), fill=BLACK)
    span = (NODES[3][0] + RING) - (NODES[0][0] - RING)
    art = symbol(round(300 * 24 / span))
    out.alpha_composite(art, ((size - art.width) // 2, (size - art.height) // 2))
    return out


def art_layer(art, size, share):
    """The art's visible part, its larger side share of size, centered."""
    art = art.crop(art.getchannel('A').getbbox())
    scale = size * share / max(art.size)
    w, h = max(1, round(art.width * scale)), max(1, round(art.height * scale))
    layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    layer.alpha_composite(art.resize((w, h), Image.LANCZOS), ((size - w) // 2, (size - h) // 2))
    return layer


def tile(glyph, size):
    """The visible middle of the adaptive icon, rounded."""
    canvas = round(size * 108 / 72)
    full = Image.new('RGBA', (canvas, canvas), BLACK)
    full.alpha_composite(art_layer(glyph, canvas, ART))
    cut = (canvas - size) // 2
    square = full.crop((cut, cut, cut + size, cut + size))
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=size // 5, fill=255)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(square, (0, 0), mask)
    return out


def android(glyph):
    for dpi, k in DENSITY.items():
        folder = os.path.join(RES, 'mipmap-' + dpi)
        os.makedirs(folder, exist_ok=True)
        px = round(108 * k)
        art_layer(glyph, px, ART).save(os.path.join(folder, 'ic_launcher_foreground.png'), optimize=True)
        Image.new('RGBA', (px, px), BLACK).save(os.path.join(folder, 'ic_launcher_background.png'), optimize=True)
        tile(glyph, round(48 * k)).save(os.path.join(folder, 'ic_launcher.png'), optimize=True)
    folder = os.path.join(RES, 'mipmap-anydpi-v26')
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, 'ic_launcher.xml'), 'w', newline='\n') as f:
        f.write(ADAPTIVE)


def tv_banner(glyph):
    """Android TV's banner, which its home screen shows in the apps row:
    the symbol and the name, 320 x 180 px (160 x 90 dp at xhdpi), on the
    app's dark navy (its night theme), which stands out from the TV's black
    home screen as the other apps' tiles do."""
    from PIL import ImageFont
    w, h = 320, 180
    top, bottom = (0x26, 0x30, 0x6B), (0x14, 0x1B, 0x3D)
    out = Image.new('RGBA', (w, h))
    for y in range(h):
        t = y / (h - 1)
        out.paste(tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,), (0, y, w, y + 1))
    symbol = art_layer(glyph, 96, 1.0)
    font = ImageFont.truetype(os.path.join(APP, 'assets', 'fonts', 'Vazirmatn-Bold.ttf'), 34)
    name = 'Arman VPN'
    draw = ImageDraw.Draw(out)
    left, top, right, bottom = draw.textbbox((0, 0), name, font=font)
    gap = 14
    x = (w - (symbol.width + gap + right - left)) // 2
    out.alpha_composite(symbol, (x, (h - symbol.height) // 2))
    draw.text((x + symbol.width + gap - left, (h - (bottom - top)) // 2 - top), name, font=font, fill=(255, 255, 255, 255))
    folder = os.path.join(RES, 'drawable-xhdpi')
    os.makedirs(folder, exist_ok=True)
    out.save(os.path.join(folder, 'banner.png'), optimize=True)


def crisp(art, size):
    """A small size: shrunk from the full art, then sharpened and given a
    little more contrast and color, which a few pixels otherwise lose."""
    image = art_layer(art, size, 1.0)
    alpha = image.getchannel('A')
    rgb = image.convert('RGB').filter(ImageFilter.UnsharpMask(radius=0.6 if size <= 24 else 0.8, percent=120, threshold=0))
    rgb = ImageEnhance.Color(ImageEnhance.Contrast(rgb).enhance(1.06)).enhance(1.10)
    out = rgb.convert('RGBA')
    out.putalpha(alpha)
    return out


def write_ico(path, art):
    # Each size drawn from the full art; up to 48 px sharpened.
    images = [crisp(art, n) if n <= 48 else art_layer(art, n, 1.0) for n in WINDOWS_SIZES]
    images[-1].save(path, format='ICO', sizes=[(n, n) for n in WINDOWS_SIZES], append_images=images[:-1])


MACOS_SIZES = [16, 32, 64, 128, 256, 512, 1024]


def macos_icon(glyph):
    """The 1024 px macOS icon: the black tile, 824 px with rounded corners,
    over a soft shadow, the symbol in its middle."""
    size, body = 1024, 824
    off = (size - body) // 2
    mask = Image.new('L', (body, body), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, body - 1, body - 1], radius=round(body * 0.225), fill=255)
    shadow = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 90), (off, off + 12), mask)
    out = shadow.filter(ImageFilter.GaussianBlur(14))
    face = Image.new('RGBA', (body, body), BLACK)
    face.alpha_composite(art_layer(glyph, body, ART * 108 / 72 * 0.9))
    out.paste(face, (off, off), mask)
    return out


def macos(glyph):
    folder = os.path.join(APP, 'macos', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
    big = macos_icon(glyph)
    for n in MACOS_SIZES:
        big.resize((n, n), Image.LANCZOS).save(os.path.join(folder, 'app_icon_%d.png' % n), optimize=True)


def app_logo(tile_art):
    art_layer(tile_art, 256, 1.0).save(os.path.join(APP, 'assets', 'logo.png'), optimize=True)


def windows(tile_art):
    write_ico(os.path.join(APP, 'windows', 'runner', 'resources', 'app_icon.ico'), tile_art)


def core(tile_art):
    desktop = os.path.join(CORE, 'internal', 'desktop')
    write_ico(os.path.join(desktop, 'appicon.ico'), tile_art)
    art_layer(tile_art, 192, 1.0).save(os.path.join(CORE, 'internal', 'service', 'web', 'icon.png'), optimize=True)


# The tray's state colors: green while connected, red on an error, and the
# core's own: blue while Windows' system proxy points at the proxy, faded
# while asleep.
DOT_GOOD, DOT_BAD = (63, 225, 176), (226, 40, 80)
DOT_SET = (96, 165, 250)
TRAY_SIZES = [16, 20, 24, 32, 48, 64]


def asleep(color):
    return tuple(round(c * 0.45 + g * 0.55) for c, g in zip(color, (150, 160, 158)))


BUSY_DOTS = [(138, 94, 35), (187, 126, 37), (239, 166, 45), (255, 209, 111)]


def tray_icon(tile, dot=None):
    image = tile.copy()
    if dot is not None:
        n = image.width
        x, y = n * 0.79, n * 0.78
        r = n * 0.094
        outline = r + n * 0.016
        draw = ImageDraw.Draw(image)
        draw.ellipse([x - outline, y - outline, x + outline, y + outline], fill=(3, 3, 3, 255))
        draw.ellipse([x - r, y - r, x + r, y + r], fill=(*dot, 255))
    return image


def save_ico(path, big):
    images = [big.resize((n, n), Image.Resampling.BOX) for n in TRAY_SIZES]
    images[-1].save(path, format='ICO', sizes=[(n, n) for n in TRAY_SIZES], append_images=images[:-1])


def tray():
    source = os.path.join(APP, 'linux', 'runner', 'resources', 'app_icon.png')
    with Image.open(source) as image:
        tile = image.convert('RGBA')
    app = {
        'off': None,
        'on': DOT_GOOD,
        'idle': asleep(DOT_GOOD),
        'error': DOT_BAD,
        **{'busy%d' % frame: dot for frame, dot in enumerate(BUSY_DOTS, 1)},
    }
    core = {
        'off': None,
        'running': DOT_GOOD,
        'running-asleep': asleep(DOT_GOOD),
        'set': DOT_SET,
        'set-asleep': asleep(DOT_SET),
        'waiting': BUSY_DOTS[0],
        'error': DOT_BAD,
    }
    for folder, states, size in (
        (os.path.join(APP, 'assets', 'tray'), app, 64),
        (os.path.join(CORE, 'internal', 'desktop', 'tray'), core, 32),
    ):
        os.makedirs(folder, exist_ok=True)
        for name, dot in states.items():
            big = tray_icon(tile, dot)
            save_ico(os.path.join(folder, name + '.ico'), big)
            big.resize((size, size), Image.Resampling.BOX).save(os.path.join(folder, name + '.png'), optimize=True)


def main():
    parser = ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--tray-only', action='store_true', help='regenerate the desktop tray assets only')
    if parser.parse_args().tray_only:
        tray()
        return
    square = tile_art()
    glyph = symbol(1024)
    android(glyph)
    tv_banner(glyph)
    macos(glyph)
    windows(square)
    core(square)
    app_logo(square)
    tray()


if __name__ == '__main__':
    main()
