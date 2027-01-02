import io, sys, cairosvg
from PIL import Image, ImageDraw
import icons
from fontTools.pens.svgPathPen import SVGPathPen
def d_of(n):
    p=icons.merge(icons.ICONS[n]); pen=SVGPathPen(None, ntos=lambda v:("%.2f"%v).rstrip("0").rstrip(".") or "0"); p.draw(pen); return pen.getCommands()
if __name__=="__main__":
    ns=list(icons.ICONS); cols=12; cw,ch=150,160
    im=Image.new("RGB",(cols*cw,-(-len(ns)//cols)*ch),"#F0EFE9"); dr=ImageDraw.Draw(im)
    tot=0
    for i,n in enumerate(ns):
        d=d_of(n); tot+=len(d)
        for px,ox,oy in ((96,10,8),(28,115,40)):
            g=Image.open(io.BytesIO(cairosvg.svg2png(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 28"><path d="{d}"/></svg>'.encode(),output_width=px,output_height=px)))
            im.paste(g,(i%cols*cw+ox,i//cols*ch+oy),g)
        dr.text((i%cols*cw+10,i//cols*ch+112),n,fill="black",font_size=15)
    im.save("/tmp/sheet.png"); print(len(ns),tot)
