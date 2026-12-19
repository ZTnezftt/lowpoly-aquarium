"""Mandarin dragonet with paired fans and a pennant-like first dorsal."""
from aquatic_mesh import *


def build():
    fish = Model('mandarin')
    midnight, blue, mint, orange, honey, pale = map(
        col, ('081734', '0350A5', '06F9E7', 'FA4810', 'FFAB12', 'FFE6A4'))
    keys = [
        (.45, .011, .011, -.032), (.41, .052, .051, -.014),
        (.35, .089, .095, .004), (.26, .115, .119, .009),
        (.16, .111, .117, .007), (.05, .097, .101, .003),
        (-.07, .076, .082, -.003), (-.18, .052, .056, -.007),
        (-.255, .032, .038, -.008), (-.30, .026, .029, -.005)]

    def body(u, v):
        y, w, h, z = profile(keys, u)
        a = tau*v
        t = sin(a)
        x = w*cos(a)
        # Flowing contours wrap the shoulders, then split around the flank.
        p = 23*u + 2.7*t + 1.4*sin(9*u+4*t)
        q = 6*t + 2*sin(13*u) + 1.7*cos(5*t+7*u)
        line = abs(sin(p) + .73*cos(q))
        c = mix(blue, mint, ease((line-.8)*2))
        c = mix(c, midnight, ease((.84-line)*4))
        c = mix(c, mix(orange, honey, ease(.5-t)), ease((.57-line)*3.7))
        c = mix(c, pale, ease((-t-.67)*3))
        return (x, y, z+h*t), c

    fish.patterned_body( 72, 44, body, True)
    fish.ellipsoid((0, .444, -.034), (.028, .012, .013), honey, 'DetailBody')
    fish.ellipsoid((0, .455, -.035), (.021, .003, .003), midnight)

    def fan(u, v, rays):
        rib = (.5+.5*cos(tau*v*rays))**3
        c = mix(blue, orange, ease(.45+.57*sin(15*u+6*v)))
        c = mix(c, honey, rib*.82)
        c = mix(c, midnight, ease((u-.73)*7))
        return mix(c, mint, ease((u-.89)*10))

    for side in (-1, 1):
        for x, radius, color in [(.065, .043, midnight), (.081, .035, honey),
                                  (.094, .026, mint), (.101, .021, midnight)]:
            fish.ellipsoid((side*x, .321, .078), (radius*.71, radius, radius), color)
        fish.ellipsoid((side*.115, .328, .088), (.005, .006, .006), col('FFFFFF'))

        def wing(u, v):
            a = 2.22*v-1.22
            r = u*(.216+.011*cos(tau*v*7))
            return (side*(.092+.126*u+.026*sin(pi*u)), .204-r*cos(a),
                    -.027+r*.63*sin(a)-.035*u), fan(u, v, 7)
        fish.grid('DetailFin', 13, 28, wing, side < 0)

        def foot(u, v):
            return (side*(.045+u*(.056+.085*v)), .175-u*(.195-.05*v),
                    -.078-.071*u+.016*sin(pi*v)), fan(u, v, 3)
        fish.grid('DetailFin', 10, 12, foot, side > 0)

    def tail(u, v):
        a = (v-.5)*1.96
        r = (.284+.005*cos(tau*v*9))*u
        return (.009*sin(9*a)*u, -.266-r*cos(a),
                -.005+.048*(v-.5)+.56*r*sin(a)), fan(u, v, 9)
    fish.grid('DetailFin', 16, 36, tail)

    for start, span, high, base in [(.184, .178, .178, .084),
                                    (-.002, .228, .106, .07),
                                    (-.004, .196, -.072, -.07)]:
        def sail(u, v):
            peak = .12+.91*sin(pi*v)**.72
            if start > .1:
                peak += .82*math.exp(-((v-.125)/.067)**2)
            z = base*(1-.53*v)+high*u*peak
            return (.009*u*sin(14*v), start-span*v-.078*u, z), fan(u, v, 6)
        fish.grid('DetailFin', 12, 24, sail, high < 0)
    return fish
