#!/usr/bin/env python3
"""Archipic pictograms: every new tag icon, as small drawing recipes.

The grid is 28 x 28 and one unit is one point in the app. The rules below were measured
from Apple's filled symbols at the size the app uses them (21 pt):

  L   1.8   every line, always with round ends
  G   1.5   every gap between two parts, and every cut
  RC  2.8   corner of a container (the rounded square or rectangle)
  RP  0.8   corner of a part
  Containers are 19.5 square. Nothing is wider than 24 or taller than 22.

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
    out, w, n = [], 5.1, 15.3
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

petal = "M14 13C11.9 11.3 11 9.4 11.3 7.2C11.6 5 12.7 3.6 14 3.6C15.3 3.6 16.4 5 16.7 7.2C17 9.4 16.1 11.3 14 13Z"
lotus = "M14 6.2C17.2 9.2 18.4 12.2 18.4 14.6C18.4 17.2 16.8 19.3 14 20.4C11.2 19.3 9.6 17.2 9.6 14.6C9.6 12.2 10.8 9.2 14 6.2Z"
blade = "M14 13C11.6 12.2 10.6 9.9 11.4 7.7C13.6 6.7 16.5 7.7 16.8 9.6C15.6 10.3 15.2 11.4 14 13Z"
star  = union(R(9.1, 9.1, 9.8, 9.8), turn(R(9.1, 9.1, 9.8, 9.8), 45))
tower = "M14 3L19 5.7V16.6L14 19.3L9 16.6V5.7Z"
steps = "M3 25V19.5H8.9V14.6H13.8V9.7H18.7V4H25V25Z"

ICONS = {
  # ---- building types
  "civic": [b("M14 2.8L19 6.6H9Z", .7), b(union(R(3, 14.2, 22, 10.3, 2), R(9.7, 8.1, 8.6, 16.4))), c(C(14, 12, 1.9)), c(R(12.3, 18, 3.4, 4.9, .5)),
            c(R(5.9, 17.4, 2.3, 3.4, .5)), c(R(19.8, 17.4, 2.3, 3.4, .5))],
  "hospitality": [b("M4 19.4A10 10 0 0 1 24 19.4Z", .6), a(R(2.2, 20.9, 23.6, 2.4, 1.2)), a(R(11.1, 4.9, 5.8, 2.2, 1.1)), a(R(13.1, 6.4, L, 4)), xr("M8 16.4A6.4 6.4 0 0 1 11.6 12.6")],
  "heritage": [b("M4.8 4H8.9V6.9H11.9V4H16.1V6.9H19.1V4H23.2V11H4.8Z"), b(R(6.6, 12.5, 14.8, 12)), c(arch(11.8, 16.4, 4.4, 24.6))],
  "industrial": [b("M2.8 24V13L9 8.8V13L15.2 8.8V13H19L19.6 4.4H23.4L25.2 24Z", .9), *many(c, [R(6, 16.6, 2.8, 3.4, .5), R(11.2, 16.6, 2.8, 3.4, .5), R(16.4, 16.6, 2.8, 3.4, .5)])],
  # ---- concepts
  "space": [a(SQ), c(R(10, 10, 8, 8, .6)), x("M2 2L11 11M26 2L17 11M2 26L11 17M26 26L17 17")],
  "materiality": [a(R(4.25, 4.25, 9, 9, 2)), l("M15.65 5.15H22.85M15.65 8.75H22.85M15.65 12.35H22.85"),
                  *[a(C(6.3 + 4.9*i, 16.8 + 4.9*j, 2.05)) for i in range(2) for j in range(2)], a(R(14.75, 14.75, 9, 9, 2)), x("M13 22.4L22.4 13M16.1 25.5L25.5 16.1")],
  "structure": [b("M14 3.2L25 8.7L14 14.2L3 8.7Z", 1), l("M4.9 12.3V17.3M14 16.6V21.6M23.1 12.3V17.3M3.9 19.9L14 24.8L24.1 19.9")],
  "scale": [a(C(8.8, 6, 2.5)), b(union(R(5, 9.7, 7.6, 8.2, 2.3), R(6.4, 12, 4.8, 12.5, 1.2))), l("M17.4 4.4H23.4M20.4 4.4V23.6M17.4 23.6H23.4M18.2 14H20.4")],
  # ---- rooms
  "outdoor": [b("M3.4 13.2C3.9 7.9 8.5 4.4 14 4.4S24.1 7.9 24.6 13.2Z", .9), x("M10 13.6C10.2 10 11.6 7 14 4M18 13.6C17.8 10 16.4 7 14 4", 1.2), l("M14 13V23.6"), a(R(6.6, 16.6, 14.8, 2.2, 1.1)), l("M9.6 23.6H18.4")],
  "hall": [l("M4.9 24V12.5A9.1 9.1 0 0 1 23.1 12.5V24"), b(arch(7.3, 5.8, 13.4, 24.9), .6), (D, P(R(13.25, 5.4, G, 20))), c(C(11.2, 16.4, .95)), c(C(16.8, 16.4, .95))],
  "kitchen": [a(R(12, 4.6, 4, 2.4, 1.1)), b("M5.6 10.6C6 8 9 6.9 14 6.9S22 8 22.4 10.6Z", .6), b("M5 12.1H23V18.8A4.4 4.4 0 0 1 18.6 23.2H9.4A4.4 4.4 0 0 1 5 18.8Z", .5), l("M3 15.2H5.4M22.6 15.2H25")],
  "lounge": [a(R(6.6, 4.6, 14.8, 14, 2.8)), cg(G, union(R(3, 10.6, 5, 9, 2.2), R(20, 10.6, 5, 9, 2.2), R(3, 16.6, 22, 5.8, 2))),
             a(union(R(3, 10.6, 5, 11.8, 2.2), R(20, 10.6, 5, 11.8, 2.2), R(3, 16.6, 22, 5.8, 2))), a(R(5.2, 21.6, 2.1, 2.8, .8)), a(R(20.7, 21.6, 2.1, 2.8, .8))],
  "atrium": [l("M3.2 12L14 4.1L24.8 12M5.9 13.4V23.1M22.1 13.4V23.1M3.2 23.1H24.8"), a(C(14, 13.4, 4.7)), l("M14 15V22.6")],
  "shopwindow": [a(R(2, 4.6, 24, 15.6, RC)), c(C(14, 8, 1.6)), c(_round("M12 10.6H16L15.5 13.2L17.7 18.2H10.3L12.5 13.2Z", .3)), a(R(2, 21.7, 24, 2.2, 1.1))],
  "counter": [a(C(14, 5.8, 2.7)), b("M8 14.1C8 11.4 10.6 10 14 10S20 11.4 20 14.1Z", .6), a(R(2.2, 15.6, 23.6, 2.4, 1.2)), b("M4.4 19.5H23.6V24.4H4.4Z", RP)],
  "chapel": [l("M14 2.6V7.6M11.7 4.6H16.3"), l("M4.6 15.6L14 8.6L23.4 15.6"), b("M14 12L21.2 17.3V24.6H6.8V17.3Z", 1), c(R(12.3, 18.4, 3.4, 4.6, 1.7)), c(R(12.3, 20.6, 3.4, 2.4, .5))],
  "spa": [*[b(turn(lotus, q, 14, 20.4), .5) for q in (-62, 62)], *[st for q in (-31, 31) for st in over(turn(lotus, q, 14, 20.4), .5)], *over(lotus, .5), c(R(0, 20.4, 28, 8)), l("M6.4 23.2H21.6")],
  "bridge": [l("M2.9 7.9H25.1"), b(R(2, 10.3, 24, 10.6)), c(arch(4.4, 13.4, 8.4, 22)), c(arch(15.2, 13.4, 8.4, 22))],
  "tunnel": [b(arch(3, 4, 22, 24), .8), c(arch(7.4, 8.4, 13.2, 25)), b("M12.9 15.4H15.1L17.4 24H10.6Z", .5)],
  "dam": [b("M13.6 4.4H17L24.6 24H13.6Z"), *many(l, [wave(y, 2.9, 1, 8) for y in (8.6, 14.4, 20.2)])],
  # ---- element categories
  "vertical": [a(SQ), x("M2 19.4H9.2V14.6H14V9.8H18.8V2")],
  "opening": [a(SQ), c(R(7.4, 9.6, 5.4, 16, .6)), c(R(15.4, 9.6, 5, 5, .6))],
  "envelope": [l("M4.3 23.4V12.3L14 4.4L23.7 12.3V23.4Z"), b("M14 7.9L20.4 13.1V20.1H7.6V13.1Z", .7)],
  "detail": [*[(U, merge([s(L, C(14, 14, 9.6)), *[x(turn("M14 14V0", 36 * i + 18), 2.2) for i in range(10)]]))], b(R(8.6, 8.6, 10.8, 10.8, 2)), x("M14 14H21M14 7V21")],
  "ornament": [*[a(turn(petal, 45*i)) for i in range(8)], *[x(turn("M14 14V0", 22.5 + 45*i), 1.1) for i in range(8)], cg(1.2, C(14, 14, 2.2)), a(C(14, 14, 2.2))],
  # ---- elements: structure
  "wall": [b("M3 9.9L17.3 17.1V24L3 16.8Z"), b("M3.2 7.6L7.7 5.3L23 13L18.4 15.3Z", .6), b("M18.8 17.3L25 14.2V20.9L18.8 24Z", .6)],
  "column": [b(union(R(6.4, 3.4, 15.2, 3.2, 1.3), "M8.2 6.4H19.8L18 9.4H10Z", R(9.4, 8, 9.2, 12.2)), .7), xr("M12.5 11.6V17.4M15.5 11.6V17.4", 1.3), a(R(6.4, 21.7, 15.2, 2.8, 1.3))],
  "beam": [b(R(2.2, 6.2, 23.6, 5.6), 1.2), b(R(4.8, 13.3, 3.8, 9.6)), b(R(19.4, 13.3, 3.8, 9.6))],
  "slab": [b("M14 5.4L25 11.2L14 17L3 11.2Z", 1), b("M3 13.9L13.25 19.3V23.6L3 18.2Z", .7), b("M25 13.9L14.75 19.3V23.6L25 18.2Z", .7)],
  "frame": [s(3.2, "M5.8 22.4V11.4L14 5.6L22.2 11.4V22.4"), a(R(2.6, 21.6, 6.4, 2.4, 1.2)), a(R(19, 21.6, 6.4, 2.4, 1.2))],
  # vertical
  "stair": [b("M3.4 23.8V18.8H8.5V13.9H13.6V9H18.7V4.2H24.6V11L12 23.8Z")],
  "ramp": [b("M2.6 23.6L25.4 13.4V23.6Z"), l("M3.6 16.2L24.4 6.9M8.2 14.2V18.4M19.4 9.2V13.4")],
  "railing": [a(R(2.2, 5.6, 23.6, 2.4, 1.2)), *[a(R(3.9 + 4.6*i, 7, L, 14)) for i in range(5)], a(R(2.2, 20.6, 23.6, L, .9))],
  "elevator": [a(R(3, 3.6, 15, 20.8, RC)), x("M10.5 7V26"), b("M22.6 7.8L25.4 12H19.8Z", .6), b("M22.6 20.2L25.4 16H19.8Z", .6)],
  "escalator": [s(3.8, "M4.4 21.8H8.6L19.6 11.6H23.6"), a(C(10.6, 5.6, 2.4)), a(R(8.7, 9.3, 3.8, 6.2, 1.5))],
  # opening
  "window": [l(R(4.9, 4.5, 18.2, 16, 1.9)), *many(a, [R(7.3, 6.9, 5.95, 4.85, .5), R(14.75, 6.9, 5.95, 4.85, .5), R(7.3, 13.25, 5.95, 4.85, .5), R(14.75, 13.25, 5.95, 4.85, .5)]), a(R(2.4, 21.9, 23.2, 2.2, 1.1))],
  "curtainwall": [a(SQ), x("M10.25 0V28M17.75 0V28M0 12H28M0 16H28")],
  "skylight": [b("M9 13.4H25.4L20.4 23.6H4Z"), c(_round("M12 16.4H19.6L17.4 20.6H9.8Z", .4)), a(C(7.2, 7, 2.3)), *[l(turn("M7.2 3.1V2.9", 60*i, 7.2, 7)) for i in range(6)]],
  "gate": [a(R(2.6, 8, 3, 16, .8)), a(R(22.4, 8, 3, 16, .8)), a(C(4.1, 5.4, 1.7)), a(C(23.9, 5.4, 1.7)), l("M8.6 12.6V23.1M12.2 10V23.1M15.8 10V23.1M19.4 12.6V23.1M5 15.6H12.2M15.8 15.6H23M5 20.4H12.2M15.8 20.4H23")],
  # envelope
  "roof": [b("M14 4.2L25.4 14.2H2.6Z", 1), l("M6.2 16.6V23.3H21.8V16.6")],
  "facade": [a(R(3, 4, 22, 2.4, 1.2)), b(R(4.8, 7.9, 18.4, 16.4)), *[c(R(7.1 + 5.2*i, 10.4, 3.4, 3.8, .5)) for i in range(3)], *[c(arch(7.1 + 5.2*i, 16.4, 3.4, 24.4)) for i in range(3)]],
  "ceiling": [b(R(2.2, 4, 23.6, 4.4), 1.2), l("M14 8V12M4.1 10.8V23.6M23.9 10.8V23.6"), b("M14 11.6L19 17H9Z", .7), b("M12 18.5H16A2 2 0 0 1 12 18.5Z", .3)],
  "floor": [b(R(2.2, 19.6, 23.6, 4.4), 1.2), l("M4.1 4.4V17.2M23.9 4.4V17.2M14 4.8V15.4M10.2 11.9L14 15.7L17.8 11.9")],
  "soffit": [b("M2.6 4H25.4V9H9.4V24H2.6Z", 1.2), l("M17.6 22.9V12.8M13.8 16.3L17.6 12.5L21.4 16.3")],
  # finish
  "cladding": [*[b(f"M6.2 {4.25+5.25*i}H24V{8+5.25*i}H4Z", .6) for i in range(4)]],
  "paint": [a(R(3, 3.8, 17, 6.6, 2)), l("M19.6 7.1H24.1V13.6H12.6V16.4"), b(R(10.7, 16, 3.8, 8.4), 1.2)],
  "render": [b("M3.4 24.6L6.6 11.4L16.6 21.4Z", .9), l("M11.6 16.4L15.6 15.4L16.6 11.4"), s(3.8, "M17.8 10.2L22.4 5.6")],
  "flooring": [*herringbone(), k(SQ)],
  # detail
  "joint": [a(R(12.2, 6.8, 13.8, 14.4, 2.4)), cg(G, "M0 6.8H10.7V11H17.8V17H10.7V21.2H0Z"), b(union(R(2, 6.8, 8.7, 14.4), R(5, 11, 12.8, 6)), .6), k(R(2, 6.8, 24, 14.4, 2.4))],
  "section": [b("M12.9 4.9V24.2H3.4V12.3Z", 1), l("M15.3 5.2L23.7 12.2V23.3H15.3M15.3 15H23")],
  "profile": [b("M4.6 4.6H23.4V10.6H19.8V8.2H8.2V19.8H19.8V17.4H23.4V23.4H4.6Z", .8)],
  "trim": [b("M4 24V4.2H24V24H19.4V8.8H8.6V24Z"), x("M2 2.2L10 10.2M26 2.2L18 10.2"), b(R(10.3, 10.4, 7.4, 13.6))],
  # service
  "hvac": [l(R(5.15, 5.15, 17.7, 17.7, 2.3)), *[a(turn(blade, 90*i)) for i in range(4)], cg(1, C(14, 14, 1.5)), a(C(14, 14, 1.5))],
  "plumbing": [a(R(3, 7.6, 2.6, 8, 1)), (U, merge([(U, _stroked("M4 11.6H16A4.6 4.6 0 0 1 20.6 16.2V17.4", 4, False))])), a(R(10.1, 5.6, L, 5)), a(R(6.8, 3.8, 8.4, 2.2, 1.1)), a("M20.6 19.4C21.9 21 22.6 21.9 22.6 22.8A2 2 0 0 1 18.6 22.8C18.6 21.9 19.3 21 20.6 19.4Z")],
  "drainage": [l(C(14, 14, 9.6)), a(C(14, 14, 7.2)), xr("M10.6 11.6V16.4M14 10.4V17.6M17.4 11.6V16.4")],
  # product
  "decor": [b("M11.4 13.6H16.6C16.7 15.6 19.2 16.6 19.2 19.8C19.2 22.4 17.8 24.4 16.2 24.4H11.8C10.2 24.4 8.8 22.4 8.8 19.8C8.8 16.6 11.3 15.6 11.4 13.6Z"),
            s(1.5, "M14 12.1V7M12.4 12.1L9 7.8M15.6 12.1L19 7.8"), a(E(14, 6, 1.9, 2.8)), a(turn(E(14, 5.6, 1.8, 2.7), -46, 14, 13)), a(turn(E(14, 5.6, 1.8, 2.7), 46, 14, 13))],
  # ornament
  "cornice": [a(R(2.4, 4.4, 23.2, 3.2, 1.1)), b("M4.8 9.1H23.2L21.6 12.2H6.4Z", .6), *[a(R(6.4 + 4.27*i, 13.7, 2.4, 3.2, .5)) for i in range(4)], b(R(6.4, 18.4, 15.2, 5.4))],
  "moulding": [b("M4.6 4.2H23.4V8C16.8 8 18.8 14.4 13.6 16C10.4 17 9.8 19.6 9.8 23.8H4.6Z")],
  "relief": [a(SQ), xr("M8.8 21A5.2 5.2 0 0 1 19.2 21"), *[xr(turn("M14 12.4V8.2", q, 14, 21)) for q in (-52, -26, 0, 26, 52)]],
  "frieze": [a(R(2.4, 5, 23.2, 2.2, 1.1)), a(R(2.4, 20.8, 23.2, 2.2, 1.1)), l("M4.4 18.2V10.1H12.2V15.6H8.4M15.8 18.2V10.1H23.6V15.6H19.8")],
  "inlay": [a(SQ), cg(G, star), b(star, .4), c(C(14, 14, 2.1))],
  # landscape
  "paving": paving(),
  "water": [*[s(2.2, wave(y, 3.2, 2, 10.8, 2.3)) for y in (7.8, 14, 20.2)]],
  "fence": [*[b(f"M{3.1+5.8*i} 23.8V8.4L{5.3+5.8*i} 5L{7.5+5.8*i} 8.4V23.8Z", .7) for i in range(4)], a(R(2, 11.4, 24, L, .9)), a(R(2, 18, 24, L, .9))],
  "bench": [a(R(3, 5.8, 22, 2.7, 1)), a(R(3, 10, 22, 2.7, 1)), l("M6.6 8V16M21.4 8V16"), a(R(2.2, 15, 23.6, 2.7, 1.1)), l("M5.8 17V22.5M22.2 17V22.5")],
  # ---- materials, one container each
  "concrete": [a(SQ), *many(c, [C(8.6, 8.8, 1.4), C(19.2, 11.4, 1.4), C(9.8, 19.2, 1.4), C(19, 19.8, 1)]), *many(c, [_round("M11.8 14.6L14.2 10.8L15.9 14.8Z", .3), _round("M13 20.8L14.2 17.4L16.5 20Z", .3)])],
  "brick": [a(SQ), x("M0 9.2H28M0 14H28M0 18.8H28M14 0V9.2M9.2 9.2V14M18.8 9.2V14M14 14V18.8M9.2 18.8V28M18.8 18.8V28")],
  "stone": [a(SQ), x("M2 11.6L11.4 10.4L17.2 12.2L26 10.6M11.4 10.4L12.8 2M2 18.2L9.6 17.4L15 18.8L26 17.2M17.2 12.2L15 18.8M9.6 17.4L8.4 11M15 18.8L15.8 26")],
  "timber": [a(SQ), x("M2 8.6C8 6.6 14 10.8 26 7.8M2 20.4C9 18.6 15 22 26 19.8M2 14.4C6 13.4 8.6 13.8 10.6 14.4C12.4 11.8 17 11.8 19 14.4C21 13.4 23 13.4 26 14M10.6 14.4C12.4 17 17 17 19 14.4", 1.3)],
  "metal": [b("M5 4.6H23V8.8H16.6V19.2H23V23.4H5V19.2H11.4V8.8H5Z", .9)],
  "glass": [a(R(5.6, 3.6, 16.8, 20.8, RC)), xr("M10 14.4L16.4 8M10 19.8L18.8 11")],
  "plaster": [a(SQ), *many(x, ["M0 12.2A7 7 0 0 1 14 12.2A7 7 0 0 1 28 12.2", "M-7 18.4A7 7 0 0 1 7 18.4A7 7 0 0 1 21 18.4A7 7 0 0 1 35 18.4", "M0 24.6A7 7 0 0 1 14 24.6A7 7 0 0 1 28 24.6"])],
  # ---- graphic
  "plan": [s(2.2, "M16.2 22.9H22.9V5.1H5.1V22.9H9.2"), l("M13.4 5.6V11.4M17.4 13.6H22.4M9.2 22.5V16.2A6.6 6.6 0 0 1 15.8 22.5")],
  "diagram": [a(R(9.4, 4, 9.2, 7, 1.8)), a(R(2.6, 17, 9.2, 7, 1.8)), a(R(16.2, 17, 9.2, 7, 1.8)), l("M14 10V14M7.2 18V14H20.8V18")],
  "model": [b("M14 12.8L25 18.7L14 24.6L3 18.7Z", 1), cg(G, tower), b(tower, .8), x("M8 5.2L14 8.4L20 5.2M14 8.4V20")],
  "textured": [a(C(5.6 + 5.6*i, 5.6 + 5.6*j, .8 + .32*(i + j))) for i in range(4) for j in range(4)],
  "minimal": [l(R(5.15, 5.15, 17.7, 17.7, 2)), a(C(18, 18, 2.1))],
  "geometric": [b("M14 3.8L19 12.2H9Z", .9), a(C(8.2, 19.2, 5.2)), a(R(15, 14, 10, 10, 1.6))],
  # ---- tags whose Apple symbol is thinner or busier than the rest
  "infrastructure": [b("M10.2 4.6H17.8L25.2 23.6H2.8Z", 1), xr("M14 7.4V8.6M14 12.6V14.8M14 18.8V21")],
  "workspace": [a(R(4.8, 5, 18.4, 13.4, 2.4)), a(R(2, 19.9, 24, 2.4, 1.2))],
  "service": [b(turn(union(R(11.5, 15.6, 5, 11, 1.9), R(13, 6, 2, 11), "M12.4 6.6L12.8 2H15.2L15.6 6.6Z"), -45), .4),
              *over(turn(union(merge([a(C(14, 6, 5)), c(R(12.1, -4, 3.8, 10, 1))]), R(12, 9.6, 4, 16.6, 2)), 45), .5)],
  "drawing": [b(turn("M12 3H16V19L14 24L12 19Z", 45), .6), x(turn("M10 6.4H18", 45), 1.3), l("M15 23.1H24")],
}
