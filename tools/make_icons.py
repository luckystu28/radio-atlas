
import re, os, subprocess, shutil
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGO = ROOT + "/assets/logo"
RES = ROOT + "/android/app/src/main/res"
src = open(LOGO + "/radio_atlas_logo.svg").read()

defs = re.search(r"<defs>.*?</defs>", src, re.S).group(0)
body = src[src.index("</defs>") + len("</defs>"): src.rindex("</svg>")]
# body has outer <g clip-path="url(#round)"> ... </g>
inner = body.strip()
assert inner.startswith('<g clip-path="url(#round)">')
inner = inner[len('<g clip-path="url(#round)">'):].rstrip()
assert inner.endswith("</g>")
inner = inner[:-4]

bg_part = re.search(r'<rect width="1024".*?stroke-opacity="0.10" stroke-width="6">.*?</g>', inner, re.S).group(0)
mark = inner[inner.index(bg_part) + len(bg_part):]

def svg(content, extra_defs=""):
    d = defs.replace("</defs>", extra_defs + "</defs>")
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{d}{content}</svg>'

# Adaptive foreground: mark scaled into the 66dp safe zone of the 108dp canvas.
S = 0.70
fg = f'<g transform="translate(512 512) scale({S}) translate(-512 -540)">{mark}</g>'
open(LOGO + "/ic_foreground.svg", "w").write(svg(fg))

# Adaptive background: full-bleed gradient + glow + graticule.
open(LOGO + "/ic_background.svg", "w").write(svg(bg_part))

# Monochrome (themed icon): single-colour silhouette of the mark.
mono_mark = mark
mono_mark = mono_mark.replace('fill="url(#pin)"', 'fill="#FFFFFF"')
mono_mark = mono_mark.replace('stroke="url(#wave)"', 'stroke="#FFFFFF"')
mono_mark = mono_mark.replace('stroke="url(#ground)"', 'stroke="#FFFFFF"')
mono_mark = re.sub(r'stroke-opacity="[0-9.]+"', '', mono_mark)
mono_mark = mono_mark.replace('<circle cx="512" cy="496" r="62" fill="#0B1330"/>', '<circle cx="512" cy="496" r="62" fill="#000000"/>')
mono_mark = mono_mark.replace('<circle cx="512" cy="496" r="26" fill="#E9FFFB"/>', '<circle cx="512" cy="496" r="26" fill="#FFFFFF"/>')
mono = f'<g transform="translate(512 512) scale({S}) translate(-512 -540)">{mono_mark}</g>'
open(LOGO + "/ic_monochrome.svg", "w").write(svg(mono))

# Round legacy icon.
round_svg = svg(f'<g clip-path="url(#circle)">{bg_part}<g transform="translate(512 512) scale(0.86) translate(-512 -540)">{mark}</g></g>',
                '<clipPath id="circle"><circle cx="512" cy="512" r="512"/></clipPath>')
open(LOGO + "/ic_round.svg", "w").write(round_svg)

def render(svg_path, size, out):
    # Chrome draws an SVG at its intrinsic pixel size, so render at 1024 and downscale.
    if size != 1024:
        big = "/tmp/render_big_src.png"
        render(svg_path, 1024, big)
        Image.open(big).convert("RGBA").resize((size, size), Image.LANCZOS).save(out, optimize=True)
        return
    tmp = f"/tmp/render_{size}.png"
    subprocess.run(["google-chrome", "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
                    "--default-background-color=00000000", f"--window-size={size},{size}",
                    f"--screenshot={tmp}", "file://" + svg_path], capture_output=True)
    im = Image.open(tmp).convert("RGBA")
    assert im.size == (size, size), im.size
    im.save(out, optimize=True)

dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
os.makedirs("/tmp/logo_big", exist_ok=True)
render(LOGO + "/radio_atlas_logo.svg", 1024, LOGO + "/radio_atlas_logo_1024.png")
render(LOGO + "/ic_foreground.svg", 432, "/tmp/logo_big/fg.png")
render(LOGO + "/ic_background.svg", 432, "/tmp/logo_big/bg.png")
render(LOGO + "/ic_monochrome.svg", 432, "/tmp/logo_big/mono.png")
render(LOGO + "/ic_round.svg", 768, "/tmp/logo_big/round.png")
render(LOGO + "/radio_atlas_logo.svg", 768, "/tmp/logo_big/legacy.png")

for d, k in dens.items():
    folder = f"{RES}/mipmap-{d}"
    os.makedirs(folder, exist_ok=True)
    Image.open("/tmp/logo_big/legacy.png").resize((int(48*k), int(48*k)), Image.LANCZOS).save(f"{folder}/ic_launcher.png", optimize=True)
    Image.open("/tmp/logo_big/round.png").resize((int(48*k), int(48*k)), Image.LANCZOS).save(f"{folder}/ic_launcher_round.png", optimize=True)
    for name in ["fg", "bg", "mono"]:
        Image.open(f"/tmp/logo_big/{name}.png").resize((int(108*k), int(108*k)), Image.LANCZOS).save(f"{folder}/ic_launcher_{name}.png", optimize=True)
    # Splash logo
    dd = {"mdpi": "drawable-mdpi", "hdpi": "drawable-hdpi", "xhdpi": "drawable-xhdpi", "xxhdpi": "drawable-xxhdpi", "xxxhdpi": "drawable-xxxhdpi"}[d]
    os.makedirs(f"{RES}/{dd}", exist_ok=True)
    Image.open(LOGO + "/radio_atlas_logo_1024.png").resize((int(112*k), int(112*k)), Image.LANCZOS).save(f"{RES}/{dd}/splash_logo.png", optimize=True)

os.makedirs(RES + "/mipmap-anydpi-v26", exist_ok=True)
adaptive = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_bg" />
    <foreground android:drawable="@mipmap/ic_launcher_fg" />
    <monochrome android:drawable="@mipmap/ic_launcher_mono" />
</adaptive-icon>
'''
open(RES + "/mipmap-anydpi-v26/ic_launcher.xml", "w").write(adaptive)
open(RES + "/mipmap-anydpi-v26/ic_launcher_round.xml", "w").write(adaptive)

# In-app logo asset (small enough, crisp on high-density screens).
Image.open(LOGO + "/radio_atlas_logo_1024.png").resize((384, 384), Image.LANCZOS).save(LOGO + "/radio_atlas_logo.png", optimize=True)
print("done")
