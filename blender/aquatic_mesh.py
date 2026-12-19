"""Editable aquatic studies. Blender 5.2, local +Y is the nose, +Z is up."""
import bpy, math, random, sys
from math import sin, cos, pi, tau, sqrt
from mathutils import Vector
from pathlib import Path

base=Path(__file__).resolve().parent
out=base.parent/'godot_project/assets/models'
LOW = '--' in sys.argv and '--low' in sys.argv[sys.argv.index('--')+1:]

def low_samples(tag, n, m):
    # Preserve blade midribs, closed stem cross sections, and small eye rings.
    if tag == 'Botanical':
        return (3,1) if m == 2 else (6,2)
    if tag == 'BotanicalStem':
        return 2,4
    if tag == 'BotanicalLeaf':
        return 5,2
    if tag.startswith('DetailSkin_') or (tag == 'DetailBody' and n >= 32):
        return min(24, max(14, round(n/3))), 12 if m < 48 else 16
    if tag == 'DetailFin':
        return max(2,round(n/3)), max(2,round(m/6)*2)
    return min(n,max(4,round(n/3))),min(m,max(6,round(m/3)))

rng=random.Random(125)
def col(code):
    return Vector([(int(code[i:i+2],16)/255)**2.2 for i in (0,2,4)])
def mix(a,b,t):
    return a.lerp(b,max(0,min(1,t)))
def ease(t):
    t=max(0,min(1,t))
    return t*t*(3-2*t)

class Model:
    def __init__(self,name):
        self.name=name
        self.v=[]; self.c=[]; self.uv=[]; self.f=[]; self.tags=[]
    def patterned_body(self,n,m,fn,flip=True):
        # Sample while the parametric surface still has its original closure values.
        tag='DetailSkin_'+self.name
        if LOW:
            self.grid(tag,n,m,fn,flip)
            return
        size=512
        img=bpy.data.images.new(tag,width=size,height=size,float_buffer=True)
        from array import array
        pixels=array('f')
        for j in range(size):
            for i in range(size):
                pixels.extend((*fn((i+.5)/size,(j+.5)/size)[1],1.))
        img.pixels.foreach_set(pixels)
        img.update()
        img.pack()
        mat=bpy.data.materials.new(tag)
        mat.use_nodes=True
        tex=mat.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image=img
        tex.location=(-490,280)
        mat.node_tree.links.new(tex.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
        self.grid(tag,n,m,fn,flip)
    def grid(self,tag,n,m,fn,flip=False):
        if LOW:
            n,m=low_samples(tag,n,m)
        start=len(self.v)
        for i in range(n+1):
            for j in range(m+1):
                u=i/n; v=j/m
                p,c=fn(u,v)
                self.v.append(p); self.c.append(c); self.uv.append((u,v))
                if i*j:
                    k=start+i*(m+1)+j
                    f=(k-m-2,k-1,k,k-m-1)
                    self.f.append(f[::-1] if flip else f); self.tags.append(tag)
    def ellipsoid(self,center,radii,c,tag='DetailEye',n=8,m=16):
        def surface(u,v):
            a=pi*(u-.5); b=tau*v
            return (center[0]+radii[0]*cos(a)*cos(b),center[1]+radii[1]*cos(a)*sin(b),center[2]+radii[2]*sin(a)),c
        self.grid(tag,n,m,surface,True)
    def export(self,position):
        mesh=bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.v,[],self.f)
        mesh.update()
        mats=list(dict.fromkeys(self.tags))
        for tag in mats:
            mat=bpy.data.materials.get(tag) or bpy.data.materials.new(tag)
            if not mat.use_nodes:
                mat.use_nodes=True
                vc=mat.node_tree.nodes.new('ShaderNodeVertexColor')
                vc.layer_name='Color'
                vc.location=(-490,280)
                mat.node_tree.links.new(vc.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
            mesh.materials.append(mat)
        for f,tag in zip(mesh.polygons,self.tags):
            f.use_smooth=not LOW; f.material_index=mats.index(tag)
        colors=mesh.color_attributes.new(name='Color',type='FLOAT_COLOR',domain='POINT')
        colors.data.foreach_set('color',[k for c in self.c for k in (*c,1.)])
        uv=mesh.uv_layers.new()
        for loop in mesh.loops: uv.data[loop.index].uv=self.uv[loop.vertex_index]
        obj=bpy.data.objects.new(self.name,mesh)
        bpy.context.scene.collection.objects.link(obj)
        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        bpy.context.view_layer.objects.active=obj
        prefix='low_' if LOW else 'detail_'
        bpy.ops.export_scene.gltf(filepath=str(out/(prefix+self.name+'.glb')),use_selection=True,export_vertex_color='ACTIVE',export_materials='EXPORT')
        print('STUDY',self.name,len(self.f)*2)
        obj.location=position

def profile(keys,t):
    q=t*(len(keys)-1); i=min(int(q),len(keys)-2); f=q-i
    a,b,c,d=[Vector(keys[max(0,min(j,len(keys)-1))]) for j in (i-1,i,i+1,i+2)]
    return b+.5*f*(c-a+f*(2*a-5*b+4*c-d+f*(3*b-a-3*c+d)))

