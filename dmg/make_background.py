"""Draws the disk image's window background (dmg/background.png and background@2x.png). Run with Pillow:
  ~/.cache/dmgbuild-venv/bin/python dmg/make_background.py
Layout (points): window 660x412 (a Finder tab bar can hide ~68 pt at the top of the window, so nothing below y=340 matters); icons centred at (180, 175) and (480, 175)."""
import os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
W, H = 660, 412
S = int(sys.argv[1]) if len(sys.argv) > 1 else 2
here = os.path.dirname(os.path.abspath(__file__))
GEORGIA = "/System/Library/Fonts/Supplemental/Georgia.ttf"
GEORGIA_B = "/System/Library/Fonts/Supplemental/Georgia Bold.ttf"
GEORGIA_I = "/System/Library/Fonts/Supplemental/Georgia Italic.ttf"
SANS = "/System/Library/Fonts/Helvetica.ttc"

def render(s):
    w, h = W * s, H * s
    im = Image.new("RGB", (w, h))
    px = im.load()
    top, bot = (11, 18, 32), (22, 36, 66)            # the site's navy
    for y in range(h):
        t = y / (h - 1)
        c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
        for x in range(w):
            px[x, y] = c
    # warm ember glow behind the arrow, a cool one behind the corner
    glow = Image.new("RGB", (w, h), (0, 0, 0))
    g = ImageDraw.Draw(glow)
    g.ellipse([w * .30, h * .30, w * .70, h * .78], fill=(70, 34, 8))
    g.ellipse([-w * .15, -h * .25, w * .35, h * .30], fill=(10, 40, 52))
    glow = glow.filter(ImageFilter.GaussianBlur(70 * s))
    im = Image.composite(im, im, Image.new("L", (w, h), 255))
    im = Image.blend(im, Image.eval(Image.merge("RGB", [Image.eval(a, lambda v: min(255, v)) for a in im.split()]), lambda v: v), 1)
    from PIL import ImageChops
    im = ImageChops.add(im, glow)
    d = ImageDraw.Draw(im)
    f = lambda p, n: ImageFont.truetype(p, int(n * s), index=0)
    ember, ember2, ink, mute = (255, 138, 61), (255, 196, 107), (232, 236, 244), (154, 168, 196)
    def center(text, y, font, fill):
        b = d.textbbox((0, 0), text, font=font)
        d.text(((w - (b[2] - b[0])) / 2 - b[0], y * s - b[1]), text, font=font, fill=fill)
    center("THE EMBER OF YSMEIR", 26, f(GEORGIA_B, 25), ember2)
    center("Drag the app onto the Applications folder", 64, f(GEORGIA_I, 15), mute)
    # arrow between the two icons (icons sit at x=180 and x=480, y=175)
    ax0, ax1, ay = 262 * s, 398 * s, 175 * s
    d.line([(ax0, ay), (ax1 - 6 * s, ay)], fill=ember, width=int(7 * s))
    d.polygon([(ax1 + 14 * s, ay), (ax1 - 14 * s, ay - 22 * s), (ax1 - 14 * s, ay + 22 * s)], fill=ember)
    for i in range(3):                                 # little embers trailing off the shaft
        x = ax0 + (14 + i * 20) * s
        d.ellipse([x, ay - 22 * s - i * 3 * s, x + 4 * s, ay - 18 * s - i * 3 * s], fill=ember2)
    # step captions under the icons
    lab = f(SANS, 13)
    for cx, text in ((180, "1.  This app"), (480, "2.  Drop it here")):
        b = d.textbbox((0, 0), text, font=lab)
        d.text((cx * s - (b[2] - b[0]) / 2 - b[0], 290 * s), text, font=lab, fill=ink)
    center("Then open The Ember of Ysmeir from your Applications folder or Launchpad.", 322, f(SANS, 12), mute)
    return im

render(1).save(os.path.join(here, "background.png"))
render(2).save(os.path.join(here, "background@2x.png"))
print("ok")
