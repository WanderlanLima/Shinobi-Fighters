import json,sys
from PIL import Image,ImageDraw
fid,anim,out=sys.argv[1:4]
base=f'assets/fighters/{fid}/'
d=json.load(open(base+'fighter.json'));a=d['anims'][anim]
pages=[Image.open(base+p) for p in d['pages']]
s=a['scale'];cw,ch=a['cell'];px,py=a['pivot']
tiles=[]
for h in a['move']['hits'][:3]:
    fr=a['frames'][h['f']]
    cell=Image.new('RGBA',(round(cw*s),round(ch*s)),(50,50,60,255))
    x,y,w,hh=fr['r'];cell.alpha_composite(pages[fr['p']].crop((x,y,x+w,y+hh)),tuple(fr['o']))
    dr=ImageDraw.Draw(cell);b=h['box']
    dr.rectangle([(px+b[0])*s,(py+b[1])*s,(px+b[2])*s,(py+b[3])*s],outline=(255,0,0,255),width=2)
    dr.ellipse([px*s-4,py*s-4,px*s+4,py*s+4],fill=(0,255,0,255))
    tiles.append(cell)
W=sum(t.width for t in tiles);H=max(t.height for t in tiles)
im=Image.new('RGB',(W,H));x=0
for t in tiles: im.paste(t,(x,0));x+=t.width
im.save(out)
