"""Longfin bannerfish, Heniochus acuminatus."""
from aquatic_mesh import *


def build():
    g = Model('bannerfish')
    ink, slate, silk, pearl, gold, sun = map(col, (
        '101324', '26304C', 'C0D8E1', 'FFFFF1', 'FF9007', 'FFE728'))
    # Longitudinal station, half breadth, half depth, spine offset.
    stations = [
        (-.442,.009,.008,-.096), (-.395,.023,.030,-.084),
        (-.323,.048,.088,-.047), (-.254,.070,.157,-.009),
        (-.166,.088,.228,.012), (-.066,.093,.281,.025),
        (.018,.087,.274,.021), (.121,.069,.219,.006),
        (.219,.044,.133,.003), (.304,.026,.047,.008),
        (.362,.015,.031,.014), (.368,.003,.004,.014)]

    def stripes(s, z):
        white = mix(silk, pearl, .68+.29*cos(z*10))
        black = mix(ink, slate, .45+.38*sin(12*z))
        mask = max(.077-abs(s+.267+.39*z), .086-abs(s-.057+.53*z))
        c = mix(white, black, ease(.5+mask*52))
        return mix(c, mix(gold,sun,.68), ease((s+.53*z-.241)*28))

    def body(u,v):
        s,w,h,z = profile(stations,u)
        a = tau*v
        z += h*sin(a)
        return (w*cos(a),-s,z), stripes(s,z)
    g.patterned_body(78,44,body,True)

    # A ribbon grows from the fourth dorsal spine and arches aft.
    def streamer(u,v):
        a = v-.5
        w = .094*(1-u)**1.6+.003
        s = -.072+.603*u**1.65+w*a
        z = .247+.293*sin(u*2.28)-w*a*1.32*u
        x = .024*sin(u*7)*u+.004*sin(v*tau*3)*(1-u)
        c = mix(silk, pearl, .66+.28*cos(v*tau*3))
        return (x,-s,z), mix(slate,c,ease((u-.035)*10))
    g.grid('DetailFin',36,10,streamer)

    for side in (-1,1):
        def sail(u,v):
            s,w,h,z = profile(stations,.42+.405*v)
            s += u*(.047+.135*sin(v*pi)**.72)
            z += side*(.88*h+u*(.034+.087*sin(pi*v)**.9))
            c = stripes(s,z)
            if side > 0:
                c = mix(c,mix(gold,sun,.25+.72*u),ease((s+.56*z-.14)*18))
            c = mix(c,pearl,.22*u*(.5+.5*cos(36*pi*v))+.52*u**14)
            return (.004*sin(36*pi*v)*u,-s,z), c
        g.grid('DetailFin',12,48,sail,side<0)

        def chest(u,v):
            a = v-.5
            s = -.207+(.182-.06*a*a)*u
            z = -.036+(.016+.128*u)*a-.049*u
            c = mix(gold,sun,.4+.35*u+.14*cos(16*pi*v))
            return (side*(.069+.079*u),-s,z),mix(c,pearl,u**6)
        g.grid('DetailFin',8,24,chest,side>0)
        def pelvic(u,v):
            return (side*(.025+.017*u),.188-.108*u-.072*v*(1-u),
                    -.174-.135*u),mix(ink,silk,v**7)
        g.grid('DetailFin',6,6,pelvic)

        for x,r,c in [(.059,.038,ink),(.066,.031,gold),(.071,.026,ink)]:
            g.ellipsoid((side*x,.277,-.006),(.012,r,r),c,n=7,m=14)
        g.ellipsoid((side*.082,.284,.003),(.003,.006,.006),pearl,n=5,m=8)
        g.ellipsoid((0,.442,-.096+side*.005),(.015,.008,.004),silk,'DetailBody',5,10)

    def tail(u,v):
        a = 2*v-1
        s = .327+(.201+.021*a*a+.003*cos(v*32*pi))*u
        z = .012+a*(.025+.097*u)
        c = mix(gold,sun,.36+.47*u+.14*cos(v*32*pi))
        return (.007*u*sin(5*pi*v),-s,z),mix(c,pearl,.82*u**9)
    g.grid('DetailFin',11,48,tail)
    return g
