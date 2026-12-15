# Toyota Sienta dimensions research (MXP10, 2022-)

Research date: 2026-12-13. Scope: current third-generation Sienta
(MXPC10G gasoline / MXPL10G hybrid / MXPL15G hybrid E-Four), with
second-generation XP170 differences noted where relevant. This is a
research note only; no game code was changed for it.

## Short answer

Yes, dimensions should be checked against concrete data where they are
published — and several current model values can be corrected from
official Toyota data (height, overhangs, mirror overall width, hip
point). But A/B/C pillar widths, windshield rake, dashboard/hood
heights and the driver eye point are **not published by Toyota** in any
source found (catalog spec sheets, Toyota FAQ, JNCAP reporting, parts/
accessory listings). For those, the honest approach is: estimate from
photos/diagrams/accessory fitment data, state the method and
uncertainty, and keep them adjustable parameters. Pillar *angular*
width from the eye point (the blind-spot size, roughly 5-10 degrees)
matters more for training than the physical width in mm.

## Published values (official Toyota Japan unless noted)

### Exterior / chassis (MXP10)

- Length 4,260 mm, width 1,695 mm, height 1,695 mm (2WD) /
  1,715 mm (E-Four). Wheelbase 2,750 mm.
- Tread front/rear 1,490/1,485 mm (E-Four 1,485/1,485).
- Minimum turning radius 5.0 m (standard 15-inch tire; a secondary
  source reports 5.3 m with optional 16-inch wheels — unverified
  against the official sheet).
- Minimum ground clearance 140 mm (in-house measurement).
- Front bumper overhang approx. 810 mm, rear approx. 700 mm
  (810 + 2,750 + 700 = 4,260, consistent). Toyota FAQ, "approximate".
- Overall width including door mirrors: approx. 2,000 mm unfolded,
  1,745 mm folded. Tire outer-to-outer width 1,675/1,670 mm (2WD).
- Tires: 185/65R15 on 15x5.5J across grades in the current catalog
  (no 195/50R16 fitment found for Japanese MXP10; that size appears on
  XP170 / overseas models).
- Vehicle weight: gasoline 2WD approx. 1,280-1,310 kg; hybrid 2WD
  approx. 1,330-1,370 kg; hybrid E-Four approx. 1,390-1,430 kg
  (bracketed figures in the spec sheet). Exact per-grade mapping is
  hard to read from the PDF text extraction; ranges are reliable.

### Interior (MXP10)

- Interior length x width x height: 2,545 x 1,530 x 1,300 mm
  (7-seat) / 2,030 x 1,530 x 1,300 mm (5-seat), in-house measurement.
- Front seat hip point height above ground: approx. 625 mm (2WD),
  645 mm (E-Four), driver seat at neutral height adjustment
  (60 mm travel, +/-30 mm). Passenger seat same, not adjustable.
  Second row approx. 710-735 mm, third row approx. 730 mm.
  Official Toyota FAQ; unladen, full fuel.
- Floor height 330 mm (350 mm E-Four); sliding-door opening height
  1,200 mm; front/rear couple distance max 1,000 mm.
- Side window vertical extent increased 80 mm vs XP170 (developer
  statement via press); absolute size not published.
- Front head clearance increased 60 mm vs XP170 (press summary of
  Toyota material); absolute value not published.

### XP170 (2015-2022) differences

- Same length/width/wheelbase; height 1,675 mm (4WD 1,695).
- Tread 1,480/1,480 (4WD 1,485/1,470); turning radius 5.2 m
  (5.8 m with 16-inch tires); ground clearance 145 mm (4WD 130).
- Interior 2,535 x 1,470 x 1,280 mm (7-seat): narrower and lower
  cabin than MXP10. Weight approx. 1,320-1,380 kg in late catalogs.
- Door mirrors mounted at the A-pillar base (MXP10: on the door
  panel, reducing the diagonal blind spot).

## Not published — estimates and indirect evidence

### Pillars (A/B/C width and rake)

No published widths found. Qualitative reporting: MXP10 A-pillar is
"somewhat thick" at the dashboard base for crash safety but pulled
toward the occupants so it intrudes less into the forward view; there
is a large triangular quarter window ahead of the front door glass;
C-pillar is thick with a small rear quarter window (rear visibility
criticism). JNCAP 2022: five-star, crash safety 86.33/100 — reports
give scores, not pillar dimensions.

