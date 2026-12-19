"""A pea puffer in breeding gold, nose along +Y."""
from aquatic_mesh import *


def build():
    g = Model('puffer')
    cream, gold, olive, ink, amber, mint, white = map(
        col, ('FFFADE', 'FFBD1C', '8F9A32', '302723', 'FA8021', '43E7B9', 'FFFFFF'))
    # Longitudinal sections (y, half width, half height, midline).
    sections = [(.432,.001,.001,-.024),(.407,.082,.074,-.012),
                (.343,.149,.144,.004),(.25,.196,.199,.005),
                (.13,.213,.225,-.002),(.012,.196,.209,-.005),
                (-.108,.148,.157,.008),(-.204,.091,.092,.025),
                (-.288,.044,.044,.029),(-.35,.029,.034,.025),
                (-.366,.002,.002,.025)]
    # Spots wrap around the back. Their angular widths shrink along the belly.
    dots = [(.22,.93,.030,.23),(.142,.32,.045,.24),(.193,-.22,.022,.12),
            (.079,1.27,.051,.26),(.037,.68,.036,.18),(.056,-.09,.031,.17),
            (-.034,.23,.043,.26),(-.062,1.03,.038,.27),
            (-.117,-.17,.023,.19),(-.149,.55,.036,.34),(-.239,.17,.03,.48)]

    def body(u,v):
        y,w,h,z = profile(sections,u)
        a = tau*v
        k = sin(a)
        shade = mix(gold,olive,ease((k-.23)*1.23))
        shade = mix(cream,shade,ease((k+.51+.035*cos(25*y))*5.9))
        angle = math.asin(k)
        dist = min(((y-cy)/ry)**2 + ((angle-ca)/ra)**2 for cy,ca,ry,ra in dots)
        shade = mix(shade,ink,ease((1.3-dist)*1.53))
        return (w*cos(a),y,z+h*k),shade

    g.patterned_body(76,56,body,True)
    for s in (-1,1):
        # A dark outer bezel, iridescent iris and offset catchlights.
        g.ellipsoid((s*.135,.302,.071),(.074,.081,.082),olive)
        g.ellipsoid((s*.151,.306,.074),(.07,.073,.074),ink)
        g.ellipsoid((s*.179,.32,.076),(.05,.06,.062),mint)
        g.ellipsoid((s*.193,.328,.076),(.043,.049,.05),col('122334'))
        g.ellipsoid((s*.228,.337,.101),(.01,.013,.013),white,n=5,m=10)
        g.ellipsoid((s*.231,.343,.065),(.005,.006,.006),white,n=4,m=8)
        g.ellipsoid((s*.065,.401,.034),(.011,.009,.009),olive,n=5,m=8)

    # Tiny smiling mouth with two rounded saffron lips.
    for side in (-1,0,1):
        def lip(u,v):
            x = 2*u-1
            r = (.004 if side==0 else .009)*sin(pi*u)**.55
            return (.054*x,.44-.023*x*x+r*cos(tau*v),
                    -.033+.015*x*x+side*.010*(1-x*x)+r*sin(tau*v)), ink if not side else amber
        g.grid('DetailBody',16,8,lip,True)

    def veil(u,v):
        rib = (.5+.5*cos(tau*v*8))**3
        c = mix(gold,cream,.33+.48*rib)
        return mix(c,amber,ease((u-.78)*7))

    def tail(u,v):
        a = (v-.5)*1.37
        r = .022+.196*u
        return (.009*u*sin(4*a),-.332-r*cos(a),.025+r*sin(a)),veil(u,v)
    g.grid('DetailFin',10,40,tail)
    for s in (-1,1):
        def cheek(u,v):
            a = (v-.5)*1.85
            r = .015+.128*u
            return (s*(.19+.108*u-.025*u*u),.17-r*cos(a),
                    -.032+r*sin(a)*.69),veil(u,v)
        g.grid('DetailFin',8,24,cheek,s<0)

        def rudder(u,v):
            a = (.15+.92*v)
            return (.013*u*sin(a*3),-.12-.081*v-.135*u*sin(a),
                    .016+s*(.095-.054*v+.109*u*cos(a))),veil(u,v)
        g.grid('DetailFin',8,24,rudder,s<0)
    return g
