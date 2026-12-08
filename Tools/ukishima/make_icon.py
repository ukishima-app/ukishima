# Draws the Ukishima mark (a U with a bar inside, all lines equally thick) and writes the brand
# files: the Icon Composer layer (SVG), logo.png and AppIcon-Default.png.
# Aufruf: python3 Tools/ukishima/make_icon.py Resources/Brand
import sys
from PIL import Image, ImageDraw

brand = sys.argv[1]
S = 0.94     # mark size inside the 256 canvas, about 45 % of the icon height
CY = 160     # middle of the mark in its own coordinates (U top 86, bottom 234)

def tx(v): return 128 + (v - 128) * S
def ty(v): return 125 + (v - CY) * S   # a little above the middle looks centred

# The mark in its 256 canvas: a U whose stems and bowl are W thick, and a
# bar of the same thickness between the stems, flush with their tops.
W = 32
L, R, TOP, BOTTOM = 50, 206, 86, 234          # outer edges of the U
RO = 56                                       # outer radius of the bottom corners
RI = RO - W                                   # inner radius of the bottom corners
GAP = 20                                      # air between bar and stems
BAR = (L + W + GAP, TOP, R - W - GAP, TOP + W)

def svg():
    def x(v): return f"{tx(v):.2f}"
    def y(v): return f"{ty(v):.2f}"
    def r(v): return f"{v * S:.2f}"
    cap = W / 2
    u = (f'M{x(L)} {y(TOP + cap)}A{r(cap)} {r(cap)} 0 0 1 {x(L + W)} {y(TOP + cap)}'
         f'V{y(BOTTOM - W - RI)}A{r(RI)} {r(RI)} 0 0 0 {x(L + W + RI)} {y(BOTTOM - W)}'
         f'H{x(R - W - RI)}A{r(RI)} {r(RI)} 0 0 0 {x(R - W)} {y(BOTTOM - W - RI)}'
         f'V{y(TOP + cap)}A{r(cap)} {r(cap)} 0 0 1 {x(R)} {y(TOP + cap)}'
         f'V{y(BOTTOM - RO)}A{r(RO)} {r(RO)} 0 0 1 {x(R - RO)} {y(BOTTOM)}'
         f'H{x(L + RO)}A{r(RO)} {r(RO)} 0 0 1 {x(L)} {y(BOTTOM - RO)}Z')
    bar = (f'<rect x="{x(BAR[0])}" y="{y(BAR[1])}" width="{r(BAR[2] - BAR[0])}" '
           f'height="{r(W)}" rx="{r(cap)}"/>')
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="832" height="832" viewBox="0 0 256 256">'
            f'<title>Ukishima</title><g fill="#000000">{bar}<path d="{u}"/></g></svg>\n')

def mask(size, unit, ox, oy):
    """The mark as an anti-aliased mask; `unit` pixels per canvas unit."""
    k = 4
    big = Image.new("L", (size * k, size * k), 0)
    d = ImageDraw.Draw(big)
    def p(a, b): return ((ox + tx(a) * unit) * k, (oy + ty(b) * unit) * k)
    def box(x0, y0, x1, y1): return [*p(x0, y0), *p(x1, y1)]
    # The U: a solid shape first, then the inside cut out in one piece.
    px = S * unit * k
    bottom_only = (False, False, True, True)
    d.rounded_rectangle(box(L, TOP + W / 2, R, BOTTOM), radius=RO * px, fill=255, corners=bottom_only)
    d.ellipse(box(L, TOP, L + W, TOP + W), fill=255)
    d.ellipse(box(R - W, TOP, R, TOP + W), fill=255)
    d.rounded_rectangle(box(L + W, 0, R - W, BOTTOM - W), radius=RI * px, fill=0, corners=bottom_only)
    d.rounded_rectangle(box(*BAR), radius=W / 2 * S * unit * k, fill=255)
    return big.resize((size, size), Image.LANCZOS)

open(f"{brand}/AppIcon.icon/Assets/ukishima-brandmark.svg", "w").write(svg())

# logo.png: black mark on transparent, trimmed at build time.
m = mask(1024, 1024 / 256 / S * 0.8, 0, 0)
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
