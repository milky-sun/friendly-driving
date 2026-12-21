#!/usr/bin/env python3
"""Generate sienta_class.sculta (Sculta pipe dialect).

Coordinates (Sculta): x = metres forward of the REAR AXLE, y = left
(driver/right side is y=-0.38), z = up from ground.  Overall
4260 x 1695 x 1695 mm, wheelbase 2750, overhangs 810 front / 700 rear,
matching data/cars/sienta_class.json.  The GLB exporter converts to
Y-up (x fwd, y up, z right); main.gd rotates +90 deg about Y into
Godot local (x right, y up, z=-forward).

The body/glass are HOLLOW where the cabin is (cabin opening cut into
the lower-body loft, glass loft minus an inset loft), so the sim's
interior (dash/cluster/seats/steering/mirror quads) stays visible
from the driver eye point (fwd 1.55, right 0.38, height 1.29).
GLB dash/seats/steering/wheels/glass/roof/pillars/mirrors are kept in
the model for standalone renders but hidden by main.gd (prototype
finding: GLB lower body + grille only; sim cabin/A-pillars/mirrors/
cluster are better calibrated). Paint (0.16,0.28,0.45) = sim body_mat;
GLB mirror centre z=1.14 matches sim (+6 cm vs first prototype).
"""
import math, os

def outline(xf, xr, hw, r=0.25, n=5):
    """Plan outline (CCW): front +x, half-width hw, corner radius r."""
    pts = []
    for cx, cy, a0 in [(xf-r, hw-r, 0), (xr+r, hw-r, 90),
                       (xr+r, -hw+r, 180), (xf-r, -hw+r, 270)]:
        for i in range(n+1):
            a = math.radians(a0 + 90*i/n)
            pts.append((cx + r*math.cos(a), cy + r*math.sin(a)))
    return pts

def fmt(pts):
    return "[" + ",".join(f"({x:.3f},{y:.3f})" for x, y in pts) + "]"

def loft(secs):
    return "loft([" + ",".join(f"({z},{fmt(p)})" for z, p in secs) + "])"

def loft_secs(rows):
    return loft([(z, outline(xf, xr, hw, r)) for z, xf, xr, hw, r in rows])

PAINT = 'mat("paint",color=(0.16,0.28,0.45),metallic=0.35,roughness=0.32)'
DARK  = 'mat("dark",color=(0.10,0.10,0.12),roughness=0.65)'
SEAM  = 'mat("seam",color=(0.05,0.08,0.14),roughness=0.7)'
CHROME= 'mat("chrome",color=(0.78,0.80,0.84),metallic=0.85,roughness=0.28)'

s = []
# ---- lower body: dense loft; front sections slope the bonnet down
# (cowl fwd 2.42 @ z1.02 -> nose fwd 3.56 @ z0.85, like the sim box car).
lower = [
    (0.10, 3.34, -0.58, 0.78, 0.34),
    (0.20, 3.46, -0.65, 0.825, 0.32),
    (0.35, 3.53, -0.69, 0.845, 0.29),
    (0.52, 3.56, -0.70, 0.848, 0.27),
    (0.68, 3.56, -0.70, 0.848, 0.25),
    (0.80, 3.54, -0.70, 0.845, 0.24),
    (0.85, 3.50, -0.70, 0.842, 0.23),  # nose top: eye sight angle matches sim hood
    (0.92, 3.17, -0.70, 0.840, 0.22),
    (0.97, 2.90, -0.70, 0.838, 0.21),
    (1.02, 2.44, -0.69, 0.832, 0.20),
]
body = loft_secs(lower)
# wheel arches (r 0.40 around tyre r 0.311)
body += " | cut(cyl(0.40,1.95,segs=36,axis=y),at=(2.75,0,0.31))"
body += " | cut(cyl(0.40,1.95,segs=36,axis=y),at=(0,0,0.31))"
# cabin opening: removes the loft top deck over the interior, leaving
# door-top rails (|y| 0.78..0.83), cowl (x>2.36) and rear deck (x<-0.40)
body += " | cut(box(2.76,1.56,0.50),at=(0.98,0,1.15))"
s.append(f"body = {body} | {PAINT} | smooth(angle=38)")

