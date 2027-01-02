#!/usr/bin/env python3
"""Archipic pictograms: every new tag icon, as small drawing recipes.

The grid is 28 x 28 and one unit is one point in the app. The rules below were measured
from Apple's filled symbols at the size the app uses them (21 pt):

  L   1.8   every line, always with round ends
  G   1.5   every gap between two parts, and every cut
  RC  2.8   corner of a container (the rounded square or rectangle)
  RP  0.8   corner of a part
  Containers are 19.5 square. Buildings and figures are 22 to 24 high.

Steps run in order, like cutting card, and build.py merges them into ONE filled outline:

  b(d, r)   add a shape, its outer corners rounded to r
  a(d)      add a shape exactly as drawn      l(d)      add a line
  over(d)   add a shape with a gap around it  s(w, d)   add a line of another width
  c(d)      cut a shape                       x(d)      cut a gap line, square ends
  cg(g, d)  cut a shape grown by g            xr(d)     cut a gap line, round ends
  k(d)      keep only what is inside d
"""
import math
import pathops
from fontTools.svgLib.path import parse_path
from fontTools.pens.transformPen import TransformPen
from fontTools.misc.transform import Transform

L, G, RC, RP = 1.8, 1.5, 2.8, .8

def P(d):
    if isinstance(d, pathops.Path): return d
    p = pathops.Path(); parse_path(d, p.getPen(glyphSet=None)); return p
def turn(d, deg, cx=14, cy=14):
    p = pathops.Path()
    t = Transform().translate(cx, cy).rotate(math.radians(deg)).translate(-cx, -cy)
    src = P(d); src.draw(TransformPen(p.getPen(glyphSet=None), t)); return p
def R(x, y, w, h, r=0):
    r = min(r, w / 2, h / 2)
    if not r: return f"M{x} {y}H{x+w}V{y+h}H{x}Z"
    return (f"M{x+r} {y}H{x+w-r}A{r} {r} 0 0 1 {x+w} {y+r}V{y+h-r}A{r} {r} 0 0 1 {x+w-r} {y+h}"
            f"H{x+r}A{r} {r} 0 0 1 {x} {y+h-r}V{y+r}A{r} {r} 0 0 1 {x+r} {y}Z")
def E(x, y, rx, ry): return f"M{x-rx} {y}A{rx} {ry} 0 1 1 {x+rx} {y}A{rx} {ry} 0 1 1 {x-rx} {y}Z"
def C(x, y, r): return E(x, y, r, r)
def arch(x, top, w, bottom):
    r = w / 2
    return f"M{x} {bottom}V{top+r}A{r} {r} 0 0 1 {x+w} {top+r}V{bottom}Z"

def _stroked(d, w, round_=True):
    p = pathops.Path(P(d))
    p.stroke(w, pathops.LineCap.ROUND_CAP if round_ else pathops.LineCap.BUTT_CAP,
             pathops.LineJoin.ROUND_JOIN if round_ else pathops.LineJoin.MITER_JOIN, 4)
    p.convertConicsToQuads(); p.simplify(fix_winding=True); return p
def _op(a_, b, o): return pathops.op(a_, b, o, fix_winding=True)
U, D, I = pathops.PathOp.UNION, pathops.PathOp.DIFFERENCE, pathops.PathOp.INTERSECTION
def _grow(d, g): return _op(P(d), _stroked(d, g * 2), U)

def _shrink(d, g): return _op(P(d), _stroked(d, g * 2), D)
def _round(d, r):  return _grow(_shrink(d, r), r)
def b(d, r=RP): return (U, _round(d, r))
def a(d):     return (U, P(d))
def s(w, d):  return (U, _stroked(d, w))
def l(d):     return s(L, d)
def c(d):     return (D, P(d))
def cg(g, d): return (D, _grow(d, g))
def over(d, r=RP): return [cg(G, d), b(d, r)]
def x(d, w=G):  return (D, _stroked(d, w, False))
def xr(d, w=G): return (D, _stroked(d, w))
def k(d):     return (I, P(d))

def merge(steps):
    p = pathops.Path()
    for o, q in steps: p = _op(p, q, o)
    p.convertConicsToQuads(); return p

SQ = R(4.25, 4.25, 19.5, 19.5, RC)              # the container
def many(fn, ds): return [fn(d) for d in ds]
def union(*ds):
    p = pathops.Path()
    for d in ds: p = _op(p, P(d), U)
    return p

