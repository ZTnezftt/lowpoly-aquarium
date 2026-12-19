"""Banggai cardinalfish with a divided dorsal sail and pearled streamers."""
from aquatic_mesh import *


def build():
    g = Model('cardinal')
    ink, indigo, dusk, silver, pearl, amber = map(col, (
        '080D19', '1D2943', '657B99', 'CAD6DA', 'FFFFF8', 'E1AB57'))
    stations = [
        (.45,.002,.003,.018), (.416,.036,.039,.018),
        (.362,.064,.081,.016), (.294,.081,.118,.012),
        (.202,.090,.151,.005), (.104,.086,.164,.008),
        (.014,.073,.143,.016), (-.073,.052,.099,.009),
        (-.151,.029,.048,.002), (-.218,.020,.035,.004),
        (-.23,.001,.002,.004)]

    def body(u,v):
        y,w,h,z = profile(stations,u)
        a = tau*v
        z += h*sin(a)
        sheen = mix(silver, dusk, ease((sin(a)+.16)*.8))
        sheen = mix(sheen,amber,.26*ease((y-.29)*11))
        bands = max(.04-abs(y-.338-.21*z), .044-abs(y-.163+.21*z),
                    .046-abs(y+.031+.18*z))
        return (w*cos(a),y,z), mix(sheen,mix(ink,indigo,.5+.5*sin(a)),ease(.5+62*bands))
    g.patterned_body(68,36,body,True)

    # Elliptical porcelain markings follow the curved surface and fin rays.
    def spot(fn,u,v,du,dv,side):
        def disc(r,t):
            x,y,z = fn(u+du*r*cos(t*tau),v+dv*r*sin(t*tau))[0]
            return (x+side*(.0016+.001*(1-r)),y,z),pearl
        g.grid('DetailBody',1,9,disc,side<0)

    for side in (-1,1):
        for i in range(5):
            for u in (.368,.548,.61,.774):
                a = (i-2)*.33 + .11*sin(33*u)
                if u>.75 and abs(a)>.52:
                    continue
                v = a/tau if side>0 else .5-a/tau
                h = profile(stations,u)[2]
                spot(body,u,v,.010,.008/(tau*h),side)
        eye = side*.073
        g.ellipsoid((eye,.345,.044),(.024,.050,.050),ink)
        g.ellipsoid((eye*1.15,.345,.044),(.017,.042,.042),amber)
        g.ellipsoid((eye*1.25,.348,.044),(.014,.034,.034),ink)
        g.ellipsoid((eye*1.425,.359,.058),(.004,.009,.009),pearl,n=4,m=8)

        def pectoral(u,v):
            x = side*(.083+.065*u+.003*sin(tau*v*5))
            y = .217-u*(.114+.045*sin(pi*v))
            z = -.016+.03*(v-.5)+u*(.085*v-.064)
            return (x,y,z),mix(silver,dusk,.53+.34*cos(tau*v*5))
        g.grid('DetailFin',10,12,pectoral,side>0)

        def pelvic(u,v):
            y = .177-.224*u-.071*v*(1-u)
            z = -.114-.185*u**.74+.045*v*(1-u)
            return (side*(.036+.034*u),y,z), mix(ink,silver,(1-v)**7)
        g.grid('DetailFin',14,8,pelvic,side<0)

    def sail(root,edge,flip):
        def fin(u,v):
            y0,z0 = profile(root,v)
            y1,z1 = profile(edge,v)
            x = .004*u*sin(tau*v*7)
            c = mix(ink,dusk,.46*(1-cos(tau*v*7)))
            c = mix(c,ink,ease((.28-v)*10))
            c = mix(c,silver,.75*((1-v)**28+u**24))
            return (x,y0+u*(y1-y0),z0+u*(z1-z0)),c
        g.grid('DetailFin',18,18,fin,flip)
        for side in (-1,1):
            for i in range(5):
                spot(fin,.16+.165*i,.17,.039,.044,side)
            for i in range(3):
                spot(fin,.23+.23*i,.49,.043,.04,side)

    sail([(.154,.144),(.096,.135),(.036,.115)],
         [(.042,.328),(.052,.235),(.04,.176),(.009,.143)],False)
    for sign in (-1,1):
        def mirror(points):
            return [(y,z*sign) for y,z in points]
        sail(mirror([(.039,.117),(-.047,.082),(-.131,.042)]),
             mirror([(-.31,.252),(-.19,.155),(-.155,.1),(-.145,.055)]),sign<0)
        sail(mirror([(-.197,.027),(-.194,.015),(-.203,0)]),
             mirror([(-.55,.207),(-.43,.104),(-.362,.051),(-.318,0)]),sign<0)
    return g
