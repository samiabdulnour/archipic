#!/usr/bin/env python3
"""Archipic pictograms: every new tag icon, as small drawing recipes.

Each icon is a list of steps on a 24-unit grid. Steps run in order, like cutting
card: add a shape, cut a gap out of it, add the next one. build.py merges the
steps into ONE filled outline per icon, which is what an app needs.

  f(d)      add a shape with softly rounded corners (grows 0.5 on every side)
  a(d)      add a shape exactly as drawn
  s(w, d)   add a line of width w          x(w, d)  cut a line of width w
  c(d)      cut a shape                    cg(g, d) cut a shape grown by g
  k(d)      keep only what is inside d
"""
import math
import pathops
from fontTools.svgLib.path import parse_path
from fontTools.pens.transformPen import TransformPen
from fontTools.misc.transform import Transform

GAP = 1.5      # the white gap between two parts, as in Apple's filled symbols

def P(d):
    if isinstance(d, pathops.Path): return d
    p = pathops.Path(); parse_path(d, p.getPen(glyphSet=None)); return p
def turn(d, deg, cx=12, cy=12):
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

def f(d):     return (U, _grow(d, .5))
def a(d):     return (U, P(d))
def s(w, d):  return (U, _stroked(d, w))
def sb(w, d): return (U, _stroked(d, w, False))
def x(w, d):  return (D, _stroked(d, w, False))
def c(d):     return (D, P(d))
def cg(g, d): return (D, _grow(d, g))
def k(d):     return (I, P(d))

def merge(steps):
    p = pathops.Path()
    for o, q in steps: p = _op(p, q, o)
    p.convertConicsToQuads(); return p

SQ = R(2, 2, 20, 20, 2.6)                       # the swatch every material sits in
def many(fn, ds): return [fn(d) for d in ds]

def herringbone():
    out, w, l, g = [], 4.1, 12.3, GAP
    for i in range(-4, 6):
        for j in range(-3, 4):
            ox, oy = i * w + j * l, i * w - j * l
            out.append(a(turn(R(12 + ox + g/2, 12 + oy + g/2, l - g, w - g), 45)))
            out.append(a(turn(R(12 + ox + l + g/2, 12 + oy + g/2 - l + w, w - g, l - g), 45)))
    return out
def paving():
    vy, out = -22, [f("M6.3 5H17.7L21.4 20H2.6Z"), x(GAP, "M0 9H24M0 14H24")]
    for (y0, y1), xs in {(4, 9): (-3.2, 3.2), (9, 14): (0,), (14, 21): (-4.6, 4.6)}.items():
        for b in xs:
            px = lambda y: 12 + b * (y - vy) / (14 - vy)
            out.append(x(GAP, f"M{px(y0)} {y0}L{px(y1)} {y1}"))
    return out
def halftone():
    return [a(C(3.7 + 4.15*i, 3.7 + 4.15*j, .55 + .175*(i + j))) for i in range(5) for j in range(5)]

petal = "M12 11.2C9.6 9.4 8.9 7.2 9.4 4.9C9.8 3.1 10.9 2 12 2C13.1 2 14.2 3.1 14.6 4.9C15.1 7.2 14.4 9.4 12 11.2Z"
lotus = "M12 6.6C13.9 9 14.7 11.4 14.7 13.5C14.7 16 13.6 17.9 12 19.2C10.4 17.9 9.3 16 9.3 13.5C9.3 11.4 10.1 9 12 6.6Z"
palm  = "M12 4.6C13.5 7 13.9 9.2 13.6 11.6L12 18L10.4 11.6C10.1 9.2 10.5 7 12 4.6Z"
blade = "M12 11C9.4 10.2 8.3 7.6 9.2 5.2C11.8 4 15 5.2 15.2 7.2C14 8 13.4 9.2 12 11Z"
star  = [R(6.9, 6.9, 10.2, 10.2), turn(R(6.9, 6.9, 10.2, 10.2), 45)]
tower = "M12 2L17 4.7V14.4L12 17.1L7 14.4V4.7Z"

