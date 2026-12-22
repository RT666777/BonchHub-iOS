"""Draw the animated README cover and the social preview source as SVG.

Needs fonttools, brotli, uharfbuzz and Pillow, plus the unpacked npm package
@fontsource-variable/inter:

    python3 Scripts/make_cover.py path/to/package/files OUTPUT_DIR

Text is converted to outlines, so the SVG loads no fonts.
"""
import base64,io,sys
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
import uharfbuzz as hb
from PIL import Image
if len(sys.argv)!=3: sys.exit(__doc__)
FD=Path(sys.argv[1]); OUT=Path(sys.argv[2]); OUT.mkdir(parents=True,exist_ok=True)
IC=Path(__file__).resolve().parents[1]/'BonchHub/bonchhub.icon/Assets'
W,H=1280,560
fonts={}
def font(script,wght):
    k=(script,wght)
    if k not in fonts:
        f=instantiateVariableFont(TTFont(FD/f'inter-{script}-opsz-normal.woff2'),{'wght':wght,'opsz':28}); f.flavor=None
        b=io.BytesIO(); f.save(b)
        fonts[k]=(f,f.getGlyphSet(),f.getGlyphOrder(),hb.Font(hb.Face(b.getvalue())))
    return fonts[k]
class Doc:
    def __init__(s,dark):
        s.dark=dark; s.defs={}; s.css=[]; s.kf=[]; s.body=[]; s.n=0
    def shape(s,t,w):
        runs=[]
        for ch in t:
            sc='cyrillic' if '\u0400'<=ch<='\u04ff' else 'latin'
            if runs and runs[-1][0]==sc: runs[-1][1]+=ch
            else: runs.append([sc,ch])
        x=0; out=[]
        for sc,r in runs:
            f,gs,order,hf=font(sc,w); b=hb.Buffer(); b.add_str(r); b.guess_segment_properties()
            hb.shape(hf,b,{'kern':True,'tnum':':' in t,'calt':False})
            for i,p in zip(b.glyph_infos,b.glyph_positions):
                g=order[i.codepoint]; id=f'{sc[0]}{w}{i.codepoint}'
                if id not in s.defs:
                    pen=SVGPathPen(gs,lambda v:str(round(v))); gs[g].draw(pen); s.defs[id]=pen.getCommands()
                if s.defs[id]: out.append((id,x+p.x_offset))
                x+=p.x_advance
        return out,x
    def width(s,t,size,w): return s.shape(t,w)[1]*size/2048
    def text(s,t,x,y,size,w,fill,anchor='start',cls=''):
        g,adv=s.shape(t,w); k=size/2048
        if anchor=='end': x-=adv*k
        if anchor=='middle': x-=adv*k/2
        c=f' class="{cls}"' if cls else ''
        return f'<g{c} fill="{fill}"><g transform="translate({x:.1f} {y:.1f}) scale({k:.5f} {-k:.5f})">'+''.join(f'<use href="#{i}" x="{round(a)}"/>' for i,a in g)+'</g></g>'
    def anim(s,keys,static):
        """keys: [(sec, css, timing)]"""
        s.n+=1; c=f'a{s.n}'
        s.css.append(f'.{c}{{{static}}}')
        s.kf.append((c,keys)); return c
    def out(s,name,animated=True,height=H,radius=36):
        head=''.join(s.css)
        k=''.join('@keyframes k%s{%s}'%(c,''.join(f'{t/T*100:.3f}%{{{css}{";animation-timing-function:"+tm if tm else ""}}}' for t,css,tm in keys)) for c,keys in s.kf)
        run=''.join(f'.{c}{{animation:k{c} {T}s linear infinite}}' for c,_ in s.kf)
        run='@media (prefers-reduced-motion:no-preference){'+run+'}' if animated else ''
        if not animated: k=''
        top=(height-H)/2; clip=f'<clipPath id="fr"><rect y="{-top}" width="{W}" height="{height}" rx="{radius}"/></clipPath>'
        d=''.join(f'<path id="{i}" d="{p}"/>' for i,p in s.defs.items() if p)
        svg=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 {-top} {W} {height}" width="{W}" height="{height}" role="img" aria-label="Bonch Hub: расписание учебного дня"><style>{head}{k}{run}</style><defs>{d}{clip}{"".join(s.extra)}</defs>{"".join(s.body)}</svg>'
        (OUT/name).write_text(svg)
T=20
KEY=[(0,535),(1,540),(5.5,635),(6.3,645),(10.8,740),(12,780),(16.5,875),(19,875)]
BACK=19.7
NOW=680
L=[dict(n='1',a=540,b=635,s='Сетевые технологии',t='Кузнецова М.С.',r='В-118',k='Лекция',c=('#0088FF','#0091FF')),
   dict(n='2',a=645,b=740,s='Swift Concurrency',t='Петров П.П.',r='А-315',k='Лабораторная',c=('#FF383C','#FF4245')),
   dict(n='3',a=780,b=875,s='Разработка под iOS',t='Иванов И.И.',r='А-201',k='Практика',c=('#34C759','#30D158'))]