def herringbone():
    out, w, n = [], 6.2, 18.6
    for i in range(-4, 6):
        for j in range(-3, 4):
            ox, oy = i * w + j * n, i * w - j * n
            out.append(a(turn(R(14 + ox + G/2, 14 + oy + G/2, n - G, w - G), 45)))
            out.append(a(turn(R(14 + ox + n + G/2, 14 + oy + G/2 - n + w, w - G, n - G), 45)))
    return out
def paving():
    vy, out = -24, [b("M8 5.5H20L25.4 23H2.6Z", 1), x("M0 10.4H28M0 16.2H28")]
    for (y0, y1), xs in {(4, 10.4): (-3.4, 3.4), (10.4, 16.2): (0,), (16.2, 24): (-4.9, 4.9)}.items():
        for v in xs:
            px = lambda y: 14 + v * (y - vy) / (16 - vy)
            out.append(x(f"M{px(y0)} {y0}L{px(y1)} {y1}"))
    return out
def wave(y, x0=2.9, n=3, p=7.4, h=1.7):
    d = f"M{x0} {y}"
    for i in range(n):
        q = x0 + i * p
        d += f"C{q+p*.18:.2f} {y-h} {q+p*.32:.2f} {y-h} {q+p*.5:.2f} {y}S{q+p*.82:.2f} {y+h} {q+p:.2f} {y}"
    return d

def small(steps_, k_, cx, cy):
    """The same drawing at k_ times the size, around (cx, cy)."""
    p = pathops.Path(); merge(steps_).draw(TransformPen(p.getPen(glyphSet=None), Transform().translate(cx, cy).scale(k_).translate(-cx, -cy)))
    return [(U, p)]
def figure(x0, t):
    """A standing person in the proportions of Apple's figures: 22.8 high, arms 1.8 and legs 2.1 thick, slits .7."""
    sh = f"M{x0-4.9} {t+9.5}V{t+9.2}A3.5 3.5 0 0 1 {x0-1.4} {t+5.7}H{x0+1.4}A3.5 3.5 0 0 1 {x0+4.9} {t+9.2}V{t+9.5}Z"
    return [a(C(x0, t + 2.25, 2.25)), a(sh), a(R(x0 - 2.45, t + 6, 4.9, 8)), l(f"M{x0-4} {t+9.4}V{t+14}M{x0+4} {t+9.4}V{t+14}"),
            s(2.1, f"M{x0-1.4} {t+13}V{t+21.75}M{x0+1.4} {t+13}V{t+21.75}")]