ICONS = {
  # ---- building types
  "civic": [f("M12 1.9L14.6 5H9.4Z"), a(R(8.6, 7, 6.8, 15, .8)), a(R(1.6, 12, 5.5, 10, 1.3)), a(R(16.9, 12, 5.5, 10, 1.3)),
            c(C(12, 11, 1.75)), c(R(10.7, 17.4, 2.6, 4.6)), c(R(3.5, 14.8, 1.8, 2.8, .3)), c(R(18.7, 14.8, 1.8, 2.8, .3))],
  "hospitality": [a("M2.9 16.2A9.1 9.1 0 0 1 21.1 16.2Z"), a(R(1.6, 17.8, 20.8, 3.2, 1.6)), a(R(11, 4.4, 2, 3)), a(R(8.8, 2.9, 6.4, 2.3, 1.1)),
                  x(1.4, "M6.4 14.2A6 6 0 0 1 10.2 10.2")],
  "heritage": [f("M3.3 3H6.9V6H10V3H14V6H17.1V3H20.7V9.6L18.6 12V21.3H5.4V12L3.3 9.6Z"), c(arch(9.3, 14.6, 5.4, 22)), x(GAP, "M4 10.2H20")],
  "industrial": [f("M2.3 21V11.4L8.3 7.3V11.4L14.3 7.3V11.4H16.5L17.2 2.9H20.2L21.7 21Z"),
                 *many(c, [R(4.9, 14.6, 2.7, 3, .3), R(9.6, 14.6, 2.7, 3, .3), R(14.3, 14.6, 2.7, 3, .3)])],
  # ---- concepts
  "space": [a(SQ), c(R(7.9, 7.9, 8.2, 8.2)), x(GAP, "M1 1L9 9M23 1L15 9M1 23L9 15M23 23L15 15")],
  "materiality": [a(R(2, 2, 9.25, 9.25, 2)), *[s(1.7, d) for d in ("M14 2.9H21.1M14 6.6H21.1M14 10.3H21.1",)],
                  *[a(C(3.4 + 3.2*i, 14.2 + 3.2*j, 1.2)) for i in range(3) for j in range(3)],
                  a(R(12.75, 12.75, 9.25, 9.25, 2)), x(1.3, "M11 20L20 11M13.5 24L24 13.5")],
  "structure": [*many(a, [R(1.8, 2.6, 20.4, 3, .9), R(1.8, 10.5, 20.4, 3, .9), R(1.8, 18.4, 20.4, 3, .9), R(5, 5, 2.4, 6), R(16.6, 5, 2.4, 6),
                          R(5, 13, 2.4, 6), R(16.6, 13, 2.4, 6)])],
  "scale": [a(C(7.6, 6.6, 2.2)), s(3.2, "M7.6 11.6V14.6"), s(1.9, "M5.2 11L3.4 15.6M9.6 11L12.6 2.9"), s(2.1, "M6.7 15V20.9M8.6 15V20.9"),
            s(1.8, "M20.4 2.9V21.1M20.4 2.9H16.6M20.4 7.4H18.2M20.4 12H16.6M20.4 16.6H18.2M20.4 21.1H16.6")],
  # ---- rooms
  "outdoor": [a(C(8, 8.3, 6)), a(R(7, 12, 2, 9)), x(1.2, "M8 15V11.6L10.3 9.4"), s(2, "M8 15V20.5"), f("M17.8 8.6L21.3 16.4H14.3Z"), a(R(16.9, 16, 1.8, 5)), a(R(1.6, 20, 20.8, 2, 1))],
  "hall": [a(arch(2, 2, 20, 21.8)), c(arch(4.7, 4.7, 14.6, 22)), a(arch(6.2, 6.2, 11.6, 21.8)), c(arch(8.8, 8.8, 6.4, 22))],
  "kitchen": [a(R(10.1, 2.9, 3.8, 2.4, 1.1)), f("M4.5 8.7C4.9 6.6 7.8 5.8 12 5.8S19.1 6.6 19.5 8.7Z"),
              a("M3.6 10.8H20.4V17.2A4 4 0 0 1 16.4 21.2H7.6A4 4 0 0 1 3.6 17.2Z"), s(2, "M2 13.4H4.5M19.5 13.4H22")],
  "lounge": [a(R(5.3, 2.8, 13.4, 14, 3.4)), cg(1.4, R(2, 9, 4.9, 11, 2.3)), cg(1.4, R(17.1, 9, 4.9, 11, 2.3)), a(R(2, 9, 4.9, 11, 2.3)), a(R(17.1, 9, 4.9, 11, 2.3)),
             c(R(7, 12.2, 10, 8)), a(R(6, 13.7, 12, 6.3)), x(1.3, "M6.9 12V15.4"), x(1.3, "M17.1 12V15.4"), a(R(3.6, 19.5, 2.2, 2.6, .7)), a(R(18.2, 19.5, 2.2, 2.6, .7))],
  "atrium": [s(2.3, "M2.8 9.4L12 3.2L21.2 9.4"), s(1.9, "M4.6 10.8V20.8M19.4 10.8V20.8"), a(C(12, 12.7, 3.9)), a(R(11.1, 15, 1.8, 6)), a(R(1.8, 19.9, 20.4, 2, 1))],
  "shopwindow": [a(R(2, 2.6, 20, 15.2, 2.2)), c(C(12, 6.4, 1.5)), c("M10.2 8.9H13.8L13.4 11.4L15.4 16H8.6L10.6 11.4Z"), a(R(2, 19.3, 20, 2.3, 1))],
  "counter": [a(R(1.8, 12.4, 20.4, 2.9, 1.1)), a("M3.6 16.8H20.4V20.6A1.2 1.2 0 0 1 19.2 21.8H4.8A1.2 1.2 0 0 1 3.6 20.6Z"),
              a(C(12, 4.6, 2.7)), a("M6.6 10.9C6.6 9.4 8.8 8.5 12 8.5S17.4 9.4 17.4 10.9Z")],
  "chapel": [s(1.8, "M12 2.2V7M9.9 3.9H14.1"), f("M12 7.4L15.8 11V21.3H8.2V11Z"), c(arch(10.4, 15.6, 3.2, 22)), a("M6.2 14.3V21.8H3.2A1 1 0 0 1 2.2 20.8V17.4Z"), a("M17.8 14.3V21.8H20.8A1 1 0 0 0 21.8 20.8V17.4Z")],
  "spa": [a(turn(lotus, -66, 12, 19)), a(turn(lotus, 66, 12, 19)), cg(1.3, turn(lotus, -34, 12, 19)), cg(1.3, turn(lotus, 34, 12, 19)),
          a(turn(lotus, -34, 12, 19)), a(turn(lotus, 34, 12, 19)), cg(1.3, lotus), a(lotus), c(R(0, 20.2, 24, 4))],
  "bridge": [f("M1.8 6.5H22.2V18.5H1.8Z"), c(arch(4, 10.4, 7.2, 20)), c(arch(12.8, 10.4, 7.2, 20))],
  "tunnel": [a(arch(1.8, 2.2, 20.4, 21.4)), c(arch(5.6, 6, 12.8, 22)), s(1.8, "M12 12V13.4M12 16.4V17"), a("M10.9 19H13.1L13.3 21.4H10.7Z")],
  "dam": [f("M11.9 3.2H14.6L21.4 21H11.9Z"), *[s(2, f"M2.2 {y}C3.3 {y-1.7} 4.2 {y-1.7} 5.2 {y}S7.2 {y+1.7} 8.2 {y}") for y in (7.6, 13.2, 18.8)]],
  # ---- element categories
  "vertical": [f("M2.4 21V18H8.4V13.5H14.4V9H21.6V21Z"), s(2.1, "M6 12.2V3.4M2.9 6.4L6 3.2L9.1 6.4")],
  "opening": [a(SQ), c(R(5, 9, 5.4, 14)), c(R(13.2, 7, 5.6, 5.6))],
  "envelope": [s(2.6, "M3.4 20.6V10.2L12 3.4L20.6 10.2V20.6Z"), f("M7.3 16.7V12.2L12 8.5L16.7 12.2V16.7Z")],
  "detail": [a(R(10, 2, 4, 20)), a(R(2, 10, 6.5, 4)), a(R(15.5, 10, 6.5, 4)), k(C(12, 12, 7.4)), *[(U, merge([s(2, C(12, 12, 9.6)), *[x(2.2, turn("M12 12V0", 30 * i + 15)) for i in range(12)]]))]],
  "ornament": [*[a(turn(petal, 45*i)) for i in range(8)], *[x(.9, turn("M12 12V0", 22.5 + 45*i)) for i in range(8)], cg(1.2, C(12, 12, 2.1)), a(C(12, 12, 2.1))],
  # ---- elements: structure
  "wall": [f("M2.6 8L16.5 15V20.8L2.6 13.8Z"), a("M2.6 5.6L6 3.8L21.2 11.4L17.5 13.2Z"), a("M18.6 14.6L21.9 13V19.2L18.6 21Z")],
  "column": [a(R(5.4, 2, 13.2, 2.8, .9)), a("M7 6.2H17L15.4 8.6H8.6Z"), a(R(8.6, 8.5, 6.8, 9)), x(1.1, "M10.9 9.8V16.6M13.1 9.8V16.6"), a(R(7.2, 17, 9.6, 2, .6)), a(R(5.4, 20, 13.2, 2.2, .8))],
  "beam": [a(R(1.6, 5, 20.8, 5.4, 1.2)), a(R(3.6, 11.9, 3.8, 9.8, .8)), a(R(16.6, 11.9, 3.8, 9.8, .8))],
  "slab": [f("M12 4.9L21.4 10.1L12 15.3L2.6 10.1Z"), a("M1.9 12.4L11.25 17.6V21.2L2.6 16.4A1.4 1.4 0 0 1 1.9 15.2Z"), a("M22.1 12.4L12.75 17.6V21.2L21.4 16.4A1.4 1.4 0 0 0 22.1 15.2Z")],
  "frame": [sb(3, "M4.2 20.5V9.4L12 4.2L19.8 9.4V20.5"), a(R(1.6, 19.6, 5.2, 2.2, .7)), a(R(17.2, 19.6, 5.2, 2.2, .7))],
  # vertical
  "stair": [f("M2.4 20.8V16.6H7.3V12.2H12.2V7.8H17.1V3.4H21.6V9.4L10.2 20.8Z")],
  "ramp": [f("M2.6 20.6L21.4 11.6V20.6Z"), s(1.9, "M2.8 13.8L21.2 5M7.2 12V16M16.8 7.4V11.4")],
  "railing": [a(R(1.6, 4.4, 20.8, 3, 1.5)), *[a(R(3 + 4.05*i, 7, 1.8, 12)) for i in range(5)], a(R(1.6, 18, 20.8, 2.1, 1))],
  "elevator": [a(R(1.8, 2, 14.2, 20, 2.2)), x(GAP, "M8.9 5.4V22"), f("M20 5.6L22 8.9H18Z"), f("M20 18.4L22 15.1H18Z")],
  "escalator": [s(4, "M3.4 19.8H7.4L17.6 10.6H20.6"), a(C(8.9, 4.3, 2.3)), s(3.4, "M8.9 9.6V12.2")],
  # opening
  "window": [s(1.7, R(3.9, 2.8, 16.2, 15.6, 1)), *many(a, [R(6.2, 5.1, 5.05, 4.75), R(12.75, 5.1, 5.05, 4.75), R(6.2, 11.35, 5.05, 4.75), R(12.75, 11.35, 5.05, 4.75)]), a(R(1.7, 19.8, 20.6, 2.3, 1))],
  "curtainwall": [*[a(R(2 + 5.25*i, y, 4.25, h)) for i in range(4) for y, h in ((2, 6.7), (9.7, 2), (12.7, 6.7), (20.4, 1.6))], k(SQ)],
  "skylight": [f("M7.4 10.6H21.4L16.8 21.2H2.8Z"), c("M10.2 13.2H16.4L14.2 18.4H8Z"), a(C(5.6, 5.4, 2)), *[s(1.4, turn("M5.6 2.1V1.6", 60*i, 5.6, 5.4)) for i in range(6)]],
  "gate": [a(R(1.5, 6, 3, 15.8, .7)), a(R(19.5, 6, 3, 15.8, .7)), a(C(3, 3.7, 1.7)), a(C(21, 3.7, 1.7)), s(1.6, "M7 9.6V21M9.8 8V21M14.2 8V21M17 9.6V21"),
           sb(1.6, "M4 12.2H10.6M13.4 12.2H20M4 18.2H10.6M13.4 18.2H20")],
  # envelope
  "roof": [f("M12 3.4L21.9 12.6H2.1Z"), a(R(4, 14.8, 3, 6.8, .8)), a(R(17, 14.8, 3, 6.8, .8))],
  "facade": [a(R(1.8, 2.2, 20.4, 2.6, .9)), a("M3.4 6.3H20.6V21.8H3.4Z"), *[c(R(5.3 + 5.1*i, 8.2, 3.2, 3.6, .3)) for i in range(3)], *[c(arch(5.3 + 5.1*i, 14.2, 3.2, 22.1)) for i in range(3)]],
  "ceiling": [a(R(1.8, 2.4, 20.4, 4.6, 1.2)), s(1.7, "M12 7V11"), f("M12 10.8L16 15.2H8Z"), a("M10.1 17.2H13.9A1.9 1.9 0 0 1 10.1 17.2Z"), s(1.9, "M3.3 9.5V21M20.7 9.5V21")],
  "floor": [a(R(1.8, 15.6, 20.4, 2.1, .7)), a(R(1.8, 19, 20.4, 3, 1)), s(1.9, "M3.3 3V13.2M20.7 3V13.2"), s(2.1, "M12 3.2V12M8.7 9.2L12 12.5L15.3 9.2")],
  "soffit": [a("M3 2.4H21A1.2 1.2 0 0 1 22.2 3.6V6.8H8.4V21.8H3A1.2 1.2 0 0 1 1.8 20.6V3.6A1.2 1.2 0 0 1 3 2.4Z"), s(2.1, "M15.6 20.4V10.8M12.3 13.9L15.6 10.6L18.9 13.9")],
  # finish
  "cladding": [*[f(f"M{4.6} {2.7+5*i}H21.4V{5.3+5*i+.3}H2.6Z") for i in range(4)]],
  "paint": [a(R(2.6, 2.2, 15.6, 6.6, 1.7)), s(1.9, "M18 5.5H21.2V11.6H11.6V14"), a(R(9.7, 14.2, 3.8, 7.8, 1.4))],
  "render": [f("M2.6 21.4L5.6 9.6L14.4 18.4Z"), s(2, "M9.8 14.2L13.4 13.2L14.4 9.6"), s(4, "M15.6 8.4L19.8 4.2")],
  "flooring": [*herringbone(), k(SQ)],
  # detail
  "joint": [a(R(10.6, 5, 11.6, 14, 1.2)), cg(GAP, "M0 5H9.1V9H15.4V15H9.1V19H0Z"), a("M3 5H9.1V9H15.4V15H9.1V19H3A1.2 1.2 0 0 1 1.8 17.8V6.2A1.2 1.2 0 0 1 3 5Z")],
  "section": [f("M10.7 4.4V21H2.9V10.6Z"), s(2, "M13.6 4L20.9 10.2V20.5H13.6"), sb(2, "M13 13.4H21")],
  "profile": [sb(3.2, "M19.4 8.4V4.2H4.6V19.8H19.4V15.6")],
  "trim": [f("M2.6 21.3V2.7H21.4V21.3H17V7.1H7V21.3Z"), x(1.4, "M1 1L9 9M23 1L15 9"), a(R(9.4, 9.6, 5.2, 12.2, .6))],
  # service
  "hvac": [s(1.9, R(2.9, 2.9, 18.2, 18.2, 2.2)), *[a(turn(blade, 90*i)) for i in range(4)], cg(1, C(12, 12, 1.4)), a(C(12, 12, 1.4))],
  "plumbing": [a(R(1.8, 6.2, 2.6, 7.6, 1)), sb(4.4, "M4 10H14A4.2 4.2 0 0 1 18.2 14.2V15.6"), a(R(8.3, 4.4, 2, 4)), a(R(5.3, 2.4, 8, 2.4, 1.1)), a("M18.2 17.4C19.4 18.9 20.1 19.7 20.1 20.6A1.9 1.9 0 0 1 16.3 20.6C16.3 19.7 17 18.9 18.2 17.4Z")],
  "drainage": [a(C(12, 12, 10.2)), x(1.1, C(12, 12, 8)), *[(D, _stroked(d, 1.5)) for d in ("M8 9V15", "M12 7.4V16.6", "M16 9V15")]],
  # product
  "decor": [f("M9.6 11.2H14.4C14.5 13.2 16.9 14 16.9 17.2C16.9 19.5 15.6 21.3 14.2 21.3H9.8C8.4 21.3 7.1 19.5 7.1 17.2C7.1 14 9.5 13.2 9.6 11.2Z"),
            s(1.4, "M12 10.5V6M10.6 10.5L7.4 6.4M13.4 10.5L16.6 6.4"), a(E(12, 4.4, 1.7, 2.9)), a(turn(E(12, 4.4, 1.6, 2.8), -46, 12, 11)), a(turn(E(12, 4.4, 1.6, 2.8), 46, 12, 11))],
  # ornament
  "cornice": [a(R(1.6, 2.6, 20.8, 3.4, .8)), a("M3.6 7.4H20.4L19 10.2H5Z"), *[a(R(5 + 3.95*i, 11.6, 2.2, 3.4)) for i in range(4)], a(R(5, 16.4, 14, 5, .6))],
  "moulding": [f("M3.4 2.8H20.6V6.2C14.4 6.2 16.6 12 12 13.6C9 14.6 8.4 17 8.4 21.2H3.4Z")],
  "relief": [a(SQ), *[c(turn(palm, t, 12, 18.6)) for t in (-62, -31, 0, 31, 62)], c(R(8.4, 18, 7.2, 1.5, .7))],
  "frieze": [a(R(1.6, 2.8, 20.8, 2.5, .8)), a(R(1.6, 18.7, 20.8, 2.5, .8)), sb(1.9, "M2.9 17V8.1H10V13.6H6.6"), sb(1.9, "M13.2 17V8.1H20.3V13.6H16.9")],
  "inlay": [a(SQ), *[cg(1.3, d) for d in star], *many(a, star), cg(.1, C(12, 12, 2.1))],
  # landscape
  "paving": paving(),
  "water": [s(2.5, "M2.6 %s C4.6 %s 5.4 %s 7.3 %s S10.1 %s 12 %s S14.8 %s 16.7 %s S19.4 %s 21.4 %s" % tuple(map(str, (y+1, y-1, y-1, y+1, y+3, y+1, y-1, y+1, y+3, y+1)))) for y in (4.6, 11, 17.4)],
  "fence": [*[f(f"M{2.1+5.3*i} 21.3V6.4L{4+5.3*i} 3.4L{5.9+5.3*i} 6.4V21.3Z") for i in range(4)], a(R(1, 9.4, 22, 2)), a(R(1, 16, 22, 2))],
  "bench": [a(R(2.2, 4.6, 19.6, 2.7, 1)), a(R(2.2, 8.8, 19.6, 2.7, 1)), a(R(4.6, 6, 2, 9)), a(R(17.4, 6, 2, 9)), a(R(1.6, 13.4, 20.8, 3, 1.1)), a(R(4.1, 16, 2.4, 5.4, .7)), a(R(17.5, 16, 2.4, 5.4, .7))],
  # ---- materials, one swatch each
  "concrete": [a(SQ), *many(c, [C(6.4, 6.6, 1.25), C(17.2, 9.6, 1.1), C(8.2, 17.6, 1.1), C(13, 13.4, .9), C(18, 18.2, .8), C(5.4, 12.6, .75), C(12.6, 5.2, .75)]),
               *many(c, ["M9.2 11.4L11.4 8.2L12.6 11.8Z", "M14.2 19.2L16 15.8L12.9 16.2Z"])],
  "brick": [*[a(R(xx, 2 + 5.2*r, w, 4.1 if r < 3 else 4.4)) for r in range(4) for xx, w in (((2, 9.25), (12.75, 9.25)) if r % 2 == 0 else ((2, 3.9), (7.4, 9.2), (18.1, 3.9)))], k(SQ)],
  "stone": [a(SQ), x(GAP, "M1 9.6L9.4 8.2L15.6 10.2L23 8.4M9.4 8.2L10.6 1M1 16L7.6 15.4L13 16.6L23 15M15.6 10.2L13 16.6M7.6 15.4L6.6 9M13 16.6L13.6 23")],
  "timber": [a(SQ), x(1.2, "M0 6.6C6 4.2 12 9.2 24 5.6M0 18.6C7 16.6 13 20.6 24 17.8M0 12C4 10.8 7 11.4 9.4 12.3C11.4 9.6 16.4 9.6 18.6 12.3C20.4 11.4 22 11.4 24 12M9.4 12.3C11.4 15.2 16.4 15.2 18.6 12.3")],
  "metal": [f("M3.6 3.1H20.4V6.7H14.4V17.3H20.4V20.9H3.6V17.3H9.6V6.7H3.6Z")],
  "glass": [a(R(3.6, 2, 16.8, 20, 2.2)), *[(D, _stroked(d, 1.6)) for d in ("M7.6 12.4L14 6", "M7.6 17.6L16.6 8.6")]],
  "plaster": [a(SQ), *[x(1.3, d) for d in ("M0 9.4A7.2 7.2 0 0 1 12.2 9.4A7.2 7.2 0 0 1 24.4 9.4", "M-6 16.2A7.2 7.2 0 0 1 6 16.2A7.2 7.2 0 0 1 18 16.2A7.2 7.2 0 0 1 30 16.2", "M0 23A7.2 7.2 0 0 1 12.2 23A7.2 7.2 0 0 1 24.4 23")]],
  # ---- graphic
  "plan": [sb(2.7, "M14.6 20.6H20.6V3.4H3.4V20.6H8"), sb(2.2, "M11 3.4V9.4M14.6 11H21"), s(1.5, "M8 20V14.2A6 6 0 0 1 14 20")],
  "diagram": [a(R(7.6, 1.9, 8.8, 6.6, 1.5)), a(R(1.6, 15.5, 8.8, 6.6, 1.5)), a(R(13.6, 15.5, 8.8, 6.6, 1.5)), s(1.8, "M12 8V12M6 16V12H18V16")],
  "model": [f("M12 11.4L21.6 16.6L12 21.8L2.4 16.6Z"), cg(1.4, tower), a(tower), x(1.3, "M6 4.2L12 7.4L18 4.2M12 7.4V18")],
  "textured": halftone(),
  "minimal": [s(1.9, R(2.9, 2.9, 18.2, 18.2, 2.2)), a(C(16, 16, 2))],
  "geometric": [f("M12 2.4L16.4 9.8H7.6Z"), a(C(6.7, 17, 5)), a(R(13.1, 12.2, 9.2, 9.6, .9))],
}
