"""Royal gramma, Gramma loreto."""
from aquatic_mesh import *


def build():
    g = Model('gramma')
    violet, grape, orchid, ink, amber, gold, lemon, pearl = map(col, (
        '7924D1', '391681', 'E662EE', '150F30', 'F88B08', 'FFCB0B', 'FFED65', 'FFF7D0'))
    # Station, half breadth, half depth and spine elevation.
    shape = [(.450,.001,.002,.009), (.426,.040,.042,.005),
             (.363,.068,.086,.005), (.286,.084,.116,.002),
             (.179,.092,.130,0), (.056,.088,.127,.004),
             (-.062,.072,.111,.007), (-.174,.049,.084,.007),
             (-.263,.032,.049,.004), (-.329,.025,.043,.005),
             (-.353,.001,.002,.005)]

    def body(u, v):
        y, w, h, z = profile(shape, u)
        a = tau*v
        t = sin(a)
        z += h*t
        purple = mix(mix(orchid, violet, ease(t+.88)), grape, ease(t*.84))
        yellow = mix(mix(lemon, gold, ease(t+.93)), amber, ease(t*.92))
        # A staggered field of gold and purple scales along the colour break.
        edge = y + .033 + .037*t + .01*sin(22*t)
        stipple = cos(y*151 + 2*sin(12*t))*cos(16*a)
        c = mix(purple, yellow, ease(.5 - 28*edge + 2.9*stipple*ease(1-abs(edge)*6)))
        if y > .24:
            line = z - .026 - (y-.352)*.52
            c = mix(c, ink, .91*ease(1.6-abs(line)*76))
            for d in (.030, -.035):
                c = mix(c, gold, ease(1.32-abs(line-d)*92)*ease((y-.24)*17))
            c = mix(c, ink, ease((y-.389)*30)*ease(1.3-abs(z-.007)*100))
        return (w*cos(a), y, z), c

    g.patterned_body( 84, 40, body, True)
    for side in (-1, 1):
        for x, radius, colour in [(.064,.036,ink), (.071,.031,gold), (.078,.024,ink)]:
            g.ellipsoid((side*x,.352,.026), (.014,radius,radius), colour, n=7,m=16)
        g.ellipsoid((side*.092,.360,.036), (.003,.006,.006), pearl, n=5,m=8)

        def paired(u, v):
            span = .117 - .027*(2*v-1)**2
            return (side*(.076+.065*u+.013*sin(pi*u)), .236-u*span,
                    -.018-.038*u+(.021+.046*u)*(v-.5)*2), mix(violet, orchid, u*.85)
        g.grid('DetailFin', 10, 18, paired, side > 0)

        def pelvic(u, v):
            return (side*(.036+.031*u), .194-.135*u-.036*v*(1-u),
                    -.086-.108*u+.025*v), mix(grape,orchid,v)
        g.grid('DetailFin', 7, 8, pelvic, side > 0)

    for side in (1, -1):
        def crest(u, v):
            station = (.33 if side > 0 else .52)
            y,w,h,z = profile(shape, station+(.84-station)*v)
            y -= u*(.045+.042*v)
            height = (.101 if side > 0 else .079)*sin(pi*v)**.4
            z += side*(h*.83 + u*height*(1+.045*cos(tau*15*v)))
            c = mix(violet, gold, ease(.48-y*8))
            c = mix(c, orchid if y > .02 else lemon, u**4)
            if side > 0:
                r = sqrt((y-.131)**2+(z-.169)**2)
                c = mix(c, pearl, ease((.041-r)*135))
                c = mix(c, ink, ease((.031-r)*180))
            return (.005*u*sin(13*v), y, z), c
        g.grid('DetailFin', 14, 64 if side > 0 else 30, crest, side < 0)

    def caudal(u, v):
        a = (2*v-1)*.71
        c = mix(amber, gold, ease(2*u))
        c = mix(c, lemon, u**3 + .12*sin(14*tau*v)**2)
        return (.009*u*sin(9*v), -.307-.243*u*cos(a), .005+(.053+.153*u)*sin(a)), c
    g.grid('DetailFin', 14, 32, caudal, True)
    return g