Estimation method for the model: typical modern compact-car A-pillar
trim width is roughly 70-110 mm at eye height (wider at the base);
B-pillar trim roughly 70-100 mm; C/D-pillar much wider, 150-300 mm
along the body side. Uncertainty at least +/-30%. The training-relevant
check is angular width from the eye point: at ~0.75 m distance a
90 mm effective width subtends ~7 degrees, inside the 5-10 degree
blind-zone range. Current model A-pillar box is 70 x 90 mm rotated
24 degrees from vertical, which is in the plausible band; the rake
angle itself is unverified (photo impression: MXP10 windshield/A-pillar
rake looks like roughly 28-35 degrees from vertical, i.e. more raked
than the model's 24 degrees — low confidence, needs photo measurement
against known wheelbase).

### Windshield size/rake, side windows

Toyota does not publish glass dimensions. Accessory evidence: sunshade
fitment for MXP10 is 1,300 x 750 mm (BONFORM table via secondary
articles) — that is a shade that fits inside, so the glass opening is
approximately that size or slightly larger, trapezoidal (wider at the
base). Current model windshield is a 1,526 x 780 mm rectangle, i.e.
probably ~150-200 mm too wide (it spans nearly the full interior
width at a height where the body tapers). Side glass absolute sizes
not found; only the +80 mm vertical increase vs XP170.

### Mirrors

- Overall width with mirrors 2,000 mm (official) => mirror outer edge
  is 152.5 mm outboard of the 1,695 mm body on each side.
- Mirror glass approx. 150 x 90 mm (elliptical anti-fog film fitment
  for MXP10; film is smaller than the glass, so glass is roughly
  160-180 x 100-110 mm). Housing therefore roughly 190-210 x
  120-140 mm. Current model housing 200 x 130 mm is plausible, but
  its centre at x = +/-0.9375 m makes overall width 2,075 mm,
  75 mm too wide vs official. Centre should be about +/-0.90 m.
- Interior mirror size not found; typical Toyota unit ~240 x 65 mm
  (accessory wide mirrors for Sienta are 242 x 68 mm). Current model
  260 x 90 mm housing is a bit large.

### Steering wheel diameter

Not in Toyota specs. Aftermarket evidence: XP170 stock wheel outer
diameter 372 mm (REAL steering listing: theirs 366 mm, stock 372 mm);
cover fitments for MXP10/XP170 span 365-380 mm. Current model torus
outer diameter is 356 mm — about 15 mm small. Use ~370 mm.

### Dashboard height, hood height/length

Not published. Press: dashboard top is flat and low, beltline low.
Current model: dash top pad 0.93-1.00 m, hood cowl 1.03 m sloping to
nose 0.85 m at 3.50 m forward of the rear axle, hood panel length
~1.10 m from cowl (2.40 m) to nose. These are estimates; the cowl
position is constrained by the windshield base and the 810 mm front
overhang, but absolute heights are unverified (+/-50 mm at least).
Photo-based measurement against the 1,695 mm height / 2,750 mm
wheelbase would narrow this.

### Driver eye point

Toyota does not publish an eye point. Anchor data: hip (H) point
625 mm (2WD neutral). SAE J941 / ISO 4513 eyellipse method: eye
centroid is roughly 630-660 mm above the H-point for a mid-size
driver (formula Z = H30 + 638 mm class-A centroid, before seat-back
angle corrections), and the H-point-to-eye vector tilts rearward with
seat-back angle. That puts eye height at roughly 1.25-1.29 m for a
mid-size driver at neutral seat height, up to ~1.32 m with the seat
raised fully (+30 mm) or a taller driver. Current model eye height
1.34 m is at/above the top of that range — plausible only for a tall
driver with seat up. A defensible default is ~1.28-1.30 m, with seat
height adjustment covering 1.25-1.35 m. Eye longitudinal position
(1.55 m ahead of rear axle) and lateral offset (0.38 m) remain
estimates; lateral is consistent with interior width 1,530 mm and
typical seat centre spacing ~760 mm.

## Comparison table

