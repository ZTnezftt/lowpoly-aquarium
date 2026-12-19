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
    return o

def rod(a,b,r,m,r2=None,n=16):
    d=Vector(b)-Vector(a)
    o=turn('Round',a,[(r,0),(r if r2 is None else r2,d.length)],m,n)
    o.rotation_euler=d.to_track_quat('Z','Y').to_euler()
    return o

def vase(p,h,r,m):
    return turn('Thrown stoneware',p,[(r*a,h*b) for a,b in [(.62,0),(.66,.02),(.68,.08),(.87,.18),(.97,.29),(1,.42),(.97,.55),(.86,.66),(.59,.77),(.41,.83),(.35,.9),(.35,.97),(.39,.98),(.39,1),(.29,1),(.28,.93),(.30,.84)]],m)

group('01 | Plaster and parquet')
block('Back west',(-3.08,2.66,1.59),(9.04,.26,5.94),wall,.002)
block('Back east',(6.78,2.66,1.59),(1.64,.26,5.94),wall,.002)
block('Dado',(3.70,2.66,-.74),(4.52,.26,1.28),wall,.002)
block('Lintel',(3.70,2.66,4.10),(4.52,.26,.92),wall,.002)
for x in [-7.6,7.6]:
    block('Return',(x,-2.45,1.59),(.15,10.1,5.94),wall)
block('Skirting',(0,2.49,-1.26),(15.1,.075,.24),frame)
block('Skirting bead',(0,2.46,-1.14),(15.1,.06,.045),frame,.018)
block('Subfloor',(0,-2.65,-1.439),(15.2,10.35,.06),walnut)
for i in range(34):
    for j in range(6):
        block('Plank',(-8.1+j*3+(i%3)*.86,2.35-i*.31,-1.40),(2.997,.308,.04),oak,.002)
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

# Join batches per collection and material, retaining editable originals in the blend.
group('06 | Lighting and review')
bpy.ops.object.camera_add(location=(-2.75,-7.4,2.05))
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
        if o.type=='MESH' and o.name!='AquariumTop':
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
