"""Pickleball flair: four pickleball motifs drawn in the style of every theme.

With the "Pickleball flair" setting on, the four hero places swap their usual artwork for a pickleball motif:

  home           a heart-shaped pickleball
  boot-disk      a court with its net
  external-disk  two crossed paddles with a ball
  network-disk   a flaming ball streaking over a low net

The motifs are the same in every theme. What changes is the style: each theme has a STYLES entry with its
colours and finishing touches (glowing outlines, snow caps, wood grain, gloss, hard shadows). The 8-Bit theme
is pixelated afterwards by gen.py like the rest of its artwork, and the dark versions come from the theme's night
palette (night.py), except Pickleball, which draws its own floodlit night court.
All artwork is original.
"""
import math

import places
from places import DEFS, SIZE, lin

FLAIR_PLACES = ["home", "boot-disk", "external-disk", "network-disk"]

EXTRA_DEFS = (
    '<filter id="hard" x="-20%" y="-20%" width="150%" height="150%">'
    '<feDropShadow dx="10" dy="10" stdDeviation="0" flood-color="#000" flood-opacity=".85"/></filter>'
    '<filter id="hardsoft" x="-20%" y="-20%" width="150%" height="150%">'
    '<feDropShadow dx="5" dy="6" stdDeviation="1.5" flood-color="#000" flood-opacity=".4"/></filter>'
    # Highlights use named colours so the night palette (which recolours hex values) leaves them white.
    + '<linearGradient id="shine" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="white" stop-opacity=".9"/>'
    '<stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient>'
)

# Shared defaults: the screensaver's court colours and a classic yellow-green ball.
BASE = dict(
    ball="#d8f23e", hole="#9cb817", court="#2f7fd6", court2="#1c5fae", kitchen="#3aa35a", line="#ffffff",
    net="#22262e", mesh="#8a93a3", post="#5a6270", tape="#ffffff",
    face="#2f86ff", face2="#1650c0", edge="#0e1f3d", grip="#1b1b22", tapec="#f2f2f2",
    flame=("#ff3d1f", "#ff9a1f", "#ffe45a"),
    rim=None,          # an outline colour drawn over the silhouettes
    rim_glow=False,    # the outline glows (neon, holograms, phosphor)
    line_glow=False,   # court lines glow
    stroke_w=6,        # outline width when `rim` is set
    shadow="oshadow",  # filter under the whole object: oshadow, hard, hardsoft or None
    hole_glow=False,   # the ball's holes are lit from inside (a carved pumpkin)
    snow=False, grain=False, gloss=False,
    stripes=None,      # a colour: diagonal hazard stripes across the paddle faces
    lights=False,      # floodlight glows (Pickleball at night)
    holly=False,       # a sprig of holly where the crossed paddles meet
)

