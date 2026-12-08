# Draws the Ukishima mark (U with a floating bar inside a ring) and writes
# the brand files: the Icon Composer layer (SVG), logo.png and AppIcon-Default.png.
# Aufruf: python3 Tools/ukishima/make_icon.py Resources/Brand
import sys
from PIL import Image, ImageDraw

brand = sys.argv[1]
S = 0.873  # mark size inside the 256 canvas, about 58 % of the icon

def T(v):  # scale a 256-unit coordinate around the centre
    return 128 + (v - 128) * S

def svg():
    def c(v): return f"{T(v):.2f}"
    def r(v): return f"{v * S:.2f}"
    ring = (f'M{c(128)} {c(22)}A{r(106)} {r(106)} 0 1 1 {c(128)} {c(234)}A{r(106)} {r(106)} 0 1 1 {c(128)} {c(22)}Z'
            f'M{c(128)} {c(34)}A{r(94)} {r(94)} 0 1 0 {c(128)} {c(222)}A{r(94)} {r(94)} 0 1 0 {c(128)} {c(34)}Z')
    u = (f'M{c(78)} {c(112)}A{r(14)} {r(14)} 0 0 1 {c(106)} {c(112)}V{c(146)}A{r(22)} {r(22)} 0 0 0 {c(150)} {c(146)}'
         f'V{c(112)}A{r(14)} {r(14)} 0 0 1 {c(178)} {c(112)}V{c(146)}A{r(50)} {r(50)} 0 0 1 {c(78)} {c(146)}Z')
    bar = f'<rect x="{c(106)}" y="{c(68)}" width="{r(44)}" height="{r(17)}" rx="{r(8.5)}"/>'
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="832" height="832" viewBox="0 0 256 256">'
            '<title>Ukishima</title><g fill="#000000" fill-rule="evenodd">'
            f'<path d="{ring}"/>{bar}<path d="{u}"/></g></svg>\n')

def mask(size, unit, ox, oy):
    """The mark as an anti-aliased mask; `unit` pixels per canvas unit."""
    k = 4
    big = Image.new("L", (size * k, size * k), 0)
    d = ImageDraw.Draw(big)
    def p(x, y): return ((ox + T(x) * unit) * k, (oy + T(y) * unit) * k)
    def box(x0, y0, x1, y1): return [*p(x0, y0), *p(x1, y1)]
    d.ellipse(box(22, 22, 234, 234), fill=255)
    d.ellipse(box(34, 34, 222, 222), fill=0)
    # The U: a solid shape first, then the inside cut out in one piece.
    d.ellipse(box(78, 96, 178, 196), fill=255)
    d.rectangle(box(78, 90, 178, 146), fill=0)
    d.rectangle(box(78, 112, 106, 146), fill=255)
    d.rectangle(box(150, 112, 178, 146), fill=255)
    d.ellipse(box(78, 98, 106, 126), fill=255)
    d.ellipse(box(150, 98, 178, 126), fill=255)
    d.ellipse(box(106, 124, 150, 168), fill=0)
    d.rectangle(box(106, 96, 150, 146), fill=0)
    d.rounded_rectangle(box(106, 68, 150, 85), radius=8.5 * S * unit * k, fill=255)
    return big.resize((size, size), Image.LANCZOS)

open(f"{brand}/AppIcon.icon/Assets/ukishima-brandmark.svg", "w").write(svg())

# logo.png: black mark on transparent, trimmed at build time.
m = mask(1024, 1024 / 256 / S * 0.92, 0, 0)
m = m.crop(m.getbbox())
logo = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
mark = Image.new("RGBA", m.size, (0, 0, 0, 255)); mark.putalpha(m)
logo.alpha_composite(mark, ((1024 - m.width) // 2, (1024 - m.height) // 2))
logo.save(f"{brand}/logo.png")

# AppIcon-Default.png: the red tile stays, the old mark gives way to the new one.
icon = Image.open(f"{brand}/AppIcon-Default.png").convert("RGBA")
top, bottom = icon.getpixel((512, 0)), icon.getpixel((512, 1023))
px = icon.load()
for y in range(1024):
    t = y / 1023
    row = tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    for x in range(1024):
        if px[x, y][3] == 255:
            px[x, y] = (*row, 255)
cream = Image.new("RGBA", (1024, 1024), (251, 247, 240, 255))
# Same size as the layer in the .icon: 832 points for the 256 canvas.
unit = 832 / 256
cream.putalpha(mask(1024, unit, 512 - 128 * unit, 512 - 128 * unit))
icon.alpha_composite(cream)
icon.save(f"{brand}/AppIcon-Default.png")
print("ok")
