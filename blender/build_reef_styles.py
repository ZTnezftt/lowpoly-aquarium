"""Paired reef and freshwater designs. Run in Blender, optionally with -- --low."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from aquatic_mesh import *

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version=0
ink,ivory,amber,mint,red=map(col,("111631","FFF8DC","FFB326","2CE1D8","F33815"))
# flank, dorsal, fin, depth, beam, anterior curvature, dorsal extension, caudal fork
forms={
    "angelfish":("E8E8D9","6493B0","FFAF31",.243,.062,.86,.29,.03),
    "bluetang":("235BEE","192159","FFDB15",.207,.091,.68,.054,.042),
    "clownfish":("FF7917","C53213","FF7413",.158,.100,.53,.065,-.021),
    "discus":("38CBCF","0E5E99","F47136",.315,.079,.50,.057,-.01),
    "koicarp":("FFF4D2","FFE6BA","FFB77A",.129,.108,.73,.069,.063),
    "neontetra":("B4EEF0","254760","89C6E4",.087,.047,.8,.046,.061),
    "yellowtang":("FFE622","F5970A","FFCD06",.22,.078,.85,.077,.052)
}
def fish(name,i):
    g=Model(name)
    side,back,fin,h,w,power,crest,fork=forms[name]
    side,back,fin=map(col,(side,back,fin))
    angel=name=='angelfish'
    discus=name=='discus'
    tiny=name=='neontetra'
    def size(u):
        swell=max(0,sin(pi*u))**power*(1.12-.38*u)
        return .459-.748*u,w*(.055+swell),h*(.04+swell)+.027*u**5,.054*h*cos(pi*u)
    def body(u,v):
        y,b,r,z=size(u)
        a=v*tau
        t=sin(a)
        c=mix(mix(ivory,side,ease((t+1)*3)),back,ease(t)*.78)
        if angel:
            d=abs(cos(4*pi*(u+.043*t)))
            c=mix(c,ink,ease((.42-d)*9))
            c=mix(c,amber,ease(t)*ease(1.15-2*u))
        elif name=='clownfish':
            d=min(abs(u-.255-.026*t),abs(u-.545+.067*cos(t*3)),abs(u-.894+.025*t))
            c=mix(c,ink,ease((.082-d)*103))
            c=mix(c,ivory,ease((.061-d)*100))
        elif name=='bluetang':
            curve=t-.61+.76*ease((u-.38)*2.2)
            c=mix(c,ink,ease((.22-abs(curve))*15)*ease(u*9))
            if u>.34: c=mix(c,ink,ease((.22-abs(t+.18-.48*(u-.48)))*12)*ease((u-.34)*11))
            c=mix(c,fin,ease((u-.83-abs(t)*.18)*12))
        elif name=='yellowtang':
            c=mix(c,ivory,.7*ease((u-.75)*8)*ease((.14-abs(t))*12))
            c=mix(c,amber,.13*(.5+.5*cos(107*u+2*t)))
        elif discus:
            d=sin(29*t+3*sin(u*19+t*4)+sin(u*34-t*6))
            c=mix(c,red,.86*ease((d-.18)*3))
            c=mix(c,ink,.32*ease((cos(42*u)-.65)*6))
        elif tiny:
            c=mix(c,red,ease((u-.36)*12)*ease(-t*10))
            c=mix(c,col("00EBFF"),ease((.24-abs(t-.12+.24*u))*15))
        else:
            d=sin(16*u+2*t)+.36*cos(9*t+31*u)+.13*sin(55*u-6*t)
            c=mix(c,red,ease((d-.18)*14)*ease((t+.69)*4))
        return (b*cos(a),y,z+r*t),c
    g.patterned_body(45 if not tiny else 32,30 if not tiny else 20,body)
    def tint(u,v):
        c=mix(fin,ivory,.24*(.5+.5*cos(26*pi*v)))
        if name=='clownfish': c=mix(c,ink,ease((u-.69)*10))
        if angel or discus: c=mix(mix(side,fin,u),ink,.26*(1+cos(8*pi*v)))
        return mix(c,ivory,.65*ease((u-.91)*12))
    def tail(u,v):
        t=2*v-1
        span=.099 if tiny else (.173 if angel else .14)
        return (.008*sin(pi*v)*u,-.254-u*(.267-fork*(1-t*t)-.019*t*t),-.006+t*(.021+span*u)),tint(u,v)
    g.grid('DetailFin',10,32,tail)
    for sign in (-1,1):
        def sail(u,v):
            f=.22+(.53 if tiny else .64)*v
            y,b,r,z=size(f)
            e=sin(v*pi)**.63
            if tiny or name=='koicarp': e*=ease((.88-v)*3)
            if angel: e*=.6+v
            length=crest*(.76 if sign<0 and not angel else 1.)
            sweep=.22 if angel else .065
            return (.009*u*sin(6*v),y-u*sweep*e,z+sign*(r*.90+e*u*(length+.13*r))),tint(u,v)
        g.grid('DetailFin',10,34,sail,sign<0)
        def wing(u,v):
            return (sign*w*(.80+u*.92),.216-u*(.17+.018*sin(pi*v)),-h*.17+u*(v-.68)*.122),tint(u,v)
        g.grid('DetailFin',7,18,wing,sign>0)
        if angel:
            g.grid('DetailFin',14,3,lambda u,v:((sign*(.025+.055*u),.204-u*.23+.014*v,-.13-u*.31),mix(amber,ivory,u)))
        y,b,r,z=size(.164)
        er=.029 if tiny else .039
        z+=r*.20
        for k,(dx,radius,color) in enumerate([(0,1.18,ink),(.2,1,red if discus else amber),(.48,.79,ink)]):
            g.ellipsoid((sign*(b+er*dx),y,z),(er*.46,er*radius,er*radius),color,n=6,m=14)
        g.ellipsoid((sign*(b+er*.91),y+.24*er,z+.34*er),(er*.12,er*.21,er*.21),ivory,n=4,m=8)
    g.ellipsoid((0,.458,.05*h),(.016,.004,.003),ink)
    g.export((0,(i%4-1.5)*1.28,1.2-i//4*1.15))
for i,name in enumerate(forms): fish(name,i)
if not LOW:
    bpy.ops.wm.save_as_mainfile(filepath=str(base/'modules'/'07_reef_styles.blend'),compress=True)