STYLES = {
    "halloween": dict(
        ball="#ff8a1c", hole="#ffe066", hole_glow=True, court="#3b2a4a", court2="#2a1d36", kitchen="#4f6b1f",
        line="#ffb21a", net="#1a1020", mesh="#6b5a80", post="#2a1f33", tape="#ffb21a",
        face="#2a2234", face2="#15101c", edge="#ff8a1c", grip="#3a2a1a", tapec="#8cff5a",
        flame=("#7cf04a", "#c6ff7a", "#e3ffcf")),
    "winter-holiday": dict(
        ball="#d7263d", hole="#8e1426", court="#1f6b40", court2="#174f30", kitchen="#dfe9f2", line="#ffffff",
        net="#0f2a1a", mesh="#9fb8a8", post="#c8102e", tape="#ffffff",
        face="#c8102e", face2="#8e0b20", edge="#ffd54a", grip="#1f6b40", tapec="#ffffff",
        flame=("#ff7a1a", "#ffb84a", "#ffe28a"), snow=True),
    "thanksgiving": dict(
        ball="#e8892b", hole="#8a4a12", court="#8a5a2b", court2="#6b4220", kitchen="#c79a3a", line="#f6e7c8",
        net="#3b2412", mesh="#a88a6a", post="#5a3a1e", tape="#f6e7c8",
        face="#b5651d", face2="#7a3e10", edge="#3b2412", grip="#2a1a0e", tapec="#f6d568",
        flame=("#c2410c", "#f08a24", "#f6d568"), grain=True),
    "valentine": dict(
        ball="#ff5c8a", hole="#c21d55", court="#ff9ab8", court2="#f06a96", kitchen="#ffd0dc", line="#ffffff",
        net="#7a1035", mesh="#e3a0b8", post="#b0174a", tape="#ffffff",
        face="#e0245e", face2="#a3123f", edge="#5c0a24", grip="#3a0a1a", tapec="#ffd0dc",
        flame=("#ff2e63", "#ff7aa2", "#ffd6e2")),
    "harvest": dict(
        ball="#f2c14e", hole="#a8781a", court="#7a8a3a", court2="#5f6e2b", kitchen="#c9a45a", line="#fff4d6",
        net="#3a2410", mesh="#b39a72", post="#6b4220", tape="#fff4d6",
        face="#a8642e", face2="#6e3c16", edge="#4a2409", grip="#2b1a0b", tapec="#e8c66a",
        flame=("#b8320f", "#e8742a", "#ffd27a"), grain=True),
    "scifi-hud": dict(
        ball="#5ff0ff", hole="#0b5f6e", court="#0e2a3d", court2="#0a1f2e", kitchen="#123a4a", line="#45f0ff",
        net="#061018", mesh="#2a7f9a", post="#2b3e4f", tape="#7df7ff",
        face="#16324a", face2="#0b1e30", edge="#45f0ff", grip="#2b3e4f", tapec="#45f0ff",
        flame=("#1a8cff", "#45f0ff", "#d8fdff"), rim="#7df7ff", rim_glow=True, line_glow=True, stroke_w=4),
    "synthwave-84": dict(
        ball="#ffcf4a", hole="#c2561e", court="#2a1450", court2="#1c0d38", kitchen="#8a3de0", line="#f0478c",
        net="#120626", mesh="#8a3de0", post="#3a1a6a", tape="#ffcf4a",
        face="#f0478c", face2="#8a3de0", edge="#1a0b2e", grip="#2a1450", tapec="#ff8a3d",
        flame=("#f0478c", "#ff8a3d", "#ffcf4a"), line_glow=True),
    "neon-arcade": dict(
        ball="#ffe36b", hole="#b8860b", court="#140f3a", court2="#0c0a24", kitchen="#1f1a5a", line="#ff4fd8",
        net="#05040f", mesh="#3a33a0", post="#2a2470", tape="#45f0ff",
        face="#1a1440", face2="#0c0a24", edge="#ff4fd8", grip="#2a2470", tapec="#45f0ff",
        flame=("#ff4fd8", "#ff8adf", "#ffe36b"), rim="#ff4fd8", rim_glow=True, line_glow=True, stroke_w=5),
    "green-phosphor": dict(
        ball="#35ff6a", hole="#0b4a1e", court="#0c1f12", court2="#08160c", kitchen="#11331c", line="#35ff6a",
        net="#050a06", mesh="#1f7a3a", post="#1a2b1e", tape="#35ff6a",
        face="#0e2a16", face2="#07160b", edge="#35ff6a", grip="#1a2b1e", tapec="#35ff6a",
        flame=("#0f8a35", "#35ff6a", "#c8ffd6"), rim="#35ff6a", rim_glow=True, line_glow=True, stroke_w=4),
    "8-bit-pixel": dict(
        ball="#ffe14d", hole="#b07a00", court="#3a6bd6", court2="#2a4ea0", kitchen="#3db04a", line="#ffffff",
        net="#1a1a2a", mesh="#7a7a9a", post="#5a3a1a", tape="#ffffff",
        face="#e23b3b", face2="#a01e1e", edge="#2b1600", grip="#2b1600", tapec="#ffe14d",
        flame=("#e23b3b", "#ff8a1c", "#ffe14d"), rim="#2b1600", stroke_w=10, shadow=None),
    "platinum-classic": dict(
        ball="#d8f23e", hole="#8aa010", court="#9a9aae", court2="#7e7e94", kitchen="#b8b8c8", line="#ffffff",
        net="#3a3a4a", mesh="#6a6a7a", post="#5a5a6a", tape="#ffffff",
        face="#c8c8d4", face2="#9a9aae", edge="#24244f", grip="#5a5a6a", tapec="#e8e8f0",
        flame=("#4a4ab0", "#8a8ae0", "#e0e0ff"), rim="#15152b", stroke_w=4, shadow="hardsoft"),
    "nineties-desktop": dict(
        ball="#ffff55", hole="#a0a000", court="#008080", court2="#006060", kitchen="#00a050", line="#ffffff",
        net="#010101", mesh="#808080", post="#808080", tape="#ffffff",
        face="#00007a", face2="#000058", edge="#010101", grip="#808080", tapec="#c0c0c0",
        flame=("#ff0000", "#ff8000", "#ffff00"), rim="#010101", stroke_w=4, shadow="hard"),
    "aqua-gloss": dict(
        ball="#d8f23e", hole="#9cb817", court="#4aa8ff", court2="#1f6fd1", kitchen="#5fd08a", line="#ffffff",
        net="#2a3a5a", mesh="#9ab8dc", post="#7a8aa8", tape="#ffffff",
        face="#5fb4ff", face2="#1f6fd1", edge="#0b3f8f", grip="#2a3a5a", tapec="#cfe2f6",
        flame=("#ff5a1f", "#ffa21f", "#fffffe"), gloss=True),
    "skull-and-stripes": dict(
        ball="#f6f6f2", hole="#7a7a80", court="#8a8a90", court2="#5c5c62", kitchen="#b4b4b8", line="#ffffff",
        net="#141416", mesh="#4a4a50", post="#26262b", tape="#f6f5f0",
        face="#f3f2ee", face2="#b4b2ac", edge="#121214", grip="#1d1d21", tapec="#9a9aa0",
        flame=("#55555c", "#b4b4ba", "#ffffff"), stripes="#26262b"),
    "skull-and-stripes-color": dict(
        ball="#f6f6f2", hole="#7a7a80", court="#8a8a90", court2="#5c5c62", kitchen="#b4b4b8", line="#ffffff",
        net="#141416", mesh="#4a4a50", post="#26262b", tape="#f6f5f0",
        face="#fbfaf6", face2="#d6d2ca", edge="#121214", grip="#1d1d21", tapec="#9a9aa0",
        flame=("#55555c", "#b4b4ba", "#ffffff"), stripes="#d42a2e"),
    "skull-and-stripes-christmas": dict(
        ball="#d62828", hole="#7a1010", court="#1f6b40", court2="#174f30", kitchen="#c8102e", line="#ffffff",
        net="#151826", mesh="#58637d", post="#151826", tape="#fbfaf6",
        face="#fdfcf8", face2="#e0dbd2", edge="#151826", grip="#1d2130", tapec="#c9ced8",
        flame=("#e2401c", "#ff9a2a", "#ffe38a"), stripes="#d42a2a", holly=True),
}

