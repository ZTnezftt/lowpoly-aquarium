"""Blender 5.2. Metres, Z up, window toward +Y. Build from the command line."""
import bpy, math, random, os
from pathlib import Path
from math import sin, cos, pi, tau
from mathutils import Vector
import numpy as np

base = Path(__file__).resolve().parent
# blender -b -P blender/build_sunroom.py -- --low
low = '--low' in os.sys.argv
asset = 'low_sunroom' if low else 'sunroom'
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.context.preferences.edit.use_global_undo = False
bpy.context.preferences.filepaths.save_version = 0
rng = random.Random(326)
def group(name):
    global layer
    layer = bpy.data.collections.new(name)
    scene.collection.children.link(layer)

def material(name, code, rough=.62, metal=0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    c = tuple((int(code[i:i+2],16)/255)**2.2 for i in (0,2,4)) + (1,)
    m.diffuse_color = c
    bs = m.node_tree.nodes.get('Principled BSDF')
    for k,v in [('Base Color',c),('Roughness',rough),('Metallic',metal)]:
        bs.inputs[k].default_value = v
    return m

def woodmap(m):
    # Periodic oak grain with bent growth rings and fine open pores.
    n = 1024
    y,x = np.mgrid[:n,:n] * (tau/n)
    field = 54*y + 1.4*np.sin(2*x+3*y)+.65*np.sin(5*x-4*y)+.26*np.sin(8*x+17*y)
    noise = np.random.default_rng(4).normal(size=x.shape)
    v = .94 + .032*np.cos(field) - .095*(.5+.5*np.sin(field))**8 + .028*np.sin(8*y+np.sin(x)) + .027*noise
    v -= .065*(np.sin(field*4+np.sin(17*x))>.84)*(noise>0)
    rgba = np.ones((n,n,4),'f')
    rgba[:,:,:3] = np.clip(v[:,:,None]*[.91,.705,.475],0,1)
    img = bpy.data.images.new("Quarter sawn oak",n,n)
    img.pixels.foreach_set(rgba.ravel())
    img.pack()
    nodes = m.node_tree.nodes
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = img
    tex.location=(-490,350)
    m.node_tree.links.new(tex.outputs['Color'], nodes.get('Principled BSDF').inputs['Base Color'])

oak=material('Honey oak','D3A36B',.45)
if not low:
    woodmap(oak)
walnut=material('Smoked oak','855534',.48)
wall=material('Lime plaster','EDE6D9',.94)
ivory=material('Porcelain','F5EEE0',.26)
frame=material('Ivory satin trim','FAF5E8',.4)
flax=material('Washed linen','ECE4D0',.92)
linen_warm=material('Oatmeal linen','DFD5C0',.94)
lamp_glow=material('LampGlow','FAF0DC',.72)
brass=material('Brushed brass','C69653',.33,.67)
dark=material('Bronzed metal','3F3932',.35,.52)
pad=material('Cork rubber','303935',.88)
clay=material('Terracotta','BC704E')
sage=material('Celadon','80A59A',.25)
earth=material('Earth','493B31')
leaves=[material('Leaf '+str(i),c,.5) for i,c in enumerate(['3B6440','658043','89A74F','325534','547649'])]
books=[material('Cloth '+str(i),c) for i,c in enumerate(['9D5434','344F4C','D1AE70','EEE0C8','5F7F83','88463A','9A9D83'])]
def obj(name,verts,faces,mat,smooth=False):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    mesh.update()
    o=bpy.data.objects.new(name,mesh)
    layer.objects.link(o)
    mesh.materials.append(mat)
    if smooth and not low:
        for f in mesh.polygons: f.use_smooth=True
    return o

def block(name,p,size,mat,r=.008):
    x,y,z=[q/2 for q in size]
    verts=[(a*x,b*y,c*z) for c in (-1,1) for a,b in [(-1,-1),(1,-1),(1,1),(-1,1)]]
    faces=[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]
    o=obj(name,verts,faces,mat)
    o.location=p
    if mat==oak and not low:
        uv=o.data.uv_layers.new()
        for f in o.data.polygons:
            axes=[k for k in range(3) if abs(f.normal[k])<.5]
            a,b=sorted(axes,key=lambda k:-size[k])
            for i in f.loop_indices:
                v=verts[o.data.loops[i].vertex_index]
                uv.data[i].uv=(v[a]/3+p[0],v[b]/1.24+p[1]+p[2])
    if r and (not low or r >= .02):
        be=o.modifiers.new('Soft arris','BEVEL')
        be.width=min(r,min(size)*.42)
        be.segments=1 if low else (4 if r>.012 else 3)
        if not low:
            be.harden_normals=True
            o.modifiers.new('Face normals','WEIGHTED_NORMAL')
    return o

def turn(name,p,profile,m,n=48):
    if low:
        n=10 if n>=40 else 5
        if name=='Thrown stoneware':
            profile=[profile[k] for k in (0,3,5,7,9,11,13,14,16)]
    vs=[(r*cos(i*tau/n),r*sin(i*tau/n),z) for r,z in profile for i in range(n)]
    fs=[(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for j in range(len(profile)-1) for i in range(n)]
    fs.extend([tuple(reversed(range(n))),tuple(range(len(vs)-n,len(vs)))])
    o=obj(name,vs,fs,m,True)
    o.location=p
    if m==oak and not low:
        uv=o.data.uv_layers.new()
        zmax=max((z for _,z in profile),default=1.0) or 1.0
        for poly in o.data.polygons:
            for li in poly.loop_indices:
                vx,vy,vz=vs[o.data.loops[li].vertex_index]
                u=(math.atan2(vy,vx)/tau+.5)*0.8
                v=vz/max(zmax,0.5)
                uv.data[li].uv=(u,v)
    return o

def rot_block(name,p,size,mat,rot=(0,0,0),r=.008):
    o=block(name,p,size,mat,r)
    o.rotation_euler=rot
    return o

def rotate_group(objs,pivot,angle_z):
    pv=Vector(pivot)
    ca,sa=cos(angle_z),sin(angle_z)
    for o in objs:
        d=o.location-pv
        o.location=pv+Vector((d.x*ca-d.y*sa,d.x*sa+d.y*ca,d.z))
        o.rotation_euler.z+=angle_z

def rod(a,b,r,m,r2=None,n=16):
    d=Vector(b)-Vector(a)
    o=turn('Round',a,[(r,0),(r if r2 is None else r2,d.length)],m,n)
    o.rotation_euler=d.to_track_quat('Z','Y').to_euler()
    return o

def vase(p,h,r,m):
    return turn('Thrown stoneware',p,[(r*a,h*b) for a,b in [(.62,0),(.66,.02),(.68,.08),(.87,.18),(.97,.29),(1,.42),(.97,.55),(.86,.66),(.59,.77),(.41,.83),(.35,.9),(.35,.97),(.39,.98),(.39,1),(.29,1),(.28,.93),(.30,.84)]],m)

group('01 | Plaster and parquet')
# North wall (+Y, preserved at exact original coordinates)
block('Back west',(-3.08,2.66,1.59),(9.04,.26,5.94),wall,.002)
block('Back east',(6.78,2.66,1.59),(1.64,.26,5.94),wall,.002)
block('Dado',(3.70,2.66,-.74),(4.52,.26,1.28),wall,.002)
block('Lintel',(3.70,2.66,4.10),(4.52,.26,.92),wall,.002)
# West wall (-X, solid plaster)
block('West wall',(-7.60,-2.485,1.59),(.15,10.55,5.94),wall,.002)
# East wall (+X, with matching French casement opening at Y in [-3.90, -0.50], Z in [-0.10, 3.64])
block('East north pier',(7.60,1.145,1.59),(.15,3.29,5.94),wall,.002)
block('East south pier',(7.60,-5.83,1.59),(.15,3.86,5.94),wall,.002)
block('East dado',(7.60,-2.20,-.74),(.15,3.40,1.28),wall,.002)
block('East lintel',(7.60,-2.20,4.10),(.15,3.40,.92),wall,.002)
# South wall (-Y, with oak interior doorway opening at X in [3.60, 5.40], Z in [-1.38, 2.52])
block('South west',(-2.04,-7.63,1.59),(11.28,.26,5.94),wall,.002)
block('South east',(6.54,-7.63,1.59),(2.28,.26,5.94),wall,.002)
block('South door lintel',(4.50,-7.63,3.54),(1.80,.26,2.04),wall,.002)
# Ceiling (inner face Z = +4.56, stops flush with outer North wall face Y = +2.79)
block('Ceiling',(0,-2.485,4.69),(15.50,10.59,.26),wall,.002)
# Perimeter skirting & bead
block('Skirting',(0,2.49,-1.26),(15.1,.075,.24),frame)
block('Skirting bead',(0,2.46,-1.14),(15.1,.06,.045),frame,.018)
for sx in (-7.49, 7.49):
    bx = sx + (0.03 if sx < 0 else -0.03)
    block('Side skirting',(sx,-2.485,-1.26),(.075,10.04,.24),frame)
    block('Side skirting bead',(bx,-2.485,-1.14),(.06,10.04,.045),frame,.018)
# South wall skirting split around doorway X in [3.60, 5.40]
for x0, x1 in [(-7.53, 3.60), (5.40, 7.53)]:
    cx, cw = (x0+x1)/2, x1-x0
    block('South skirting',(cx,-7.46,-1.26),(cw,.075,.24),frame)
    block('South skirting bead',(cx,-7.43,-1.14),(cw,.06,.045),frame,.018)
# Perimeter crown moulding
block('Crown north',(0,2.49,4.48),(15.1,.08,.16),frame,.014)
block('Crown south',(0,-7.46,4.48),(15.1,.08,.16),frame,.014)
for sx in (-7.485, 7.485):
    block('Crown side',(sx,-2.485,4.48),(.08,10.04,.16),frame,.014)
# Exposed honey-oak ceiling beams running North-South
for bx in (-5.0, -1.7, 1.7, 5.0):
    block('Ceiling beam',(bx,-2.485,4.45),(.18,10.04,.22),oak,.014)
# Subfloor and clamped parquet planks
block('Subfloor',(0,-2.485,-1.439),(15.35,10.55,.06),walnut)
for i in range(34):
    cy = 2.35 - i * .31
    y0 = max(-7.52, cy - .154)
    y1 = 2.54 if i == 0 else min(2.54, cy + .154)
    if y1 - y0 < .02:
        continue
    for j in range(6):
        cx = -8.1 + j * 3 + (i % 3) * .86
        x0 = max(-7.54, cx - 1.4985)
        x1 = min(7.54, cx + 1.4985)
        if x1 - x0 < .02:
            continue
        block('Plank',((x0+x1)/2,(y0+y1)/2,-1.40),(x1-x0,y1-y0,.04),oak,.002)
block('Wool rug',(0,-.24,-1.37),(5.8,3.95,.02),flax)
for y in [-2.09,-2.04,1.56,1.61]:
    block('Woven border',(0,y,-1.359),(5.72,.012,.002),walnut,0)

group('02 | Joinery')
block('Leveling mat',(0,0,-.018),(3.29,1.79,.036),pad,.013)
block('AquariumTop',(0,0,-.109),(4.74,2.64,.146),oak,.036)
block('Shadow bead',(0,0,-.188),(4.63,2.53,.018),walnut,.006)
block('Bullnose',(0,0,-.218),(4.60,2.50,.048),oak,.021)
for x in [-2.04,2.04]:
    for y in [-1.01,1.01]:
        block('Chamfered post',(x,y,-.782),(.20,.20,1.08),oak,.026)
        block('Ferrule',(x,y,-1.335),(.198,.198,.05),brass,.014)
        for z in [-.30,-.40]:
            rod((x,y-.103,z),(x,y+.103,z),.016,walnut)
    block('End apron',(x,0,-.36),(.1,1.84,.23),oak)
    block('Stretcher',(x,0,-1.06),(.12,1.84,.12),oak)
for y in [-1.01,1.01]:
    block('Long apron',(0,y,-.354),(3.9,.115,.224),oak)
    block('Apron moulding',(0,y,-.47),(3.9,.125,.036),oak,.014)

group('03 | French casement')
block('Window seat',(3.7,2.47,-.073),(4.91,.69,.105),oak,.024)
block('Apron',(3.7,2.48,-.193),(4.7,.12,.14),frame)
for x in [1.48,5.92,3.70]:
    block('Jamb',(x,2.61,1.79),(.124,.2,3.69),frame)
    block('Ovolo',(x,2.50,1.79),(.076,.04,3.68),frame,.014)
for z in [.035,2.38,3.58]:
    block('Transom',(3.7,2.61,z),(4.51,.19,.10),frame)
    block('Beading',(3.7,2.505,z),(4.42,.04,.05),frame,.015)
for x in [2.59,4.81]:
    block('Glazing bar',(x,2.61,1.82),(.043,.06,3.5),frame)
for x in [3.63,3.77]:
    block('Escutcheon',(x,2.48,1.01),(.055,.035,.215),brass)
    rod((x,2.46,1.07),(x,2.4,1.07),.021,brass)
    rod((x,2.40,1.07),(x,2.40,.91),.019,brass)
rod((.61,2.12,3.92),(6.79,2.12,3.92),.029,brass)
flax.use_backface_culling=False
cols,rows=(36,10) if low else (144,50)
for side in [-1,1]:
    vs=[];fs=[]
    for j in range(rows+1):
        v=j/rows
        for i in range(cols+1):
            u=i/cols
            x=3.70+side*(2.96-u*(.82+.19*v+.10*sin(v*5.4)))
            a=6*tau*u+.46*v*sin(u*14)+.21*sin(6*v)
            y=2.098+.091*sin(a)+.026*sin(2*a+.4)+.034*sin(4*v+u*7)
            z=3.85-v*5.19+.019*cos(a)*v**4
            vs.append((x,y,z))
            k=len(vs)-1
            if i*j:
                face=(k-cols-2,k-cols-1,k,k-1)
                fs.append(face if side==1 else face[::-1])
    cloth=obj('Pinch pleat curtain',vs,fs,flax,True)
    if not low:
        cloth.modifiers.new('Linen hem','SOLIDIFY').thickness=.005
    for i in range(13):
        x=3.7+side*(2.96-i*.067)
        rod((x,2.12,3.83),(x,2.12,3.95),.017,brass)

def leaf(p,d,w,mat):
    p=Vector(p);d=Vector(d)
    across=d.cross(Vector((.08,.3,1))).normalized()
    vs=[]; fs=[]
    count=3 if low else 8
    for i in range(count+1):
        u=i/count
        c=p+d*u+Vector((0,0,.22*d.length*sin(pi*u)))
        for j in [-1,0,1]:
            vs.append(c+across*(w*sin(pi*u)*j)+Vector((0,0,-.24*w*abs(j)*sin(pi*u))))
        if i:
            for j in range(2):
                k=i*3+j
                fs.append((k-3,k,k+1,k-2))
    o=obj('Lanceolate leaf',vs,fs,mat,True)
    if not low:
        o.modifiers.new('Leaf thickness','SOLIDIFY').thickness=.001

def plant(x,y,z,s):
    turn('Planter',(x,y,z),[(s*a,s*b) for a,b in [(.18,0),(.21,.03),(.26,.38),(.27,.4),(.27,.435),(.235,.435),(.23,.38)]],clay)
    rod((x,y,z+.38*s),(x,y,z+.40*s),.233*s,earth,n=40)
    for n in range(10):
        a=n*2.4
        root=Vector((x,y,z+.39*s))
        direction=Vector((cos(a)*.36,sin(a)*.29,.80+rng.random()*.84))*s
        rod(root,root+direction,.012*s,walnut,.004*s,8)
        for j in range(10):
            b=a+j*2.4
            pos=root+direction*(.32+.074*j)
            leaf(pos,Vector((cos(b)*.23,sin(b)*.23,rng.uniform(-.14,.19)))*s,.063*s,rng.choice(leaves))
group('04 | Plants and ceramics')
plant(3.28,1.23,-1.38,1.38)
plant(4.61,2.34,-.02,.52)
vase((4.27,2.36,-.02),.39,.15,sage)
vase((4.01,2.34,-.02),.22,.10,ivory)
group('05 | Library')
for z in [.25,1.24,2.23]:
    block('Floating shelf',(-2.52,2.31,z),(2.45,.46,.079),oak,.014)
    for x in [-3.4,-1.62]:
        block('Shelf bracket',(x,2.46,z-.17),(.046,.05,.30),brass)
        rod((x,2.45,z-.31),(x,2.12,z-.05),.014,brass)
    for i in range(6 if z==1.24 else 8):
        x=-3.6+i*.126
        h=rng.uniform(.35,.62)
        block('Binding',(x,2.32,z+.04+h/2),(.117,.30,h),rng.choice(books),.012)
        for off in [.075,h-.068]:
            block('Foil',(x,2.168,z+.04+off),(.101,.006,.007),brass,.002)
    if z==.25:
        for i in range(3):
            block('Journal',(-1.92+i*.011,2.30,z+.09+i*.101),(.63,.32,.10),books[4-i],.011)
    elif z==1.24:
        vase((-1.71,2.31,z+.04),.52,.17,sage)
        vase((-2.14,2.28,z+.04),.28,.14,ivory)
    else:
        plant(-1.91,2.33,z+.04,.48)
# Framed herbarium relief
block('Picture',(-.21,2.485,1.95),(1.23,.08,1.60),walnut,.016)
block('Mount',(-.21,2.438,1.95),(1.14,.018,1.51),ivory)
for i in range(3):
    a=Vector((-.2,2.407,1.31))
    d=Vector(((i-1)*.35,0,1.18-.21*abs(i-1)))
    rod(a,a+d,.007,walnut)
    for j in range(8):
        p=a+d*(.29+.094*j)
        q=Vector((.16*(-1)**j,0,.15))
        steps=3 if low else 12
        vs=[p+q*(k/steps)+Vector((.042,-.005,-.042))*sin(k*pi/steps)*sign for sign in (-1,1) for k in (range(steps+1) if sign==1 else reversed(range(steps+1)))]
        obj('Pressed leaf',vs,[list(range(len(vs)))],rng.choice(leaves))

def wall_art_x(x,y,z,w,h,style=0):
    block('Picture',(x,y,z),(.08,w,h),walnut,.014)
    block('Mount',(x+.045,y,z),(.018,w-.10,h-.10),ivory,.004)
    if style==0:
        for i in range(2):
            a=Vector((x+.068,y+(i-.5)*.22,z-h*.36))
            d=Vector((0,(.14 if i==0 else -.12),h*.66-.10*i))
            rod(a,a+d,.007,walnut)
            for j in range(6):
                p=a+d*(.26+.11*j)
                q=Vector((0,.14*(-1)**(j+i),.13))
                steps=3 if low else 10
                vs=[p+q*(k/steps)+Vector((.005,.038,-.038))*sin(k*pi/steps)*sign for sign in (-1,1) for k in (range(steps+1) if sign==1 else reversed(range(steps+1)))]
                obj('Pressed leaf',vs,[list(range(len(vs)))],rng.choice(leaves))
    else:
        block('Art field',(x+.060,y,z-.10),(.012,w*.68,h*.42),sage,.004)
        block('Art band',(x+.066,y-.06,z+.24),(.012,w*.48,h*.14),clay,.004)
        block('Art bar',(x+.068,y+.12,z-.28),(.012,w*.34,.025),walnut,.003)

def wall_art_south(x,y,z,w,h,style=0):
    block('Picture',(x,y,z),(w,.08,h),walnut,.014)
    block('Mount',(x,y+.045,z),(w-.10,.018,h-.10),ivory,.004)
    if style==0:
        block('Art arch',(x,y+.060,z-.14),(w*.64,.012,h*.42),sage,.005)
        block('Art accent',(x-.12,y+.068,z+.20),(w*.26,.012,h*.22),clay,.005)
    elif style==1:
        a=Vector((x,y+.068,z-h*.36))
        d=Vector((0.06,0,h*.68))
        rod(a,a+d,.007,walnut)
        for j in range(6):
            p=a+d*(.24+.12*j)
            q=Vector((.15*(-1)**j,0,.12))
            steps=3 if low else 10
            vs=[p+q*(k/steps)+Vector((.036,.005,-.036))*sin(k*pi/steps)*sign for sign in (-1,1) for k in (range(steps+1) if sign==1 else reversed(range(steps+1)))]
            obj('Pressed leaf',vs,[list(range(len(vs)))],rng.choice(leaves))
    else:
        block('Art stone',(x+.08,y+.060,z-.18),(w*.48,.012,h*.36),books[4],.005)
        block('Art sun',(x-.10,y+.068,z+.18),(w*.28,.012,h*.20),books[2],.005)

def shade_drum(name,p,r,h,segs=36):
    # Open-ended thin linen cylinder with brass trim rings so LampGlow reads cleanly from below and side.
    n=12 if low else segs
    t=0.012
    prof=[(r,0),(r,h),(r-t,h),(r-t,0),(r,0)]
    vs=[(rad*cos(i*tau/n),rad*sin(i*tau/n),z) for rad,z in prof for i in range(n)]
    fs=[(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for j in range(len(prof)-1) for i in range(n)]
    s=obj(name,vs,fs,lamp_glow,True)
    s.location=p
    for rz in (0.008, h-0.008):
        ring_p=[(r+0.004,rz-0.009),(r+0.004,rz+0.009),(r-0.014,rz+0.009),(r-0.014,rz-0.009),(r+0.004,rz-0.009)]
        rvs=[(rad*cos(i*tau/n),rad*sin(i*tau/n),zz) for rad,zz in ring_p for i in range(n)]
        rfs=[(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for j in range(len(ring_p)-1) for i in range(n)]
        ro=obj('Shade trim',rvs,rfs,brass,True)
        ro.location=p
    return s

group('07 | East window and door')
# East French casement window matching North window proportions (X=7.56, Y=-2.20, width=3.40)
block('East window seat',(7.32,-2.20,-.073),(.62,3.82,.105),oak,.022)
block('East apron',(7.46,-2.20,-.193),(.12,3.64,.14),frame)
for ey in [-3.86,-2.20,-.54]:
    block('East jamb',(7.56,ey,1.79),(.19,.124,3.69),frame)
    block('East ovolo',(7.46,ey,1.79),(.04,.076,3.68),frame,.014)
for ez in [.035,2.38,3.58]:
    block('East transom',(7.56,-2.20,ez),(.19,3.40,.10),frame)
    block('East beading',(7.465,-2.20,ez),(.04,3.30,.05),frame,.015)
for ey in [-3.03,-1.37]:
    block('East glazing bar',(7.56,ey,1.82),(.06,.043,3.5),frame)
for ey in [-2.27,-2.13]:
    block('East escutcheon',(7.45,ey,1.01),(.035,.055,.215),brass)
    rod((7.43,ey,1.07),(7.37,ey,1.07),.021,brass)
    rod((7.37,ey,1.07),(7.37,ey,.91),.019,brass)
rod((6.95,-4.65,3.92),(6.95,.25,3.92),.029,brass)
ecols,erows=(24,8) if low else (84,30)
for side in [-1,1]:
    vs=[];fs=[]
    for j in range(erows+1):
        v=j/erows
        for i in range(ecols+1):
            u=i/ecols
            y=-2.20+side*(2.45-u*(.82+.18*v+.09*sin(v*5.2)))
            a=6*tau*u+.42*v*sin(u*14)+.19*sin(6*v)
            x=6.92-.082*sin(a)-.022*sin(2*a+.4)-.028*sin(4*v+u*7)
            z=3.85-v*5.19+.018*cos(a)*v**4
            vs.append((x,y,z))
            k=len(vs)-1
            if i*j:
                face=(k-ecols-2,k-ecols-1,k,k-1)
                fs.append(face if side==-1 else face[::-1])
    cloth=obj('East curtain',vs,fs,flax,True)
    if not low:
        cloth.modifiers.new('Linen hem','SOLIDIFY').thickness=.005
    for i in range(11):
        y=-2.20+side*(2.45-i*.078)
        rod((6.95,y,3.83),(6.95,y,3.95),.017,brass)

# South-East interior oak door (X in [3.60, 5.40], Y=-7.55, Z in [-1.38, 2.52])
block('Door threshold',(4.50,-7.52,-1.365),(1.84,.32,.03),walnut,.006)
for dx in (3.55, 5.45):
    block('Door casing side',(dx,-7.47,.58),(.14,.10,3.96),frame,.012)
block('Door casing head',(4.50,-7.47,2.57),(2.04,.10,.14),frame,.012)
block('Door reveal L',(3.62,-7.57,.57),(.06,.24,3.90),frame,.006)
block('Door reveal R',(5.38,-7.57,.57),(.06,.24,3.90),frame,.006)
block('Door reveal T',(4.50,-7.57,2.49),(1.80,.24,.06),frame,.006)
block('Door slab',(4.50,-7.56,.56),(1.70,.08,3.84),oak,.010)
# Shaker recessed panel rails & stiles on inside face
for pz, ph in [(-.48, 1.32), (1.28, 1.62)]:
    block('Door panel frame',(4.50,-7.515,pz),(1.28,.025,ph),walnut,.006)
    block('Door panel inner',(4.50,-7.512,pz),(1.14,.022,ph-.14),oak,.006)
block('Door escutcheon',(3.86,-7.495,.46),(.07,.025,.24),brass,.006)
rod((3.86,-7.48,.49),(3.86,-7.39,.49),.020,brass)
rod((3.86,-7.39,.49),(4.07,-7.39,.49),.017,brass)

group('08 | North-west bookcase')
# Tall oak bookcase/display cabinet (X=-5.85, Y=2.10, width=2.15, depth=0.72, top Z=2.05)
bcx, bcy = -5.85, 2.10
for lx in (-0.96, 0.96):
    for ly in (-0.28, 0.28):
        block('Bookcase leg',(bcx+lx,bcy+ly,-1.18),(.09,.09,.40),oak,.014)
        block('Bookcase ferrule',(bcx+lx,bcy+ly,-1.355),(.092,.092,.05),brass,.008)
block('Bookcase back',(bcx,bcy+.33,.54),(2.12,.04,3.06),walnut,.006)
for sx in (-1.03, 1.03):
    block('Bookcase side',(bcx+sx,bcy,.54),(.09,.70,3.06),oak,.012)
for sz in (-.98, -.06, .64, 1.34, 2.02):
    block('Bookcase shelf',(bcx,bcy,sz),(2.06,.68,.075),oak,.012)
# Lower cabinet doors with shaker reveal & brass knobs
for dside in (-1, 1):
    block('Bookcase door',(bcx+dside*.495,bcy-.32,-.52),(.96,.045,.82),oak,.012)
    block('Bookcase door line',(bcx+dside*.495,bcy-.345,-.52),(.78,.012,.64),walnut,.004)
    block('Bookcase door inner',(bcx+dside*.495,bcy-.349,-.52),(.70,.012,.56),oak,.004)
    rod((bcx+dside*.11,bcy-.345,-.50),(bcx+dside*.11,bcy-.395,-.50),.022,brass)
# Upper shelves styled with cloth books, stoneware & trailing plant
for sz, count in [(-.02, 7), (.68, 5)]:
    for i in range(count):
        bx = bcx - .86 + i * .128
        bh = rng.uniform(.34, .54)
        block('Bookcase book',(bx,bcy-.04,sz+bh/2),(.112,.30,bh),rng.choice(books),.010)
        for off in (.07, bh-.07):
            block('Bookcase foil',(bx,bcy-.192,sz+off),(.095,.006,.007),brass,.002)
vase((bcx+.56,bcy-.04,-.02),.44,.15,sage)
vase((bcx+.28,bcy-.02,-.02),.26,.11,ivory)
vase((bcx+.44,bcy-.02,.68),.38,.14,ivory)
for i in range(3):
    block('Bookcase stack',(bcx-.52+i*.015,bcy-.02,1.425+i*.092),(.62,.34,.088),books[(i+1)%len(books)],.010)
plant(bcx+.52,bcy-.02,2.06,.50)
vase((bcx-.44,bcy-.02,2.06),.48,.16,clay)

group('09 | West credenza and art')
# Credenza centered at X=-7.02, Y=-1.60, length=3.60, depth=0.90, top Z=+0.07
crx, cry = -7.02, -1.60
for lx in (-0.34, 0.34):
    for ly in (-1.62, 1.62):
        block('Credenza leg',(crx+lx,cry+ly,-1.18),(.09,.09,.40),oak,.014)
        block('Credenza ferrule',(crx+lx,cry+ly,-1.355),(.092,.092,.05),brass,.008)
block('Credenza base',(crx,cry,-.94),(.86,3.58,.08),walnut,.010)
block('Credenza body',(crx-.04,cry,-.46),(.80,3.56,.90),oak,.014)
block('Credenza top',(crx+.01,cry,.03),(.92,3.68,.08),oak,.018)
for di in range(4):
    dy = cry - 1.32 + di * .88
    block('Credenza door',(crx+.39,dy,-.46),(.045,.83,.82),oak,.012)
    block('Credenza reveal',(crx+.412,dy,-.46),(.014,.68,.66),walnut,.004)
    block('Credenza panel inner',(crx+.417,dy,-.46),(.014,.60,.58),oak,.005)
    ky = dy + (.28 if di % 2 == 0 else -.28)
    rod((crx+.425,ky,-.42),(crx+.475,ky,-.42),.021,brass)
# Props on credenza top (Z = 0.07)
vase((crx+.02,cry+1.25,.07),.42,.17,ivory)
rod((crx+.02,cry+1.25,.48),(crx+.02,cry+1.25,.72),.018,brass)
shade_drum('Credenza lamp shade',(crx+.02,cry+1.25,.60),.28,.34)
# Walnut tea tray with celadon teapot + 2 porcelain cups
block('Tea tray',(crx+.08,cry-.15,.095),(.46,.72,.04),walnut,.010)
vase((crx+.06,cry-.30,.115),.24,.12,sage)
for cy_off in (.04, .22):
    turn('Teacup',(crx+.10,cry-.15+cy_off,.115),[(.045,0),(.052,.02),(.065,.10),(.065,.115),(.056,.115),(.048,.025)],ivory,24)
for i in range(3):
    block('Credenza book',(crx+.06,cry-1.22+i*.012,.11+i*.086),(.36,.52,.082),books[(i+2)%len(books)],.010)
plant(crx+.06,cry-1.22,.36,.36)
# Two matching framed prints on West wall above credenza
wall_art_x(-7.47,-2.45,1.65,1.20,1.55,0)
wall_art_x(-7.47,-.75,1.65,1.20,1.55,1)

group('10 | South-west reading nook')
# Armchair centered at (-5.55, -5.35), rotated toward room center (+X, +Y)
chair_parts=[]
chp=Vector((-5.55,-5.35,0))
for lx in (-0.54, 0.54):
    for ly in (-0.52, 0.52):
        chair_parts.append(block('Chair leg',(chp.x+lx,chp.y+ly,-1.13),(.085,.085,.50),oak,.014))
        chair_parts.append(block('Chair ferrule',(chp.x+lx,chp.y+ly,-1.355),(.087,.087,.05),brass,.008))
    chair_parts.append(block('Chair side rail',(chp.x+lx,chp.y,-.86),(.085,1.10,.09),oak,.012))
    chair_parts.append(block('Chair arm',(chp.x+lx,chp.y+.02,-.32),(.12,1.10,.085),oak,.020))
    chair_parts.append(block('Chair arm post',(chp.x+lx,chp.y+.44,-.59),(.085,.085,.52),oak,.012))
    chair_parts.append(rot_block('Chair back post',(chp.x+lx,chp.y-.48,-.32),(.085,.095,1.14),oak,(-.16,0,0),.012))
chair_parts.append(block('Chair seat deck',(chp.x,chp.y,-.86),(1.08,1.02,.09),oak,.012))
chair_parts.append(block('Chair seat cushion',(chp.x,chp.y+.04,-.67),(1.00,1.02,.28),linen_warm,.045))
chair_parts.append(rot_block('Chair back cushion',(chp.x,chp.y-.35,-.14),(1.00,.24,.82),linen_warm,(-.19,0,0),.045))
chair_parts.append(rot_block('Chair pillow',(chp.x+.14,chp.y-.16,-.37),(.52,.17,.42),clay,(-.30,.08,-.22),.036))
rotate_group(chair_parts,chp,-0.62)

# Round oak side table beside armchair
stx, sty = -6.55, -4.35
turn('Side table top',(stx,sty,-.38),[(.46,0),(.46,.055)],oak,36)
for ang in (0.4, 2.5, 4.6):
    rod((stx+cos(ang)*.22,sty+sin(ang)*.22,-.38),(stx+cos(ang)*.34,sty+sin(ang)*.34,-1.38),.032,oak,.024,14)
turn('Side table cup',(stx+.10,sty-.08,-.325),[(.05,0),(.06,.02),(.072,.11),(.072,.125),(.062,.125),(.052,.03)],ivory,24)
block('Side table book',(stx-.08,sty+.08,-.29),(.34,.24,.065),books[0],.008)

# Slender brass & bronze floor lamp in SW corner
flx, fly = -6.75, -6.45
turn('Floor lamp base',(flx,fly,-1.38),[(.28,0),(.28,.04),(.24,.065),(.05,.075)],dark,32)
rod((flx,fly,-1.32),(flx,fly,1.26),.024,brass,n=16)
shade_drum('Floor lamp shade',(flx,fly,1.15),.34,.44)

group('11 | South wall lounge')
# Secondary woven lounge rug (clear of aquarium rug ending at Y=-2.21)
block('Lounge rug',(-.60,-5.25,-1.37),(4.80,2.90,.02),flax,.004)
for ly in (-6.58, -6.53, -3.97, -3.92):
    block('Lounge border',(-.60,ly,-1.359),(4.70,.012,.002),walnut,0)

# 3-seater Nordic linen sofa at (-0.60, -6.55) facing +Y (into room)
sfx, sfy = -.60, -6.55
for lx in (-1.96, 1.96):
    for ly in (-.62, .62):
        block('Sofa leg',(sfx+lx,sfy+ly,-1.21),(.10,.10,.34),oak,.014)
        block('Sofa ferrule',(sfx+lx,sfy+ly,-1.355),(.102,.102,.05),brass,.008)
block('Sofa plinth',(sfx,sfy,-.99),(4.34,1.46,.12),oak,.018)
block('Sofa base',(sfx,sfy,-.82),(4.26,1.40,.24),linen_warm,.036)
block('Sofa back',(sfx,sfy-.58,-.24),(4.26,.28,1.02),linen_warm,.045)
for side in (-1, 1):
    block('Sofa arm',(sfx+side*2.01,sfy,-.46),(.24,1.42,.58),linen_warm,.042)
for ci in range(3):
    cx = sfx + (ci - 1) * 1.26
    block('Seat cushion',(cx,sfy+.10,-.58),(1.22,1.14,.28),linen_warm,.048)
    rot_block('Back cushion',(cx,sfy-.34,-.08),(1.20,.26,.76),linen_warm,(-.16,0,0),.048)
for px, pmat, pzrot in [(-1.58, sage, .18), (1.58, clay, -.20), (0.82, books[4], .12)]:
    rot_block('Sofa pillow',(sfx+px,sfy-.10,-.22),(.52,.18,.48),pmat,(-.26,0,pzrot),.036)

# Low slatted oak coffee table at (-0.40, -4.55), top Z=-0.66
ctx, cty = -.40, -4.55
for lx in (-.88, .88):
    for ly in (-.38, .38):
        block('Coffee leg',(ctx+lx,cty+ly,-1.04),(.08,.08,.68),oak,.014)
        block('Coffee ferrule',(ctx+lx,cty+ly,-1.355),(.082,.082,.05),brass,.008)
    block('Coffee stretcher',(ctx+lx,cty,-1.10),(.07,.76,.06),oak,.010)
block('Coffee shelf',(ctx,cty,-1.10),(1.76,.62,.04),oak,.008)
block('Coffee top',(ctx,cty,-.69),(2.10,1.05,.065),oak,.020)
turn('Coffee bowl',(ctx-.42,cty+.06,-.655),[(.14,0),(.18,.03),(.26,.11),(.26,.13),(.23,.13),(.16,.04)],ivory,32)
for i in range(2):
    block('Coffee book',(ctx+.42+i*.02,cty-.06,-.62+i*.074),(.54,.38,.070),books[1+i*3],.008)
turn('Coffee cup',(ctx+.04,cty+.20,-.655),[(.055,0),(.065,.02),(.078,.11),(.078,.125),(.066,.125),(.056,.03)],sage,24)

# Framed minimalist triptych on South wall above sofa
for ti, tx in enumerate((-1.86, -.60, .66)):
    wall_art_south(tx,-7.47,1.75,1.08,1.35,ti)

# Tall ceramic floor vase with dried botanical branches between sofa and door
fvx, fvy = 2.55, -7.05
vase((fvx,fvy,-1.38),.96,.30,clay)
for bi in range(5):
    ang = bi * 1.25 + .3
    a = Vector((fvx,fvy,-.48))
    b = a + Vector((cos(ang)*.34,sin(ang)*.22,1.15+.16*(bi%3)))
    rod(a,b,.016,walnut,.005,8)
    for lj in range(3):
        lp = a + (b - a) * (.58 + lj * .18)
        leaf(lp,Vector((cos(ang+lj*1.8)*.20,sin(ang+lj*1.8)*.16,.08)),.055,rng.choice(leaves))

group('12 | East bench, slats and ficus')
# Low oak plant bench under East window (X=6.56 keeps clear of sill X=7.01 and curtains X=6.84)
pbx, pby = 6.56, -2.20
for lx in (-.26, .26):
    for ly in (-1.05, 1.05):
        block('Bench leg',(pbx+lx,pby+ly,-1.02),(.08,.08,.72),oak,.014)
        block('Bench ferrule',(pbx+lx,pby+ly,-1.355),(.082,.082,.05),brass,.008)
block('Bench stretcher',(pbx,pby,-1.14),(.08,2.12,.06),oak,.010)
block('Bench top',(pbx,pby,-.63),(.70,2.50,.09),oak,.018)
plant(pbx,pby+.62,-.585,.56)
vase((pbx-.04,pby-.12,-.585),.46,.16,sage)
for i in range(2):
    block('Bench book',(pbx,pby-.78+i*.01,-.545+i*.08),(.38,.52,.075),books[i*2],.008)

# Vertical oak acoustic wall slats on East south pier (Y in [-6.75, -4.55], Z in [-1.10, 3.80])
block('Slat backing',(7.50,-5.65,1.35),(.04,2.24,4.90),dark,.004)
for si in range(18):
    sy = -6.71 + si * .125
    block('Wall slat',(7.46,sy,1.35),(.055,.068,4.90),oak,.006)

# Tall indoor ficus tree in South-East corner
plant(6.35,-6.20,-1.38,1.60)

group('13 | Lounge pendant lamp')
plx, ply = -.40, -4.55
turn('Pendant canopy',(plx,ply,4.48),[(.14,.08),(.14,.03),(.04,0)],brass,28)
rod((plx,ply,3.32),(plx,ply,4.52),.018,brass,n=12)
shade_drum('Pendant shade',(plx,ply,2.85),.56,.50,40)
turn('Pendant diffuser',(plx,ply,2.89),[(.52,0),(.52,.02)],lamp_glow,32)

# Join batches per collection and material, retaining editable originals in the blend.
group('06 | Lighting and review')
bpy.ops.object.camera_add(location=(-2.75,-6.9,2.05))
cam=bpy.context.object
cam.rotation_euler=(Vector((.25,0,.50))-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.lens=44
scene.camera=cam
bpy.ops.object.light_add(type='SUN',location=(3,3,4))
sun=bpy.context.object
sun.rotation_euler=Vector((-1.32,-1,-.77)).to_track_quat('-Z','Y').to_euler()
sun.data.energy=3.6
sun.data.angle=.032
bpy.ops.object.light_add(type='AREA',location=(-2,-3,4))
bpy.context.object.data.energy=290
bpy.context.object.data.size=5
scene.world=bpy.data.worlds.new('Sky bounce')
scene.world.use_nodes=True
bg=scene.world.node_tree.nodes.get("Background")
bg.inputs[0].default_value=(.62,.79,1.,1.)
bg.inputs[1].default_value=1.12
scene.render.engine='CYCLES'
scene.cycles.samples=10
scene.cycles.use_denoising=True
scene.render.resolution_x=1120
scene.render.resolution_y=700
scene.render.resolution_percentage=100
scene.render.filepath=str(base/'renders'/(asset+'.png'))
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        area.spaces.active.region_3d.view_perspective='CAMERA'
        area.spaces.active.shading.color_type='MATERIAL'
if not low:
    bpy.ops.wm.save_as_mainfile(filepath=str(base/'modules'/'04_sunroom.blend'),compress=True)
if '--preview' in os.sys.argv:
    bpy.ops.render.render(write_still=True)
bpy.ops.object.select_all(action='DESELECT')
for col in list(bpy.data.collections):
    batches={}
    for o in list(col.objects):
        if o.type=='MESH' and o.name not in ('AquariumTop', 'Leveling mat'):
            batches.setdefault(o.data.materials[0].name,[]).append(o)
    for key,parts in batches.items():
        if len(parts)<2: continue
        for o in parts: o.select_set(True)
        bpy.context.view_layer.objects.active=parts[0]
        bpy.ops.object.convert(target='MESH')
        bpy.ops.object.join()
        bpy.context.object.name=key+' batch'
        bpy.ops.object.select_all(action='DESELECT')
bpy.ops.export_scene.gltf(filepath=str(base.parent/'godot_project/assets/models'/(asset+'.glb')),export_apply=True,export_cameras=False,export_lights=False,export_yup=True)
