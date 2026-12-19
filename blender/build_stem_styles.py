"""Rooted stems, spiral blades and branching coral, with matching sample levels."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from aquatic_mesh import *
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version=0

def tube(g,a,b,r,q,dark,light):
    axis=(b-a).normalized()
    x=axis.orthogonal().normalized()
    y=axis.cross(x)
    def ring(u,v):
        off=x*cos(v*tau)+y*sin(v*tau)
        return a.lerp(b,u)+off*(r+(q-r)*u),mix(dark,light,u)
    g.grid("BotanicalStem",4,9,ring,True)
def leaf(g,base,angle,length,width,rise,shade,tip,twist=0):
    def sheet(u,v):
        a=angle+twist*u
        axis=Vector((cos(a),sin(a),0))
        side=Vector((-sin(a),cos(a),0))
        t=2*v-1
        span=width*(.015+sin(pi*u)**.74)
        p=base+axis*(length*u+.38*span*t*t)+side*span*t
        p.z+=rise*u+.29*length*sin(pi*u)+.2*span*abs(t)
        c=mix(shade,tip,.72*u+.23*abs(t))
        return p,c
    g.grid("BotanicalLeaf",18 if twist else 8,6,sheet)
for j,name in enumerate(['corkscrewval','cabomba','ludwigia','coralreef']):
    g=Model(name)
    shade,tip=col("12513A"),col("C9E659")
    if j==0:
        for i in range(11):
            a=i*2.4
            leaf(g,Vector((.03*cos(a),.03*sin(a),0)),a,.055+.013*i,.013,.79-.031*i,shade,tip,5.1+.34*i)
    elif j in (1,2):
        if j==2: shade,tip=col("692243"),col("FF865A")
        for stem in range(3):
            a=stem*2.4
            p=Vector((0,0,0))
            for i in range(1,13):
                u=i/12
                end=Vector((.098*cos(a)*u*u,.088*sin(a)*u*u,(.93-.115*stem)*u))
                tube(g,p,end,.005,.004,shade,tip)
                p=end
                if i<3: continue
                for k in range(6 if j==1 else 2):
                    bearing=i*2.4+k*tau/(6 if j==1 else 2)
                    length=(.094 if j==1 else .102)*(1.2-.64*u*u)
                    leaf(g,p,bearing,length,.008 if j==1 else .028,.032+.017*u,shade,tip)
                    if j==1:
                        for s in [-1,1]:
                            leaf(g,p,bearing+s*.22,length*.78,.004,.043,shade,tip)
    else:
        dark,light,cream=map(col,["A92B59","FB746C","FFDEAD"])
        g.ellipsoid((0,0,.04),(.16,.14,.06),dark,'BotanicalStem')
        for i in range(7):
            a=i*2.4
            d=Vector((cos(a),sin(a),0))
            p=d*.047+Vector((0,0,.05))
            for k in range(4):
                q=p+d*(.013+.013*sin(i+k))+Vector((0,0,.117-.009*i))
                r=.033-.005*k
                tube(g,p,q,r,r-.005,dark.lerp(light,k/4),light)
                g.ellipsoid(q,(r*.85,)*3,cream if k==3 else light,'BotanicalStem',6,8)
                if k in (1,2):
                    t=a+1.32*k
                    b=q+Vector((.077*cos(t),.077*sin(t),.085))
                    tube(g,q,b,.016,.009,light,cream)
                    g.ellipsoid(b,(.009,)*3,cream,'BotanicalStem',5,7)
                p=q
    g.export((0,j*.65,0))
if not LOW:
    bpy.ops.wm.save_as_mainfile(filepath=str(base/'modules'/'08_stem_styles.blend'),compress=True)