# Themes that draw their own dark version (`native_dark` in places.py) and are not Pickleball list their night
# style here, applied over the light one.
STYLES_DARK = {
    "skull-and-stripes": dict(
        ball="#ececea", hole="#55555c", court="#26262a", court2="#141417", kitchen="#34343a", line="#f0f0f0",
        net="#050506", mesh="#5a5a62", post="#3a3a40", tape="#f0f0f0",
        face="#45454c", face2="#121215", edge="#050506", grip="#0c0c0e", tapec="#5a5a62",
        flame=("#8a8a92", "#dcdce0", "#ffffff"), stripes="#9a9aa2", rim="#f4f4f4", rim_glow=True, line_glow=True,
        stroke_w=4),
    "skull-and-stripes-color": dict(
        ball="#ececea", hole="#55555c", court="#26262a", court2="#141417", kitchen="#34343a", line="#f0f0f0",
        net="#050506", mesh="#5a5a62", post="#3a3a40", tape="#f0f0f0",
        face="#f2efe8", face2="#c4bfb6", edge="#050506", grip="#0c0c0e", tapec="#5a5a62",
        flame=("#8a8a92", "#dcdce0", "#ffffff"), stripes="#d42a33", rim="#f4f4f4", rim_glow=True, line_glow=True,
        stroke_w=4),
    "skull-and-stripes-christmas": dict(
        ball="#d62828", hole="#7a1010", court="#123a26", court2="#0b2618", kitchen="#6e0f18", line="#f0f0f0",
        net="#070912", mesh="#3a4258", post="#1e2538", tape="#f0f0f0",
        face="#f2efe8", face2="#c4bfb6", edge="#070912", grip="#0c0e16", tapec="#5a6274",
        flame=("#e2401c", "#ff9a2a", "#ffe38a"), stripes="#e0322e", rim="#f4f4f4", rim_glow=True, line_glow=True,
        stroke_w=4),
}