| Item | Researched value | Source | Current model | Difference | Action |
|---|---|---|---|---|---|
| Length | 4,260 mm | Toyota spec | 4,260 mm | 0 | none |
| Width | 1,695 mm | Toyota spec | 1,695 mm | 0 | none |
| Height | 1,695 (2WD) / 1,715 (E-Four) | Toyota spec/FAQ | 1,675 mm (XP170 value) | -20 mm | update to 1,695 |
| Wheelbase | 2,750 mm | Toyota spec | 2,750 mm | 0 | none |
| Tread F/R | 1,490/1,485 mm | Toyota spec | 1,490 single value | rear -5 mm | split F/R |
| Turning radius | 5.0 m | Toyota spec | implied by 35 deg max steer (rear-axle radius 3.93 m; outer corner ~5.97 m) | definitions differ | verify max steer angle against 5.0 m (likely slightly less lock) |
| Ground clearance | 140 mm | Toyota spec | not modelled | — | optional |
| Front overhang | ~810 mm | Toyota FAQ | 830 mm | +20 mm | update |
| Rear overhang | ~700 mm | Toyota FAQ | 680 mm | -20 mm | update |
| Tire | 185/65R15 (radius 311 mm) | Toyota spec | 185 mm wide, r=311 mm | 0 | none |
| Weight | 1,280-1,430 kg by grade | Toyota spec | 1,400 kg incl. driver | within range | note grade assumed |
| Interior L/W/H | 2,545/1,530/1,300 mm | Toyota spec | cabin box approx. 2,700 long, 1,526 wide glass | width ok | check cabin length vs interior length definition |
| Hip point height | ~625 mm (2WD) | Toyota FAQ | cushion top ~705 mm (H-point inside cushion, not directly comparable) | — | anchor eye height to 625 mm |
| Eye height | ~1.25-1.32 m estimated (H + SAE eyellipse) | SAE J941/ISO 4513 + Toyota FAQ | 1.34 m | possibly +20-60 mm high | lower default to ~1.29 m, keep adjustable |
| Eye lateral/longitudinal | not published; ~0.38 m lateral plausible | estimate | 0.38 m / 1.55 m | unverified | keep, mark estimate |
| A-pillar width | not published; ~70-110 mm trim estimated | qualitative press + class estimate | 70 x 90 mm box, 24 deg rake | plausible; rake maybe too upright | photo-measure rake; keep adjustable |
| B-pillar width | not published; ~70-100 mm estimated | class estimate | 70 x 90 mm | plausible | keep |
| C/D-pillar | thick, small quarter window (qualitative) | press/owner reports | C 90 x 160 mm, D 140 mm wide | plausible | keep |
| Windshield | ~1,300 x 750 mm opening approx. (shade fitment) | accessory fitment | 1,526 x 780 mm rectangle | ~200 mm too wide | narrow + trapezoid |
| Side windows | +80 mm vertical vs XP170; absolute unknown | Toyota via press | 620 mm tall glass band | unverified | keep, mark estimate |
| Door mirror housing | ~190-210 x 120-140 mm; overall width 2,000 mm | Toyota FAQ + film fitment | 200 x 130 mm at x=+/-0.9375 (overall 2,075) | 75 mm too wide overall | move centre to ~+/-0.90 m |
| Interior mirror | ~240 x 65 mm typical | accessory listing | 260 x 90 mm | slightly large | shrink a little |
| Steering wheel | ~372 mm stock (XP170); MXP10 covers 365-380 | aftermarket listings | 356 mm outer | -16 mm | enlarge to ~370 mm |
| Dashboard top height | not published; "flat and low" | press | 0.93-1.00 m | unverified | photo-measure |
| Hood height/length | not published | — | cowl 1.03 m, nose 0.85 m, panel ~1.10 m | unverified | photo-measure |
| Seat cushion/backrest size | not published | — | 540-560 mm wide cushion | unverified, typical | keep |

## A-pillar / windshield rake fix (2026-12-15)

User screenshot showed the A-pillar slanting the wrong way and hiding
the door mirror. Root cause was a sign error, not just an estimate:
rotation.x = -24 deg in Godot's -Z-forward frame leans the pillar top
FORWARD (top fwd 2.35/y 1.71, base fwd 1.99/y 0.89), so at mirror
height the pillar sat at the same bearing as the mirror (~37 deg right
from the eye) and occluded it. A real windshield/A-pillar top is
REARWARD of its base.