ICONS = {
  # ---- building types
  "civic": [b("M14 1.8L21 7.3H7Z", .8), b(union(R(1.8, 13.4, 24.4, 12, 1.8), R(8.6, 8.8, 10.8, 16.6)), 1), c(C(14, 13.2, 2.2)), c(R(11.9, 18.9, 4.2, 4.9, .6)),
            c(R(4.6, 16.8, 2.6, 4, .5)), c(R(20.8, 16.8, 2.6, 4, .5))],
  "heritage": [b("M3.4 2.8H8V6.2H11.5V2.8H16.5V6.2H20V2.8H24.6V11.2H3.4Z", 1), b(R(5.2, 12.7, 17.6, 12.5), 1.2), c(arch(11.4, 16.4, 5.2, 23.6))],
  "industrial": [b("M1.8 25V13.6L8.6 8.8V13.6L15.4 8.8V13.6H18.6L19.4 3H24.2L26.2 25Z", 1.2), *many(c, [R(5.6, 17, 3.2, 3.8, .5), R(11.4, 17, 3.2, 3.8, .5), R(17.2, 17, 3.2, 3.8, .5)])],
  # ---- concepts
  "space": [a(SQ), c(R(10, 10, 8, 8, .6)), x("M2 2L11 11M26 2L17 11M2 26L11 17M26 26L17 17")],
  "scale": [*figure(8.4, 2.6), a(R(16.4, 2.6, 7.6, 22.8, 1.9)), xr("M16 7H19.6M16 10.5H18.6M16 14H19.6M16 17.5H18.6M16 21H19.6", 1.1)],
  # ---- rooms
  "atrium": [b("M14 2.4L26 11.2V25H2V11.2Z", 1.6), c(arch(6.4, 9.2, 15.2, 26)), a(C(14, 15.8, 4.9)), l("M14 18V24.1"), ],
  "shopwindow": [a(R(2, 4.6, 24, 15.6, RC)), c(C(14, 8, 1.6)), c(_round("M12 10.6H16L15.5 13.2L17.7 18.2H10.3L12.5 13.2Z", .3)), a(R(2, 21.7, 24, 2.2, 1.1))],
  "counter": [a(C(14, 5.8, 2.7)), b("M8 14.1C8 11.4 10.6 10 14 10S20 11.4 20 14.1Z", .6), a(R(2.2, 15.6, 23.6, 2.4, 1.2)), b("M4.4 19.5H23.6V24.4H4.4Z", RP)],
  "chapel": [l("M14 1.9V8M11.4 4.3H16.6"), l("M3.4 16.6L14 8.2L24.6 16.6"), b("M14 11.5L22 17.9V25.4H6V17.9Z", 1.6), c(R(12, 18.9, 4, 4.9, .6))],
  "bridge": [l("M2.9 7.9H25.1"), b(R(2, 10.3, 24, 10.6)), c(arch(4.4, 13.4, 8.4, 22)), c(arch(15.2, 13.4, 8.4, 22))],
  "tunnel": [b(arch(3, 4, 22, 24), .8), c(arch(7.4, 8.4, 13.2, 25)), b("M12.9 15.4H15.1L17.4 24H10.6Z", .5)],
  "dam": [b("M13.6 4.4H17L24.6 24H13.6Z"), *many(l, [wave(y, 2.9, 1, 8) for y in (8.6, 14.4, 20.2)])],
  # ---- element categories
  "envelope": [l("M3.2 24.2V12.1L14 3.3L24.8 12.1V24.2Z"), b("M14 7L21.6 13.2V21H6.4V13.2Z", 1)],
  # ---- elements: structure
  "wall": [b("M3 6.8L18.5 14.8V26L3 18Z", .9), b("M3.9 5L7.6 3.1L23.6 11.3L19.9 13.2Z", .5), b("M20 14.9L24.6 12.5V23.7L20 26Z", .8)],
  "column": [b(union(R(5.4, 2.6, 17.2, 3.6, 1.3), "M7.4 6H20.6L18.6 9.4H9.4Z", R(8.8, 8, 10.4, 12.6)), .8), xr("M12.3 11.4V17.8M15.7 11.4V17.8", 1.3), a(R(5.4, 22.1, 17.2, 3.3, 1.3))],
  "beam": [b("M2.4 9.4L17.6 17.3V24.6L2.4 16.7Z", .9), b("M2.9 7.3L8.4 4.5L24.4 12.8L18.9 15.6Z", .6), b("M19.1 17.3L25.8 13.9V21.2L19.1 24.6Z", .9)],
  "slab": [b("M14 5.4L25 11.2L14 17L3 11.2Z", 1), b("M3 13.9L13.25 19.3V23.6L3 18.2Z", .7), b("M25 13.9L14.75 19.3V23.6L25 18.2Z", .7)],
  "frame": [s(3.6, "M5 23V11.2L14 5L23 11.2V23")],
  # vertical
  "stair": [b("M3.4 23.8V18.8H8.5V13.9H13.6V9H18.7V4.2H24.6V11L12 23.8Z")],
  "railing": [a(R(2.2, 5.6, 23.6, 2.4, 1.2)), *[a(R(3.9 + 4.6*i, 7, L, 14)) for i in range(5)], a(R(2.2, 20.6, 23.6, L, .9))],
  "escalator": [s(3.8, "M4 23.6H9.4L20.2 13.4H24"), *small(figure(8.4, 2.4), .74, 8.4, 2.4)],
  # opening
  # envelope
  "roof": [b("M14 3.4L26.6 14.6H1.4Z", 1.2), b("M5 16.1H23V24.6H5Z", 1.6), c(R(7.4, 14, 13.2, 8.2, .5))],
  "facade": [a(R(3, 4, 22, 2.4, 1.2)), b(R(4.8, 7.9, 18.4, 16.4)), *[c(R(7.1 + 5.2*i, 10.4, 3.4, 3.8, .5)) for i in range(3)], *[c(arch(7.1 + 5.2*i, 16.4, 3.4, 24.4)) for i in range(3)]],
  "soffit": [b("M2.6 4H25.4V9H9.4V24H2.6Z", 1.2), l("M17.6 22.9V12.8M13.8 16.3L17.6 12.5L21.4 16.3")],
  # finish
  "cladding": [*[b(f"M6.2 {4.25+5.25*i}H24V{8+5.25*i}H4Z", .6) for i in range(4)]],
  "render": [b("M2.4 25.6L6.2 10.2L17.8 21.8Z", 1.3), s(2, "M11.6 16.4L16.6 15.6L17.4 11.2"), s(4.6, "M18.8 9.2L23 5")],
  "flooring": [*herringbone(), k(SQ)],
  # detail
  "profile": [b("M4.6 4.6H23.4V10.6H19.8V8.2H8.2V19.8H19.8V17.4H23.4V23.4H4.6Z", 1.3)],
  "trim": [b("M4 24V4.2H24V24H19.4V8.8H8.6V24Z"), x("M2 2.2L10 10.2M26 2.2L18 10.2"), b(R(10.3, 10.4, 7.4, 13.6))],
  # service
  # product
  # ornament
  "cornice": [a(R(2.4, 4.4, 23.2, 3.2, 1.1)), b("M4.8 9.1H23.2L21.6 12.2H6.4Z", .6), *[a(R(6.4 + 4.27*i, 13.7, 2.4, 3.2, .5)) for i in range(4)], b(R(6.4, 18.4, 15.2, 5.4))],
  "moulding": [b("M4.6 4.2H23.4V8C16.8 8 18.8 14.4 13.6 16C10.4 17 9.8 19.6 9.8 23.8H4.6Z")],
  "frieze": [a(R(2, 5.2, 24, 17.6, RC)), xr("M5.4 18.4V9.6H12.9V15.2H9M16 18.4V9.6H23.2V15.2H19.6", 1.6)],
  # landscape
  "paving": paving(),
  "fence": [*[b(f"M{3.1+5.8*i} 23.8V8.4L{5.3+5.8*i} 5L{7.5+5.8*i} 8.4V23.8Z", .7) for i in range(4)], a(R(2, 11.4, 24, L, .9)), a(R(2, 18, 24, L, .9))],
  "bench": [a(R(3, 5.8, 22, 2.7, 1)), a(R(3, 10, 22, 2.7, 1)), l("M6.6 8V16M21.4 8V16"), a(R(2.2, 15, 23.6, 2.7, 1.1)), l("M5.8 17V22.5M22.2 17V22.5")],
  # ---- materials, one container each
  "concrete": [a(SQ), *many(c, [C(8.6, 8.8, 1.4), C(19.2, 11.4, 1.4), C(9.8, 19.2, 1.4), C(19, 19.8, 1)]), *many(c, [_round("M11.8 14.6L14.2 10.8L15.9 14.8Z", .3), _round("M13 20.8L14.2 17.4L16.5 20Z", .3)])],
  "brick": [a(SQ), x("M0 9.2H28M0 14H28M0 18.8H28M14 0V9.2M9.2 9.2V14M18.8 9.2V14M14 14V18.8M9.2 18.8V28M18.8 18.8V28")],
  "stone": [a(SQ), x("M2 11.6L11.4 10.4L17.2 12.2L26 10.6M11.4 10.4L12.8 2M2 18.2L9.6 17.4L15 18.8L26 17.2M17.2 12.2L15 18.8M9.6 17.4L8.4 11M15 18.8L15.8 26")],
  "timber": [st for cx, cy in ((14, 7.9), (7.7, 19), (20.3, 19)) for st in (a(C(cx, cy, 5.7)), c(C(cx, cy, 3.5)), a(C(cx, cy, 2.4)))],
  "metal": [b("M5 4.6H23V8.8H16.6V19.2H23V23.4H5V19.2H11.4V8.8H5Z", .9)],
  "glass": [a(R(5.6, 3.6, 16.8, 20.8, RC)), xr("M10 14.4L16.4 8M10 19.8L18.8 11")],
  # ---- graphic
  "plan": [s(2.4, "M16.4 23.4H23.4V4.6H4.6V23.4H8.4"), s(2, "M13.6 5V11.6M17.6 14H23M8.4 23V16.4A7 7 0 0 1 15.4 23.2")],
  "geometric": [b("M14 3.8L19 12.2H9Z", .9), a(C(8.2, 19.2, 5.2)), a(R(15, 14, 10, 10, 1.6))],
  # ---- tags whose Apple symbol is thinner or busier than the rest
  "infrastructure": [b("M10.2 4.6H17.8L25.2 23.6H2.8Z", 1), xr("M14 7.4V8.6M14 12.6V14.8M14 18.8V21")],
}