def style(theme_id, dark=False):
    """The style for one theme. Pickleball takes its colours from its own palette, light or night."""
    s = dict(BASE)
    if theme_id == "pickleball":
        p = places.Pickleball.pal(dark)
        s.update({k: p[k] for k in ("ball", "hole", "court", "court2", "kitchen", "line", "net", "mesh", "post", "tape",
                                    "face", "face2", "edge", "grip", "tapec")})
        s.update(flame=("#ff5a1f", "#ffa21f", "#fff4a8"), lights=dark, line_glow=dark)
    else:
        s.update(STYLES[theme_id])
        if dark:
            s.update(STYLES_DARK.get(theme_id, {}))
    return s


def glows(theme_id):
    """Colours that give off light and must keep their colour in the night palette."""
    s = style(theme_id)
    out = set(s["flame"])
    for key, on in (("rim", s["rim_glow"]), ("line", s["line_glow"]), ("hole", s["hole_glow"])):
        if on and s[key]:
            out.add(s[key])
    if s["rim_glow"] or s["line_glow"]:
        out.add(s["ball"])
    return out


# ---------------------------------------------------------------- pieces


def _flood():
    return ('<radialGradient id="flood"><stop offset="0" stop-color="#fff6c8" stop-opacity=".55"/>'
            '<stop offset="1" stop-color="#fff6c8" stop-opacity="0"/></radialGradient>')


def _shine():
    return ('<radialGradient id="fbs" cx=".36" cy=".3" r=".85"><stop offset="0" stop-color="white" stop-opacity=".55"/>'
            '<stop offset=".45" stop-color="white" stop-opacity="0"/><stop offset="1" stop-color="black" stop-opacity=".3"/></radialGradient>')


def _holes(cx, cy, r, rot=0):
    spots = [(0, 0, .17)]
    for ring, count, size in ((.48, 6, .13), (.82, 10, .085)):
        for k in range(count):
            a = math.radians(rot + k * 360 / count + ring * 40)
            spots.append((math.cos(a) * ring, math.sin(a) * ring, size))
    return [(cx + x * r, cy + y * r, sz * r) for x, y, sz in spots]