Fixed geometry (photo-estimated, rake in the 28-35 deg range noted
above): windshield base fwd 2.42/y 1.03 (cowl), header fwd 2.02/y 1.60,
rake 35 deg from vertical; A-pillar base fwd 2.34/y 0.98 to top
fwd 1.98/y 1.62, rake 29 deg, trim section 50x75 mm. Door mirror
door-mounted per MXP10 at x +/-0.90, fwd 2.18, ahead of the door-glass
front edge (fwd 1.90), with a triangular quarter window between
pillar, beltline and door frame. Bearings from the eye (x 0.38,
fwd 1.55): right pillar ~29 deg right at mirror height, right mirror
~40 deg right/11 deg down (clears by ~11 deg); left mirror ~64 deg
left vs left pillar ~59 deg. Press/owner reports agree qualitatively:
large triangular window, mirror moved from A-pillar base to door panel,
a visible gap between pillar and mirror, good diagonal visibility
(Car Watch / CARPRIME below). Exact rake/base/top remain unpublished;
photo measurement against wheelbase is still the way to tighten them.

## Sources

- Toyota Sienta spec sheet (MXP10, current): https://toyota.jp/pages/contents/sienta/003_p_001/pdf/sienta_spec_202511.pdf
- Toyota Sienta spec sheet (XP170, 2022-04): https://toyota.jp/pages/contents/sienta/002_p_003/4.0/pdf/spec/sienta_spec_202204.pdf
- Toyota FAQ, dimensions: https://toyota.jp/faq/show/11430.html
- Toyota FAQ, overhangs/mirror width: https://toyota.jp/faq/show/11967.html
- Toyota FAQ, hip point heights: https://toyota.jp/faq/show/9410.html?back=front%2Fcategory%3Ashow&category_id=23&page=1&site_domain=default&sort=sort_adjust_value&sort_order=desc
- Kakaku magazine, MXP10 launch comparison (side window +80 mm, A-pillar): https://kakakumag.com/car/?id=18815
- Car Watch MXP10 test drive (visibility, A-pillar, triangular window): https://car.watch.impress.co.jp/docs/news/impression/1440746.html
- CARPRIME visibility review (mirror moved to door, triangular window): https://car-me.jp/reviews/articles/14043
- Paul Tan MXP10 debut (floor height 330 mm, couple distance): https://paultan.org/2022/08/23/2022-toyota-sienta-debuts-in-japan/
- JNCAP 2022 results via Response: https://response.jp/article/2023/03/29/369213.html
- REAL steering listing, XP170 stock diameter 372 mm: https://item.rakuten.co.jp/auc-tire8/real-p130-lpb-rd-sienta/
- Mirror film fitment 150 x 90 mm: https://item.rakuten.co.jp/auc-mobilemaster/nk-f-ca-af-2s-sienta10-90-150mm/
- Sunshade fitment summary (BONFORM table): https://sienta-life.com/sienta-sunshade-recommended/
- SAE J941 eyellipse (2002 revision text): https://kkk.kqqw.com/bzgf2/BZ-373B9833CD5B7CC320201130ha.pdf
- ISO 4513:2022 eyellipse method: https://standards.iteh.ai/catalog/standards/iso/22b19872-b871-4312-bc74-0e96d2513530/iso-4513-2022?srsltid=AfmBOop9b4YnNJQ-ejddfG0a0VLVbuA8VT_a5CpcVTnD0SSHWVubU5b_

## Unverified / to measure from photos

Pillar widths and rake, windshield rake, dashboard/hood heights,
side-glass absolute sizes, seat dimensions, eye longitudinal position.
Recommended next step: measure a side-profile press photo using the
known 2,750 mm wheelbase and 1,695 mm height as scale references
(wheel centres are unambiguous), and a front photo using 1,695 mm
width; expect +/-20-40 mm accuracy on heights/positions and
+/-2-3 degrees on rake angles. That is better than the current
guesses but still not factory data, and should stay labelled as
photo-estimated.
