"""Blender 5.2. Regenerate four plant/reef LODs at their original planting anchors."""
import sys, json, struct
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from aquatic_mesh import *

bpy.ops.wm.read_factory_settings(use_empty=True)
Z = Vector((0,0,1))
def radial(a):
    return Vector((cos(a),sin(a),0))

def tube(g,path,radius,color,n=12,m=7):
    def section(u,v):
        axis=(path(min(1,u+.001))-path(max(0,u-.001))).normalized()
        x=axis.cross(Vector((1,0,0))).normalized()
        y=axis.cross(x)
        return path(u)+radius(u)*(x*cos(v*tau)+y*sin(v*tau)),color(u)
    g.grid('Foliage',n,m,section,True)

def stem(g):
    red=g.name=='ludwigia'
    def path(u):
        return Vector((.064*u+.014*sin(6*u),-.028*u+.016*sin(9*u),.88*u))
    tube(g,path,lambda u:.006-.003*u,lambda u:mix(col('496628'),col('ED7852' if red else 'BDEB56'),u),30)
    for i in range(13):
        h=.08+.076*i
        root=path(h)
        for j in range(2 if red else 4):
            angle=i*1.56+j*(pi if red else pi/2)+.21*i*i
            d=radial(angle)
            t=radial(angle+pi/2)
            length=(.123 if red else .16)*(1-.56*h**6)*rng.uniform(.8,1.14)
            if red:
                tone=mix(col('72A638'),col('D62943'),ease(h*1.28))
                tip=mix(col('D0DA55'),col('FF9473'),h)
                def blade(u,v):
                    s=v*2-1
                    w=.33*sin(pi*u)**.72*(.62+.68*u)
                    p=root+length*(d*u+t*s*w+Z*(u*(.17+.65*h)+.18*sin(pi*u)+w*(.21*s*s+.14*s)))
                    c=mix(tone,tip,.4*u+.28*abs(s)+.32*(1-abs(s))**12)
                    return p,c
                g.grid('Foliage',13,8,blade)
            else:
                # Repeated Y forks form airy fan-shaped submerged leaves.
                def twig(pos,a,L,level):
                    direction=radial(a)
                    def fan(u,v):
                        p=pos+L*(direction*u+Z*((.24+.48*h)*u+.12*u*u))
                        width=.004*(1-.92*u**3 if level==2 else 1-.32*u)
                        p+=width*(2*v-1)*(radial(a+pi/2)+Z*.55)
                        c=mix(col('166A41'),col('DEF567'),.28*h+.23*(level+u))
                        return p,c
                    g.grid('Foliage',4,1,fan)
                    if level<2:
                        for k in (-1,1):
                            twig(fan(.97,.5)[0],a+k*(.42-.18*level),L*.93,level+1)
                twig(root,angle,length*.40,0)

def ribbons(g):
    for i in range(10):
        a=i*2.4
        d,t=radial(a),radial(a+pi/2)
        h=rng.uniform(.52,.82)
        twist=rng.uniform(5.2,11)
        def blade(u,v):
            s=v*2-1
            axis=radial(a+twist*u)
            w=.018*(.68+.43*sin(pi*u))*(1-u**14)
            p=Z*h*u+d*(.014+.134*u**1.5)+t*.022*sin(6*u)+Vector((.056*u,0,0))
            p+=w*(axis*s+.24*s*s*radial(a+twist*u+pi/2))
            c=mix(col('083F38'),col('5CCA67'),u)
            return p,mix(c,col('CAFF90'),.24*s**6+.18*(1-abs(s))**8+.14*u**8)
        g.grid('Foliage',40,6,blade)

def reef(g):
    def arm(origin,a,length,width,spread,level):
        d,t=radial(a),radial(a+pi/2)
        def path(u):
            return origin+length*(Z*u+d*spread*(1-(1-u)**2)+t*.052*sin(5*u))
        def radius(u):
            return width*(1-.47*u)*sqrt(max(0,1-u**15))
        def pigment(u):
            base=mix(col('AC2446'),col('FF7157'),.32*level+.23*u)
            return mix(base,col('FFDDAC'),ease((u-.63)*2.7))
        tube(g,path,radius,pigment,12,8)
        if level<2:
            for j in range(3):
                arm(path(.34+.21*j),a+2.39*j+.81,length*rng.uniform(.44,.67),width*.56,.54,level+1)
    for i in range(5):
        arm(Vector((0,0,0)),2.4*i,.32 if not i else rng.uniform(.19,.27),.035,.07 if not i else .57,0)

for name,fn in [('cabomba',stem),('ludwigia',stem),('corkscrewval',ribbons),('coralreef',reef)]:
    g=Model(name)
    fn(g)
    prefix='asset_prop_' if name=='coralreef' else 'asset_plant_'
    raw=(out/(prefix+name+'.glb')).read_bytes()
    data=json.loads(raw[20:20+struct.unpack_from('<I',raw,12)[0]])
    bounds=data['accessors'][data['meshes'][0]['primitives'][0]['attributes']['POSITION']]
    lo,hi=bounds['min'],bounds['max']
    for k,(bottom,top) in enumerate([(lo[0],hi[0]),(-hi[2],-lo[2]),(lo[1],hi[1])]):
        a=min(p[k] for p in g.v)
        b=max(p[k] for p in g.v)
        for p in g.v:
            p[k]=bottom+(p[k]-a)*(top-bottom)/(b-a) if k==2 else p[k]*(top/b if p[k]>0 else bottom/a)
    mesh=bpy.data.meshes.new('fine_'+name)
    mesh.from_pydata(g.v,[],g.f)
    mesh.update()
    mesh.polygons.foreach_set('use_smooth',[True]*len(g.f))
    attr=mesh.color_attributes.new(name='Color',type='FLOAT_COLOR',domain='POINT')
    attr.data.foreach_set('color',[x for c in g.c for x in (*c,1.)])
    material=bpy.data.materials.new('DetailFoliage')
    material.use_nodes=True
    tree=material.node_tree
    node=tree.nodes.new('ShaderNodeVertexColor')
    node.layer_name='Color'
    tree.links.new(node.outputs['Color'],tree.nodes.get('Principled BSDF').inputs['Base Color'])
    mesh.materials.append(material)
    obj=bpy.data.objects.new(mesh.name,mesh)
    bpy.context.scene.collection.objects.link(obj)
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active=obj
    bpy.ops.export_scene.gltf(filepath=str(out/('fine_'+name+'.glb')),use_selection=True,export_vertex_color='ACTIVE')
    print(name,len(g.f)*2)