def ball(s, cx, cy, r, rot=0):
    """A perforated ball. Holes can glow (a carved, candle-lit ball) and the rim can be outlined."""
    holes = "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{hr:.1f}" fill="{s["hole"]}"/>' for x, y, hr in _holes(cx, cy, r, rot))
    if s["hole_glow"]:
        holes = f'<g filter="url(#softglow)">{holes}</g>'
    out = f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{s["ball"]}"/>{holes}<circle cx="{cx}" cy="{cy}" r="{r}" fill="url(#fbs)"/>'
    if s["gloss"]:
        out += f'<ellipse cx="{cx}" cy="{cy - r * .48}" rx="{r * .66}" ry="{r * .38}" fill="url(#shine)" opacity=".85"/>'
    if s["snow"]:
        out += snowcap(cx, cy - r * .92, r * 1.1)
    return out


def snowcap(cx, top, w):
    """A puffy white cap of snow, `w` wide, sitting on `top`."""
    h = w * .16
    bumps = "".join(f'<circle cx="{cx + dx * w:.1f}" cy="{top + h * .2:.1f}" r="{rr * w:.1f}" fill="#ffffff"/>'
                    for dx, rr in ((-.3, .13), (-.08, .17), (.16, .15), (.34, .1)))
    return (f'<g><ellipse cx="{cx}" cy="{top + h * .55:.1f}" rx="{w * .46:.1f}" ry="{h:.1f}" fill="#ffffff"/>{bumps}'
            f'<ellipse cx="{cx}" cy="{top + h * 1.2:.1f}" rx="{w * .4:.1f}" ry="{h * .35:.1f}" fill="#dfe9f2"/></g>')


def outline(s, paths):
    """Outlines drawn over the silhouettes: crisp for pixel and OS themes, glowing for neon and holograms."""
    if not s["rim"]:
        return ""
    body = "".join(f'<path d="{d}" fill="none" stroke="{s["rim"]}" stroke-width="{s["stroke_w"]}" stroke-linejoin="round"/>' for d in paths)
    return f'<g filter="url(#softglow)">{body}</g>' if s["rim_glow"] else body


def circle_d(cx, cy, r):
    return f"M{cx - r} {cy}a{r} {r} 0 1 0 {2 * r} 0a{r} {r} 0 1 0 {-2 * r} 0Z"


def flair_scene(s, body, top="", defs=""):
    sh = f' filter="url(#{s["shadow"]})"' if s["shadow"] else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">'
            f'<defs>{DEFS}{EXTRA_DEFS}{_shine()}{_flood()}{defs}</defs>'
            # Drawn at 90% so shadows, glows and floodlights keep the 16 px margin every place icon has.
            f'<g transform="translate(25.6 25.6) scale(.9)"><g{sh}>{body}</g>{top}</g></svg>')