# ---- glasshouse: loft minus inset loft = thin shell, open at top
# (roof covers it). Windshield base fwd 2.44 @ z1.00 -> header 2.04 @
# z1.58 (35 deg rake, as calibrated in the sim); near-vertical hatch.
cabin = [
    (1.00, 2.44, -0.68, 0.800, 0.18),
    (1.15, 2.34, -0.67, 0.792, 0.17),
    (1.30, 2.23, -0.66, 0.780, 0.16),
    (1.44, 2.14, -0.63, 0.762, 0.15),
    (1.58, 2.04, -0.59, 0.738, 0.15),
    (1.66, 1.98, -0.52, 0.700, 0.14),
]
inner = [  # inset ~35 mm, pokes through top/bottom to open the shell
    (0.96, 2.40, -0.64, 0.765, 0.16),
    (1.15, 2.30, -0.63, 0.757, 0.15),
    (1.30, 2.19, -0.62, 0.745, 0.14),
    (1.44, 2.10, -0.59, 0.727, 0.13),
    (1.58, 2.00, -0.55, 0.703, 0.13),
    (1.72, 1.90, -0.45, 0.650, 0.12),
]
s.append(f'glass = {loft_secs(cabin)} | cut({loft_secs(inner)})'
         ' | mat("glass",color=(0.30,0.45,0.58),roughness=0.08,alpha=0.22,double_sided=true)')

# ---- roof: lofted, crowned (sections shrink toward the top, max
# height 1.695) instead of the old flat slab.
roof = [
    (1.595, 2.04, -0.60, 0.725, 0.16),
    (1.635, 2.01, -0.57, 0.705, 0.15),
    (1.670, 1.97, -0.52, 0.670, 0.14),
    (1.695, 1.90, -0.44, 0.605, 0.13),
]
s.append(f"roof = {loft_secs(roof)} | {PAINT} | smooth(angle=38)")
# drip rails along the roof edges
for sd, y in [("L", 0.715), ("R", -0.715)]:
    s.append(f'rail{sd} = box(2.42,0.035,0.035) | bevel(all,w=0.012,segs=2)'
             f' | move(0.72,{y},1.615) | {PAINT}')

# ---- pillars (exterior layer; sim keeps its light interior trim
# pillars just inboard of these). A-pillar follows the windshield rake.
for sd, y in [("L", 0.795), ("R", -0.795)]:
    sgn = 1 if y > 0 else -1
    s.append(f'pillarA{sd} = box(0.64,0.045,0.085) | rot({10*sgn},61,0)'
             f' | move(2.18,{0.755*sgn},1.27) | {PAINT}')
    s.append(f'pillarB{sd} = box(0.075,0.04,0.58) | move(1.02,{y*0.985:.3f},1.29) | {DARK}')
    s.append(f'pillarC{sd} = box(0.16,0.04,0.58) | move(-0.24,{y*0.975:.3f},1.29) | {PAINT}')

# ---- waistline / door shut-lines / handles / sill: thin dark inlays
# sitting ~2-6 mm proud of the flank (embedded 6 mm so no float gap).
for sd, sgn in [("L", 1), ("R", -1)]:
    y = 0.844 * sgn
    s.append(f'waist{sd} = box(2.95,0.012,0.02) | move(0.82,{y},0.945) | {SEAM}')
    s.append(f'crease{sd} = box(2.70,0.012,0.016) | move(0.80,{0.848*sgn},0.56) | {SEAM}')
    s.append(f'sill{sd} = box(2.55,0.014,0.035) | move(0.85,{0.842*sgn},0.24) | {DARK}')
    for nm, x in [("DoorF", 1.98), ("DoorB", 1.04), ("DoorR", -0.32)]:
        s.append(f'{nm}{sd} = box(0.016,0.012,0.60) | move({x},{y},0.65) | {SEAM}')
    for nm, x in [("handleF", 1.16), ("handleR", 0.88)]:
        s.append(f'{nm}{sd} = box(0.17,0.025,0.035) | bevel(all,w=0.012,segs=2)'
                 f' | move({x},{0.852*sgn},0.88) | {PAINT}')

