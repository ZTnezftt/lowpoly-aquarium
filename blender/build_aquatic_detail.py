"""Editable fish and plants. Blender 5.2."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from aquatic_mesh import *
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version=0

def fish(name,index):
    g=Model(name)
    gold=name=='goldfish'; betta=name=='betta'
    if gold:
        keys=[(-.39,.009,.012,-.023),(-.366,.063,.074,-.015),(-.295,.111,.128,.001),(-.20,.15,.184,.025),(-.10,.174,.224,.045),(.01,.169,.211,.041),(.13,.114,.146,.018),(.225,.049,.068,.015),(.282,.034,.052,.031)]
        palette=['FFF0CE','FF9A10','F03A0D','FFE4B2','FF6B18','FFFCDA']
    elif betta:
        keys=[(-.45,.009,.012,.011),(-.421,.041,.048,.016),(-.36,.066,.087,.014),(-.27,.085,.115,.01),(-.16,.089,.123,.006),(-.045,.079,.106,.002),(.065,.057,.083,0),(.145,.041,.062,0),(.21,.032,.049,0)]
        palette=['6774D9','126DB8','142651','24D7DB','D91B64','FF9BAA']
    else:
        keys=[(-.443,.008,.009,.014),(-.415,.029,.034,.013),(-.36,.052,.063,.005),(-.285,.062,.084,.001),(-.18,.06,.084,.003),(-.07,.048,.06,.009),(.03,.034,.044,.009),(.118,.024,.036,.008),(.17,.019,.029,.008)]
        palette=['FFF5CD','44C7C3','0A4264','153885','FF472C','FFC62E']
    belly,side,back,ink,rose,tip=map(col,palette)
    def body(u,v):
        s,w,h,z=profile(keys,u)
        a=tau*v; y=sin(a)
        c=mix(mix(belly,side,ease((y+.72)*1.6)),back,ease((y-.06)*1.24))
        if gold:
            c=mix(c,back,ease((y-.25+.36*sin(u*19+y*3))*4))
            c=mix(c,belly,ease((u-.52)*8)*ease((.28-y+.22*sin(u*28))*6))
        elif betta:
            c=mix(c,ink,.62*ease((y+.49)*2)*(.55+.45*cos(10*u+3*y)))
        else:
            c=mix(c,ink,ease((u-.42)*6))
            c=mix(c,rose,ease((.19-abs(y+.25*sin(u*13)))*10)*ease((u-.36)*6))
        return (w*cos(a),-s,z+h*y),c
    g.grid('DetailBody',44,32,body,True)
    s,w,h,z=keys[2]
    radius=.045 if gold else (.032 if betta else .026)
    for sign in [-1,1]:
        for offset,rad,color in [(0,1.13,'302238'),(.25,1,'FFCA60'),(.43,.73,'07132A')]:
            g.ellipsoid((sign*(w+offset*radius),-s,z+h*.22),(radius*.49,radius*rad,radius*rad),col(color))
        g.ellipsoid((sign*(w+.91*radius),-s+.19*radius,z+h*.22+.30*radius),(radius*.105,radius*.17,radius*.17),col('FCFFFF'),n=5,m=8)
        def gill(u,v):
            a=(u-.5)*1.65
            t=.352+.06*cos(a*2)+(v-.5)*.012
            ss,ww,hh,zz=profile(keys,t)
            return (sign*(ww+.0015)*cos(a),-ss,zz+hh*sin(a)),mix(back,side,.26)
        g.grid('DetailBody',16,1,gill,sign>0)
    for k in [-1,1]:
        g.ellipsoid((0,-keys[0][0],keys[0][3]+k*.006),(.025 if gold else .018,.009,.006),mix(side,rose,.4),'DetailBody',5,12)

    # Longitudinal rays fan out from the peduncle with a fluted distal edge.
    def tail(u,v):
        a=2*v-1
        length=(.385-.11*a*a if betta else (.28+.083*abs(a)-.098*math.exp(-a*a*23) if gold else .395-.068*a*a))
        end=length+.007*sin(15*pi*v)+.003*cos(29*pi*v)
        s=keys[-1][0]-.033+end*u
        height=.304 if betta else (.216 if gold else .247)
        z=keys[-1][3]*(1-u)+a*(.033*(1-u)+height*u**.84)+.014*sin(a*5)*u
        x=(.019*sin(v*tau*7+u*1.4)+.029*sin(v*tau*1.5))*u**1.5
        if gold: x+=split*.093*u
        c=mix(ink,rose,ease((u-.10+.09*sin(v*20))*2.2))
        c=mix(c,tip,ease((u-.70+.08*sin(33*v))*3.6))
        if not gold and not betta:
            c=mix(c,ink,.95*ease((.13-abs(u-.56-.09*cos(v*33)))*14))
        return (x,-s,z),c
    for split in ([-1,1] if gold else [0]):
        g.grid('DetailFin',14,48,tail)
    for sign in [-1,1]:
        def sail(u,v):
            t=.41+.43*v
            s,w,h,z=profile(keys,t)
            depth=(.175 if sign>0 else .135) if betta else (.147 if sign>0 else .065)
            height=depth*(sin(pi*v)**.72)*(.85+.055*cos(v*31))
            return (.013*u*sin(24*v),-s-u*(.165 if betta else .09),z+sign*(h*.85+height*u)),mix(mix(ink,rose,u*2),tip,u**4)
        g.grid('DetailFin',8,25,sail)
        def pectoral(u,v):
            s,w,h,z=keys[3]
            a=v-.5
            return (sign*(w*.83+.102*u),-s-.148*u+.042*a*u,z-.023+u*(a*.129-.074)),mix(side,tip,u)
        g.grid('DetailFin',6,12,pectoral)
        if betta:
            g.grid('DetailFin',9,4,lambda u,v:((sign*(.04+.04*u),.248-.142*u+.046*(v-.5)*(1-u),-.07-.16*u),mix(rose,tip,u)))
    g.export((0,0,1.65-index*.70))

for i,name in enumerate(['betta','guppy','goldfish']): fish(name,i)

def plant(g,name,origin,scale,seed):
    R=random.Random(seed)
    o=Vector(origin)
    def blade(tag,a,h,r,width,offset):
        d=Vector((cos(a),sin(a),0)); side=Vector((-sin(a),cos(a),0)); up=Vector((0,0,1))
        root=o+d*offset*scale
        base,high=map(col,R.choice([('104432','89C746'),('075043','50B877'),('204F27','A4D950')]))
        if tag in ['vallisneria','hairgrass']:
            grass=tag=='hairgrass'
            def ribbon(u,v):
                b=2*v-1
                twist=u*1.78+.38*sin(u*6+a)
                mid=root+scale*(up*h*u+d*r*u**1.75+Vector((1,0,0))*(.018 if grass else .115)*u*u)
                radial=width*(.53+.47*sin(pi*u))*(1-u**6)+.0003
                p=mid+scale*radial*((side*cos(twist)+d*sin(twist))*b+d*.17*b*b)
                return p,mix(base,high,.12+.66*u+.17*(1-abs(b)))
            g.grid('Botanical',7 if grass else 16,2 if grass else 4,ribbon)
            return
        lotus=tag=='tigerlotus'
        if lotus: base,high=map(col,R.choice([('8B243A','F27D47'),('84202A','E85365'),('793022','EC9758')]))
        def stem(u,v):
            p=root+scale*(d*r*(.52 if not lotus else .88)*u**1.42+up*h*u)
            return p+scale*.0045*(side*sin(tau*v)+d*cos(tau*v)),mix(col('304026'),base,u)
        g.grid('BotanicalStem',5,6,stem,True)
        tip=stem(1,0)[0]-d*.0045*scale
        def leaf(u,v):
            b=v*2-1
            shape=(sin(pi*u)**(.54 if lotus else .74))*(1.14-.28*u)
            curl=.006*sin(12*u+a)*b*b+.011*b*b+.022*b*cos(a*5)
            length=width*(2.05 if lotus else 3.1)
            z=length*(((.30 if lotus else .54)+.19*cos(a))*u+.16*sin(pi*u)) + curl*shape
            p=tip+scale*(d*(length*u-(.068 if lotus else .009)*abs(b)*shape)+side*b*width*(shape+.002)+up*z)
            c=mix(base,high,.23+.53*u+.22*(1-abs(b)))
            if lotus: c*=1-.39*ease((sin(u*29+v*16)*cos(v*27)-.43)*4)
            return p,c
        g.grid('BotanicalLeaf',13,8,leaf)
    count={'anubias':8,'tigerlotus':7,'vallisneria':10,'hairgrass':14}[name]
    for i in range(count):
        a=i*2.4+seed
        h=R.random()
        if name=='anubias': blade(name,a,.067+.16*h,.15,.067+.024*h,.018)
        elif name=='tigerlotus': blade(name,a,.27+.27*h,.20,.09+.029*h,.009)
        elif name=='vallisneria': blade(name,a,.61+.36*h,.12+.10*h,.024+.012*h,.05)
        else: blade(name,a,.088+.12*h,.04+.081*h,.011,.038)

for i,n in enumerate(['vallisneria','anubias','tigerlotus','hairgrass']):
    m=Model(n)
    plant(m,n,(0,0,0),1,17+i)
    m.export((0,1.6-i*.85,-.97))

def ground(x,y):
    # Match the two default dunes in sand_heightfield.gd. Bury the crown slightly.
    return (.075 + .16*math.exp(-((x+.95)**2/.65+(y-.35)**2/.35))
            + .13*math.exp(-((x-1)**2/.55+(y-.25)**2/.35))
            + .028*sin(x*3.1+.5)*cos(y*3.5-.4) - .018)

m=Model('garden')
for i,x in enumerate([-1.33,-.99,-.66,-.29,.06,.42,.79,1.15,1.32]):
    plant(m,'vallisneria',(x,.55,ground(x,.55)),.94+.09*cos(i),i+7)
for i,(x,y) in enumerate([(-1.12,.02),(-.66,.04),(-.34,.26),(-.06,.18),(.26,.22),(.58,.26),(-1.32,-.44),(1.30,.10)]):
    plant(m,'anubias',(x,y,ground(x,y)),.93,31+i)
for i,x in enumerate([-.78,.48]):
    plant(m,'tigerlotus',(x,.31,ground(x,.31)),1.02,11+i)
for i,(x,y) in enumerate([(-1.12,-.56),(-.78,-.48),(-.42,-.58),(-.18,-.26),(.14,-.2),(.34,-.56),(.72,-.56),(1.12,-.6),(-.98,-.34),(.42,.04),(-.54,.42),(.06,.50)]):
    plant(m,'hairgrass',(x,y,ground(x,y)),.94,51+i)
m.export((3.3,0,0))
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        space=area.spaces.active
        space.shading.color_type='VERTEX'
        space.region_3d.view_rotation=Vector((-1,0,-.12)).to_track_quat('-Z','Y')
        space.region_3d.view_distance=3.6
        space.region_3d.view_location=(0,0,.35)
if not LOW:
    bpy.ops.wm.save_as_mainfile(filepath=str(base/'modules'/'05_aquatic_detail.blend'),compress=True)