hm=lambda m:f'{m//60:02d}:{m%60:02d}'
def left(m): h,q=divmod(m,60); return f'{q} мин' if not h else (f'{h} ч' if not q else f'{h} ч {q} мин')
def sec(m):
    for (t0,a),(t1,b) in zip(KEY,KEY[1:]):
        if a<=m<=b and b>a: return t0+(m-a)/(b-a)*(t1-t0)
def pal(d):
    return dict(bg='#000000',panel='#1C1C1E',ink='#FFFFFF',sub='#98989F',line='#38383A',blue='#0091FF') if d else dict(bg='#F2F2F7',panel='#FFFFFF',ink='#000000',sub='#7C7C82',line='#D8D8DD',blue='#0088FF')
def crop(name,color=None):
    im=Image.open(IC/name).convert('RGBA'); im=im.crop(im.getchannel('A').getbbox()); im=im.resize((im.width*3//4,im.height*3//4),Image.LANCZOS)
    if color:
        s=Image.new('RGBA',im.size,color+(0,)); s.putalpha(im.getchannel('A')); im=s
    b=io.BytesIO(); im.quantize(32,method=Image.Quantize.FASTOCTREE).save(b,'PNG',optimize=True)
    return 'data:image/png;base64,'+base64.b64encode(b.getvalue()).decode()
def logo(D,x,y,w):
    # proportions come from the icon: Bonch 834x118, badge 653x190, hub 500x115
    k=w/834; c=(255,255,255) if D.dark else (0,0,0); h=118*k; bw,bh=653*k*.78,190*k*.78
    bx=x; by=y+h+22*k*2
    return (f'<image href="{crop("bonch.png",c)}" x="{x}" y="{y}" width="{w}" height="{h:.1f}"/>'
      f'<rect x="{bx}" y="{by:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="{bh*.22:.1f}" fill="#FF9500"/>'
      f'<image href="{crop("hub_text.png",(0,0,0))}" x="{bx+(bw-500*k*.78)/2:.1f}" y="{by+(bh-115*k*.78)/2:.1f}" width="{500*k*.78:.1f}" height="{115*k*.78:.1f}"/>'), by+bh
def clock(D,x,y,size,color,anchor):
    LH=size*1.25; mins=list(range(535,876,5)); rows=''.join(D.text(hm(m),x,y+i*LH,size,700,color,anchor) for i,m in enumerate(mins))
    ty=lambda m:f'transform:translateY({-(m-535)/5*LH:.1f}px)'
    ks=[]
    for (t0,a),(t1,b) in zip(KEY,KEY[1:]): ks.append((t0,ty(a),f'steps({(b-a)//5},end)' if b>a else 'linear'))
    ks+=[(19,ty(875),'ease-in-out'),(BACK,ty(535),'linear'),(T,ty(535),'')]
    c=D.anim(ks,ty(NOW)); w=size*3.1; x0={'start':x-4,'end':x-w}[anchor]
    D.extra.append(f'<clipPath id="ck"><rect x="{x0:.0f}" y="{y-size*.95:.0f}" width="{w+8:.0f}" height="{size*1.2:.0f}"/></clipPath>')
    return f'<g clip-path="url(#ck)"><g class="{c}">{rows}</g></g>'
def show(D,t0,t1,static):
    ks=[(0,f'opacity:{int(t0<=0)}','')]
    if t0>0: ks+=[(t0,'opacity:0',''),(t0+.2,'opacity:1','')]
    ks+=[(t1-.01,'opacity:1',''),(t1+.2,'opacity:0','')]
    if t0<=0: ks+=[(BACK-.2,'opacity:0',''),(BACK,'opacity:1',''),(T,'opacity:1','')]
    else: ks+=[(T,'opacity:0','')]
    return D.anim(ks,f'opacity:{static}')
def dim(D,l):
    e=sec(l['b']); return D.anim([(0,'opacity:1',''),(e,'opacity:1',''),(e+.35,'opacity:.5',''),(19,'opacity:.5',''),(BACK,'opacity:1',''),(T,'opacity:1','')],f'opacity:{.5 if l["b"]<=NOW else 1}')
def fill(D,l,axis):
    a,b=sec(l['a']),sec(l['b']); f=min(max((NOW-l['a'])/95,0),1); z=lambda v:f'transform:scale{axis}({v:.3f})'
    return D.anim([(0,z(0),''),(a,z(0),''),(b,z(1),''),(19,z(1),'ease-in-out'),(BACK,z(0),''),(T,z(0),'')],z(f)+';transform-box:fill-box;transform-origin:0 0')
def status(D,i,l,x,y,size,P):
    col=l['c'][D.dark]; a,b=sec(l['a']),sec(l['b']); prev=0 if i==0 else sec(L[i-1]['b']); o=''
    o+=D.text('Следующая пара',x,y,size,700,P['blue'],cls=show(D,prev,a-.2,int(i>0 and L[i-1]['b']<=NOW<l['a'])))
    on=int(l['a']<=NOW<l['b']); lab='Осталось '; lw=D.width(lab,size,700); LH=size*1.6
    rows=''.join(D.text(left(95-5*j),x+lw,y+j*LH,size,700,col) for j in range(19))
    ty=lambda j:f'transform:translateY({-j*LH:.1f}px)'
    st=D.anim([(0,ty(0),''),(a,ty(0),'steps(19,end)'),(b,ty(19),'step-end'),(BACK,ty(0),''),(T,ty(0),'')],ty((NOW-l['a'])//5 if on else 0))
    D.extra.append(f'<clipPath id="s{i}"><rect x="{x-2:.0f}" y="{y-size*1.05:.0f}" width="260" height="{size*1.4:.0f}"/></clipPath>')
    o+=f'<g class="{show(D,a,b-.2,on)}" clip-path="url(#s{i})">{D.text(lab,x,y,size,700,col)}<g class="{st}">{rows}</g></g>'
    g='#30D158' if D.dark else '#1F9D45'
    done=show(D,b,19,int(l['b']<=NOW)); r=size*.42
    o+=f'<g class="{done}"><circle cx="{x+r:.1f}" cy="{y-size*.36:.1f}" r="{r:.1f}" fill="{g}"/><path d="M{x+r*.55:.1f} {y-size*.36:.1f}l{r*.32:.1f} {r*.34:.1f} {r*.6:.1f} {-r*.68:.1f}" fill="none" stroke="{P["panel"]}" stroke-width="{size*.1:.1f}" stroke-linecap="round" stroke-linejoin="round"/>{D.text("Отмечено",x+r*2+size*.35,y,size,700,g)}</g>'
    return o
def pill(D,l,xr,y,size):
    c=l['c'][D.dark]; w=D.width(l['k'],size,600); p=size*.6
    ink=c if D.dark else {'Лекция':'#0068C9','Лабораторная':'#D01E24','Практика':'#1B8A3C'}[l['k']]
    return f'<rect x="{xr-w-2*p:.1f}" y="{y-size*1.25:.1f}" width="{w+2*p:.1f}" height="{size*1.8:.1f}" rx="{size*.45:.1f}" fill="{c}" fill-opacity=".18"/>'+D.text(l['k'],xr-w-p,y,size,600,ink)
def base(D,P):
    D.extra=[]
def listv(dark):
    D=Doc(dark); P=pal(dark); base(D,P); o=f'<g clip-path="url(#fr)"><rect y="-100" width="{W}" height="{H+200}" fill="{P["bg"]}"/>'
    lg,yb=logo(D,64,72,400); o+=lg
    o+=D.text('Весь Бонч',64,yb+66,40,600,P['ink'])+D.text('в одном приложении',64,yb+114,40,600,P['ink'])
    o+=clock(D,60,488,104,P['ink'],'start')
    px,pw=560,W-560; o+=f'<path d="M{px} -100H{W}V{H+100}H{px}z" fill="{P["panel"]}"/>'
    ch=168; y0=28
    for i,l in enumerate(L):
        y=y0+i*ch; c=l['c'][dark]; x=px+24; cw=pw-48; h=ch-12
        on=show(D,sec(l['a']),sec(l['b']),int(l['a']<=NOW<l['b']))
        o+=f'<rect class="{on}" x="{x}" y="{y}" width="{cw}" height="{h}" rx="22"/>'.replace('/>',f' fill="{c}" fill-opacity=".12"/>')
        o+=f'<g class="{dim(D,l)}">'
        cx=x+62
        o+=f'<circle cx="{cx}" cy="{y+30}" r="17" fill="{c}"/>'+D.text(l['n'],cx,y+36.5,18,700,'#FFFFFF','middle')
        o+=D.text(hm(l['a']),cx,y+78,27,700,P['ink'],'middle')+f'<rect x="{cx-3}" y="{y+88}" width="6" height="30" fill="{c}" fill-opacity=".25"/><rect class="{fill(D,l,"Y")}" x="{cx-3}" y="{y+88}" width="6" height="30" fill="{c}"/>'+D.text(hm(l['b']),cx,y+141,20,500,P['sub'],'middle')
        tx=x+136
        o+=status(D,i,l,tx,y+38,20,P)
        o+=D.text(l['s'],tx,y+76,33,700,P['ink'])+D.text(l['t'],tx,y+107,22,500,P['sub'])+D.text(l['r'],tx,y+137,22,500,P['sub'])
        o+=pill(D,l,x+cw-18,y+134,19)+'</g>'
        if i<2: o+=f'<rect x="{tx}" y="{y+h+5}" width="{cw-136}" height="1.5" fill="{P["line"]}"/>'
    D.body=[o+'</g>']; return D
listv(False).out('cover-light.svg'); listv(True).out('cover-dark.svg')
listv(False).out('social-preview.svg',animated=False,height=640,radius=0)