# ---- front face: swept headlamps + DRL + indicator, slim upper
# grille with chrome bar, lower intake with slats, fog lamps, plate.
for sd, sgn in [("L", 1), ("R", -1)]:
    s.append(f'head{sd} = box(0.10,0.40,0.13) | bevel(all,w=0.035,segs=3)'
             f' | rot(0,0,{-10*sgn}) | move(3.50,{0.54*sgn},0.72)'
             ' | mat("head",color=(0.82,0.90,0.98),metallic=0.4,roughness=0.15,emissive=(0.25,0.30,0.36))')
    s.append(f'drl{sd} = box(0.03,0.34,0.028) | rot(0,0,{-10*sgn})'
             f' | move(3.545,{0.54*sgn},0.775)'
             ' | mat("drl",color=(0.95,0.98,1.0),emissive=(0.7,0.75,0.8))')
    # indicator segment: named for main.gd lamp logic (left = y+ here)
    s.append(f'indicatorF{sd} = box(0.10,0.13,0.10) | bevel(all,w=0.03,segs=2)'
             f' | rot(0,0,{-18*sgn}) | move(3.47,{0.72*sgn},0.72)'
             ' | mat("amber",color=(0.85,0.45,0.08),emissive=(0.30,0.14,0.02))')
    s.append(f'fog{sd} = cyl(0.045,0.04,segs=20,axis=x) | move(3.51,{0.63*sgn},0.36)'
             ' | mat("fog",color=(0.85,0.90,0.95),emissive=(0.2,0.22,0.25))')
s.append(f'grille = box(0.05,0.84,0.10) | bevel(all,w=0.02,segs=2) | move(3.545,0,0.64) | {DARK}')
s.append(f'grilleBar = box(0.03,0.90,0.035) | move(3.565,0,0.66) | {CHROME}')
s.append('emblem = cyl(0.045,0.025,segs=24,axis=x) | move(3.575,0,0.66) | ' + CHROME)
s.append(f'intake = box(0.05,1.08,0.20) | bevel(all,w=0.03,segs=2) | move(3.53,0,0.34) | {DARK}')
for i, z in enumerate([0.28, 0.34, 0.40]):
    s.append(f'intakeSlat{i} = box(0.02,1.00,0.018) | move(3.555,0,{z}) | {CHROME}')
s.append('plateF = box(0.02,0.33,0.15) | move(3.56,0,0.515)'
         ' | mat("plate",color=(0.92,0.93,0.94),roughness=0.5)')

# ---- rear face: tail lamps (brake nodes for main.gd), indicators,
# hatch shut-line, plate, bumper trim.
for sd, sgn in [("L", 1), ("R", -1)]:
    s.append(f'brake{sd} = box(0.05,0.34,0.20) | bevel(all,w=0.025,segs=2)'
             f' | move(-0.685,{0.58*sgn},0.94)'
             ' | mat("tail",color=(0.65,0.06,0.09),emissive=(0.28,0.02,0.03))')
    s.append(f'indicatorR{sd} = box(0.05,0.12,0.09) | move(-0.685,{0.78*sgn},0.94)'
             ' | mat("amber2",color=(0.85,0.45,0.08),emissive=(0.30,0.14,0.02))')
s.append(f'hatchLine = box(0.015,1.30,0.018) | move(-0.705,0,1.06) | {SEAM}')
s.append('plateR = box(0.02,0.33,0.165) | move(-0.70,0,0.78)'
         ' | mat("plate2",color=(0.92,0.93,0.94),roughness=0.5)')
