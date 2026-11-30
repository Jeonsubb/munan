import sys, json
from PIL import Image, ImageDraw, ImageFont
venue, floor, plandir, out = sys.argv[1:5]
crop = [float(x) for x in sys.argv[5:9]] if len(sys.argv) > 8 else None
scale = float(sys.argv[9]) if len(sys.argv) > 9 else 1
j = json.load(open(venue)); fl = [f for f in j['floors'] if f['id'] == floor][0]
im = Image.open(f"{plandir}/{fl['planImage']}.png").convert('RGB'); W, Hh = im.size
if crop:
    x0, y0, x1, y1 = int(crop[0]*W), int(crop[1]*Hh), int(crop[2]*W), int(crop[3]*Hh)
else: x0, y0, x1, y1 = 0, 0, W, Hh
im = im.crop((x0, y0, x1, y1)); im = im.resize((int(im.width*scale), int(im.height*scale)), Image.LANCZOS)
d = ImageDraw.Draw(im); f = ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc', 13)
col = {'gate': (220,0,0), 'elevator': (0,140,0), 'stairs': (160,90,0), 'concourse': (0,0,230), 'seatZone': (200,0,200), 'restroom': (0,150,170)}
for p in j['places']:
    if p['floor'] != floor or not p['plan']: continue
    x = (p['plan']['x']*W - x0)*scale; y = (p['plan']['y']*Hh - y0)*scale
    c = col.get(p['kind'], (90,90,90)); r = 6
    d.ellipse([x-r, y-r, x+r, y+r], outline=c, width=3); d.line([x-10,y,x+10,y], fill=c); d.line([x,y-10,x,y+10], fill=c)
    d.text((x+8, y-14), p['id'], fill=c, font=f)
im.save(out); print(out, im.size)