def lights(s, spots):
    if not s["lights"]:
        return ""
    return "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="url(#flood)"/>' for x, y, r in spots)


# ---------------------------------------------------------------- motifs


def court(s):
    """A full court in perspective with its net: service areas, kitchens and lines, like the screensaver's."""
    # Lines across the court, near to far: baseline, kitchen line, net, kitchen line, baseline.
    ys = dict(base=448, nvz=330, net=282, fnvz=238, fbase=166)
    near_l, near_r, far_l, far_r = 28, 484, 150, 362

    def x(y, left):
        t = (ys["base"] - y) / (ys["base"] - ys["fbase"])
        return (near_l + (far_l - near_l) * t) if left else (near_r + (far_r - near_r) * t)

    def band(y1, y2, fill):
        return (f'<path d="M{x(y1, True):.1f} {y1}H{x(y1, False):.1f}L{x(y2, False):.1f} {y2}H{x(y2, True):.1f}Z" '
                f'fill="{fill}"/>')

    surface = (band(ys["base"], ys["nvz"], "url(#cnear)") + band(ys["nvz"], ys["fnvz"], s["kitchen"])
               + band(ys["fnvz"], ys["fbase"], s["court2"]))
    lw = {ys["base"]: 9, ys["nvz"]: 7, ys["fnvz"]: 5, ys["fbase"]: 4}
    lines = "".join(f'<path d="M{x(y, True):.1f} {y}H{x(y, False):.1f}" stroke-width="{w}"/>' for y, w in lw.items())
    lines += (f'<path d="M{near_l} {ys["base"]}L{far_l} {ys["fbase"]}" stroke-width="7"/>'
              f'<path d="M{near_r} {ys["base"]}L{far_r} {ys["fbase"]}" stroke-width="7"/>'
              f'<path d="M256 {ys["base"]}V{ys["nvz"]}" stroke-width="7"/><path d="M256 {ys["fnvz"]}V{ys["fbase"]}" stroke-width="4"/>')
    lines = f'<g fill="none" stroke="{s["line"]}" stroke-linecap="round">{lines}</g>'
    if s["line_glow"]:
        lines = f'<g filter="url(#softglow)">{lines}</g>'

    ny = ys["net"]
    nl, nr = x(ny, True) - 14, x(ny, False) + 14
    top = ny - 54
    mesh = "".join(f'<path d="M{nl + i * (nr - nl) / 22:.1f} {top + 8}V{ny}" stroke="{s["mesh"]}" stroke-width="2"/>' for i in range(1, 22))
    mesh += "".join(f'<path d="M{nl} {top + 8 + j * 9.2:.1f}H{nr}" stroke="{s["mesh"]}" stroke-width="2"/>' for j in range(1, 5))
    net = (f'<rect x="{nl}" y="{top + 6}" width="{nr - nl}" height="{ny - top - 6}" fill="{s["net"]}" opacity=".45"/>{mesh}'
           f'<rect x="{nl - 4}" y="{top}" width="{nr - nl + 8}" height="14" rx="6" fill="{s["tape"]}"/>'
           f'<rect x="{nl - 12}" y="{top - 6}" width="14" height="{ny - top + 14}" rx="5" fill="{s["post"]}"/>'
           f'<rect x="{nr - 2}" y="{top - 6}" width="14" height="{ny - top + 14}" rx="5" fill="{s["post"]}"/>')
    if s["snow"]:
        net += snowcap(nl + 60, top - 10, 80) + snowcap(nr - 90, top - 10, 110)
    edge = (f'M{near_l} {ys["base"]}H{near_r}L{far_r} {ys["fbase"]}H{far_l}Z')
    trail = "".join(f'<circle cx="{110 + k * 34}" cy="{150 - k * 16 + k * k * 1.2:.1f}" r="{4 + k * 1.6:.1f}" fill="{s["ball"]}" opacity="{.15 + k * .12:.2f}"/>'
                    for k in range(5))
    b = ball(s, 330, 92, 40, rot=8)
    body = surface + lines + net + outline(s, [edge])
    top_layer = lights(s, ((330, 92, 84), (256, 300, 190))) + trail + f'<g filter="url(#gshadow)">{b}</g>' + outline(s, [circle_d(330, 92, 40)])
    defs = lin("cnear", [(0, s["court2"]), (1, s["court"])])
    return flair_scene(s, body, top=top_layer, defs=defs)


def _paddle(s, angle, cx=256, cy=318):
    """One paddle, upright before rotating about (cx, cy): face on top, grip pointing down."""
    face = "M190 70Q190 34 226 34H286Q322 34 322 70V196Q322 238 286 252L272 258H240L226 252Q190 238 190 196Z"
    body = (f'<path d="{face}" fill="url(#pface)"/>'
            f'<path d="{face}" fill="none" stroke="{s["edge"]}" stroke-width="10" stroke-linejoin="round"/>'
            '<path d="M212 214C232 150 262 90 304 56" fill="none" stroke="white" stroke-opacity=".28" stroke-width="10" stroke-linecap="round"/>')
    if s["stripes"]:
        uid = f"pst{angle:+d}".replace("+", "p").replace("-", "m")
        bands = "".join(f'<rect x="{80 + i * 36}" y="-200" width="18" height="700" fill="{s["stripes"]}"/>' for i in range(14))
        body += (f'<clipPath id="{uid}"><path d="{face}"/></clipPath>'
                 f'<g clip-path="url(#{uid})"><g transform="rotate(35 256 146)">{bands}</g></g>'
                 f'<path d="{face}" fill="none" stroke="{s["edge"]}" stroke-width="10" stroke-linejoin="round"/>')
    if s["grain"]:
        body += "".join(f'<path d="M{200 + k * 22} 52C{214 + k * 22} 120 {196 + k * 22} 180 {210 + k * 22} 240" fill="none" '
                        f'stroke="{s["face2"]}" stroke-opacity=".45" stroke-width="3"/>' for k in range(5))
    if s["gloss"]:
        body += '<path d="M206 72Q206 50 230 50H282Q306 50 306 72V110Q256 126 206 110Z" fill="url(#shine)" opacity=".8"/>'
    body += (f'<rect x="236" y="256" width="40" height="108" rx="10" fill="{s["grip"]}"/>'
             + "".join(f'<path d="M236 {y}l40 -12" stroke="{s["tapec"]}" stroke-width="4" opacity=".7"/>' for y in (284, 308, 332, 356))
             + f'<rect x="230" y="358" width="52" height="18" rx="8" fill="{s["edge"]}"/>')
    if s["snow"]:
        body += snowcap(256, 22, 150)
    rim = outline(s, [face, "M236 256H276V376H236Z"])
    return f'<g transform="rotate({angle} {cx} {cy})">{body}{rim}</g>'


def paddles(s):
    """Two paddles crossed at the grip, with a ball in front of the handles."""
    body = _paddle(s, -32) + _paddle(s, 32)
    b = ball(s, 256, 410, 56, rot=18)
    sprig = f'<g filter="url(#gshadow)">{places.holly(256, 316, .9)}</g>' if s["holly"] else ""
    top = lights(s, ((256, 410, 96),)) + sprig + f'<g filter="url(#gshadow)">{b}</g>' + outline(s, [circle_d(256, 410, 56)])
    return flair_scene(s, body, top=top, defs=lin("pface", [(0, s["face"]), (1, s["face2"])], x2=.6, y2=1))


def flaming_ball(s):
    """A ball streaking across, its trail turned to flame, over a low net."""
    cx, cy, r = 318, 196, 92

    def tongue(k):
        # A flame tail in the ball's own frame (tail along -x), scaled by k.
        return (f'M{18 * k:.1f} {-r * 1.02 * k:.1f}'
                f'C{-r * .9 * k:.1f} {-r * 1.3 * k:.1f} {-r * 1.9 * k:.1f} {-r * .95 * k:.1f} {-r * 3.1 * k:.1f} {-r * .5 * k:.1f}'
                f'C{-r * 2.4 * k:.1f} {-r * .3 * k:.1f} {-r * 2.2 * k:.1f} {-r * .05 * k:.1f} {-r * 2.9 * k:.1f} {r * .32 * k:.1f}'
                f'C{-r * 2.2 * k:.1f} {r * .35 * k:.1f} {-r * 1.9 * k:.1f} {r * .6 * k:.1f} {-r * 2.5 * k:.1f} {r * .95 * k:.1f}'
                f'C{-r * 1.4 * k:.1f} {r * 1.25 * k:.1f} {-r * .5 * k:.1f} {r * 1.2 * k:.1f} {18 * k:.1f} {r * 1.02 * k:.1f}Z')

    f0, f1, f2 = s["flame"]
    flames = (f'<g transform="translate({cx} {cy}) rotate(-32)">'
              f'<path d="{tongue(1)}" fill="url(#fl0)"/><path d="{tongue(.78)}" fill="url(#fl1)"/>'
              f'<path d="{tongue(.55)}" fill="url(#fl2)"/></g>')
    if s["rim_glow"] or s["line_glow"] or s["lights"] or s["hole_glow"]:
        flames = f'<g filter="url(#glow)">{flames}</g>'
    # Gradients that fade the flame out towards its tip (tip is at -x in the ball's frame).
    defs = "".join(f'<linearGradient id="fl{i}" x1="1" y1="0" x2="0" y2="0"><stop offset="0" stop-color="{c}"/>'
                   f'<stop offset=".6" stop-color="{c}" stop-opacity=".95"/><stop offset="1" stop-color="{c}" stop-opacity="0"/></linearGradient>'
                   for i, c in enumerate((f0, f1, f2)))
    net = (f'<rect x="40" y="392" width="432" height="58" fill="{s["net"]}" opacity=".35"/>'
           + "".join(f'<path d="M{40 + i * 18} 398V450" stroke="{s["mesh"]}" stroke-width="2"/>' for i in range(1, 24))
           + "".join(f'<path d="M40 {398 + j * 13}H472" stroke="{s["mesh"]}" stroke-width="2"/>' for j in range(1, 4))
           + f'<rect x="36" y="386" width="440" height="14" rx="6" fill="{s["tape"]}"/>'
           f'<rect x="26" y="376" width="16" height="96" rx="6" fill="{s["post"]}"/><rect x="470" y="376" width="16" height="96" rx="6" fill="{s["post"]}"/>')
    if s["snow"]:
        net += snowcap(120, 374, 100) + snowcap(380, 374, 120)
    sparks = "".join(f'<circle cx="{x}" cy="{y}" r="{rr}" fill="{f2}" opacity="{o}"/>'
                     for x, y, rr, o in ((96, 300, 6, .8), (70, 250, 4, .6), (140, 344, 5, .7), (52, 330, 3, .5)))
    b = ball(s, cx, cy, r, rot=4)
    body = net + outline(s, ["M36 386H476V400H36Z"])
    top = lights(s, ((cx, cy, 200),)) + flames + sparks + f'<g filter="url(#gshadow)">{b}</g>' + outline(s, [circle_d(cx, cy, r)])
    return flair_scene(s, body, top=top, defs=defs)


HEART = ("M256 458C186 410 56 342 56 222C56 140 120 92 188 100C222 104 244 124 256 150"
         "C268 124 290 104 324 100C392 92 456 140 456 222C456 342 326 410 256 458Z")


def heart_ball(s):
    """A pickleball in the shape of a heart, holes and all."""
    holes = []
    for row in range(8):
        y = 118 + row * 46
        off = 23 if row % 2 else 0
        for col in range(-1, 11):
            x = 46 + col * 46 + off
            rr = 11 + 3 * math.cos((x - 256) / 140) * math.cos((y - 270) / 150)
            holes.append(f'<circle cx="{x}" cy="{y}" r="{rr:.1f}" fill="{s["hole"]}"/>')
    holes = "".join(holes)
    if s["hole_glow"]:
        holes = f'<g filter="url(#softglow)">{holes}</g>'
    body = (f'<path d="{HEART}" fill="{s["ball"]}"/><g clip-path="url(#hclip)">{holes}</g>'
            f'<path d="{HEART}" fill="url(#hshine)"/>')
    if s["gloss"]:
        body += ('<path d="M96 206C96 148 140 122 186 128C220 132 240 156 250 180C214 196 150 204 96 206Z" fill="url(#shine)" opacity=".9"/>'
                 '<path d="M262 180C272 156 292 132 326 128C372 122 416 148 416 206C362 204 298 196 262 180Z" fill="url(#shine)" opacity=".9"/>')
    if s["snow"]:
        body += snowcap(170, 92, 150) + snowcap(342, 92, 150)
    defs = (f'<clipPath id="hclip"><path d="{HEART}"/></clipPath>'
            '<radialGradient id="hshine" cx=".34" cy=".28" r=".9"><stop offset="0" stop-color="white" stop-opacity=".45"/>'
            '<stop offset=".45" stop-color="white" stop-opacity="0"/><stop offset="1" stop-color="black" stop-opacity=".3"/></radialGradient>')
    top = lights(s, ((256, 270, 230),)) + outline(s, [HEART])
    return flair_scene(s, body, top=top, defs=defs)


MOTIFS = {"home": heart_ball, "boot-disk": court, "external-disk": paddles, "network-disk": flaming_ball}


def build(theme_id, place, dark=False):
    """The flair SVG for one hero place. Themes with `native_dark` (Pickleball, Skull & Stripes) draw their own
    dark version; gen.py applies the night palette for the others."""
    return MOTIFS[place](style(theme_id, dark and getattr(places.THEME_PLACES[theme_id], "native_dark", False)))
