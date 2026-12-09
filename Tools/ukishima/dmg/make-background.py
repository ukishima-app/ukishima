# Renders the DMG window background (660 x 420 pt, 1x and 2x).
# Run from the repo root: python3 Tools/ukishima/dmg/make-background.py Tools/ukishima/dmg/background@2x.png
import sys, math
from PIL import Image, ImageDraw, ImageFont, ImageFilter
S=2; W,H=660*S,420*S
ink=(54,80,127); soft=(112,124,152)
# warm paper with a soft light from the top
bg=Image.new("RGB",(W,H))
top=(251,249,244); bottom=(238,234,224)
px=bg.load()
for y in range(H):
    t=y/H; c=tuple(int(top[i]+(bottom[i]-top[i])*t) for i in range(3))
    for x in range(W): px[x,y]=c
# the floating island, faint, filling the lower part
art=Image.open(sys.argv[2] if len(sys.argv) > 2 else "Resources/Illustrations/splash.png").split()[-1]
aw=int(W*1.0); ah=int(art.height*aw/art.width); art=art.resize((aw,ah),Image.LANCZOS)
art=art.point(lambda a:int(a*0.20))
ox=(W-aw)//2; oy=H-ah+int(40*S)
bg.paste(Image.new("RGB",(aw,ah),ink),(ox,oy),art)
# soft clearings so the icons and their names read cleanly
mask=Image.new("L",(W,H),0); m=ImageDraw.Draw(mask)
for cx in (170,490):
    m.ellipse([(cx-105)*S,(210-95)*S,(cx+105)*S,(210+105)*S],fill=255)
m.rounded_rectangle([90*S,300*S,570*S,352*S],radius=26*S,fill=255)
mask=mask.filter(ImageFilter.GaussianBlur(28*S))
clear=Image.new("RGB",(W,H),(250,248,242))
bg=Image.composite(clear,bg,mask.point(lambda a:int(a*0.92)))
d=ImageDraw.Draw(bg)
F=lambda w,s:ImageFont.truetype(f"/usr/share/fonts/truetype/lato/Lato-{w}.ttf",s*S)
def center(y,text,font,fill):
    w=d.textlength(text,font=font); d.text(((W-w)/2,y*S),text,font=font,fill=fill)
center(30,"Ukishima",F("Bold",30),ink)
center(72,"Ziehe Ukishima in den Ordner Programme",F("Medium",14),ink)
center(92,"Drag Ukishima to Applications",F("Regular",12),soft)
pts=[]; x0,x1,y=262,398,210
for i in range(61):
    t=i/60; pts.append(((x0+(x1-x0)*t)*S,(y-14*math.sin(math.pi*t))*S))
d.line(pts,fill=ink,width=3*S,joint="curve")
tip=pts[-1]; ang=math.atan2(pts[-1][1]-pts[-4][1],pts[-1][0]-pts[-4][0])
for da in (2.6,-2.6):
    d.line([tip,(tip[0]+14*S*math.cos(ang+da),tip[1]+14*S*math.sin(ang+da))],fill=ink,width=3*S)
d.ellipse([pts[0][0]-1.5*S,pts[0][1]-1.5*S,pts[0][0]+1.5*S,pts[0][1]+1.5*S],fill=ink)
center(312,"Erster Start: Systemeinstellungen › Datenschutz & Sicherheit › Dennoch öffnen",F("Medium",12),ink)
center(330,"First launch: System Settings › Privacy & Security › Open Anyway",F("Regular",11),soft)
out=sys.argv[1]
bg.save(out,dpi=(144,144)); bg.resize((660,420),Image.LANCZOS).save(out.replace("@2x",""),dpi=(72,72))