s.append(f'bumperTrimR = box(0.03,1.35,0.06) | move(-0.70,0,0.42) | {DARK}')
s.append(f'bumperTrimF = box(0.03,1.30,0.05) | move(3.465,0,0.20) | {DARK}')

# ---- mirrors: housing centre/size EXACTLY the sim's (±0.90 lateral,
# fwd 2.18, z 1.14, 0.20 wide x 0.13 high x 0.06 deep) so the sim's
# reflective quads (fwd 2.10) sit on their rear faces; plus stalks.
for sd, sgn in [("L", 1), ("R", -1)]:
    s.append(f'mirror{sd} = box(0.06,0.20,0.13) | bevel(all,w=0.028,segs=3)'
             f' | move(2.18,{0.90*sgn},1.14) | {PAINT}')
    s.append(f'mirrorStalk{sd} = box(0.05,0.15,0.045) | rot({-18*sgn},0,0)'
             f' | move(2.14,{0.835*sgn},1.075) | {PAINT}')
    s.append(f'mirrorBase{sd} = box(0.10,0.03,0.12) | move(2.13,{0.80*sgn},1.04) | {DARK}')

# ---- wheels (standalone renders; main.gd hides these and keeps its
# steering/spinning wheels): tyre + rim + 5 spokes + hub cap.
for i, (x, y) in enumerate([(2.75, 0.745), (2.75, -0.745),
                            (0, 0.7425), (0, -0.7425)]):
    sgn = 1 if y > 0 else -1
    s.append(f'wheel{i} = cyl(0.311,0.185,segs=36,axis=y) | move({x},{y},0.311)'
             ' | mat("tire",color=(0.05,0.05,0.06),roughness=0.95)')
    s.append(f'rim{i} = cyl(0.195,0.19,segs=28,axis=y) | move({x},{y},0.311)'
             ' | mat("rim",color=(0.22,0.23,0.25),metallic=0.7,roughness=0.4)')
    s.append(f'hub{i} = cyl(0.055,0.20,segs=16,axis=y) | move({x},{y},0.311) | ' + CHROME)
    for k in range(5):
        a = k * 72
        s.append(f'spoke{i}_{k} = box(0.30,0.02,0.055) | rot(0,{a},0)'
                 f' | move({x},{y + 0.098*sgn:.3f},0.311)'
                 ' | mat("spoke",color=(0.72,0.74,0.77),metallic=0.8,roughness=0.3)')

# ---- interior placeholders (hidden in sim; dash top 1.06 stays below
# the 1.29 eye line even if shown). RHD: driver y=-0.38.
s.append('dash = box(0.42,1.42,0.24) | bevel(all,w=0.06,segs=2) | move(2.08,0,0.94)'
         ' | mat("dash",color=(0.16,0.16,0.18),roughness=0.85)')
for nm, y in [("seatDriver", -0.38), ("seatPass", 0.38)]:
    s.append(f'{nm} = box(0.52,0.52,0.14) | bevel(all,w=0.05,segs=2) | move(1.35,{y},0.62)'
             ' | mat("seat",color=(0.32,0.33,0.38),roughness=0.95)')
    s.append(f'{nm}Back = box(0.14,0.52,0.62) | bevel(all,w=0.05,segs=2) | rot(0,-12,0)'
             f' | move(1.08,{y},0.95) | mat("seat2",color=(0.32,0.33,0.38),roughness=0.95)')
s.append('wheel_steer = torus(0.186,0.022,segs=36,rings=10) | rot(0,68,0)'
         ' | move(2.01,-0.38,0.98) | mat("steer",color=(0.12,0.12,0.13),roughness=0.7)')

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sienta_class.sculta")
open(out, "w").write("\n".join(s) + "\n")
print(f"wrote {out}: {len(s)} parts")
