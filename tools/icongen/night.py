"""Night palettes: turns a theme's light-appearance SVG into its dark-appearance version.

Every bundled theme draws its artwork once. Its dark version is the same drawing with each colour moved to a
night palette: darker and slightly cooler, as if lit by moonlight, while the things that give off light
(candles, neon, screens, glows) keep their colour so they stand out on a dark desktop.

A theme tunes this with a `Night` (see THEMES in gen.py):
  dim      how much of a colour's lightness is kept (1 = unchanged)
  tint     the moonlight colour everything is pulled towards, and `mix`, how far
  keep     colours that are light sources and stay as they are
  invert   for UI-chrome themes (Platinum, Nineties): near-grey colours swap light for dark, like a dark mode
  map      exact replacements for colours that need a hand-picked night version (usually the symbol)

Masks are left alone: their white and black mean "show" and "hide", not colours.
"""
import colorsys
import re
from dataclasses import dataclass, field

_HEX = re.compile(r'(?<=")#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})(?=")')
_MASK = re.compile(r"(<mask\b.*?</mask>)", re.S)


@dataclass
class Night:
    dim: float = .62
    tint: str = "#18233d"
    mix: float = .14
    sat: float = 1.08
    keep: set = field(default_factory=set)
    invert: bool = False
    map: dict = field(default_factory=dict)


def _norm(c):
    c = c.lower().lstrip("#")
    if len(c) == 3:
        c = "".join(ch * 2 for ch in c)
    return "#" + c


def _rgb(c):
    c = _norm(c)
    return tuple(int(c[i:i + 2], 16) / 255 for i in (1, 3, 5))


def _hex(rgb):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(v * 255))) for v in rgb)


def colour(c, n):
    """The night version of one colour."""
    c = _norm(c)
    mapped = {_norm(k): v for k, v in n.map.items()}
    if c in mapped:
        return mapped[c]
    if c in {_norm(k) for k in n.keep}:
        return c
    h, l, s = colorsys.rgb_to_hls(*_rgb(c))
    if n.invert and s < .18 and l >= .3:
        # Light grey chrome swaps light for dark, kept within a readable range. Black outlines and shadows stay dark.
        l = .14 + (1 - l) * .62
    else:
        l = l * n.dim
        s = min(1, s * n.sat)
    rgb = colorsys.hls_to_rgb(h, l, s)
    t = _rgb(n.tint)
    return _hex(tuple(v + (w - v) * n.mix for v, w in zip(rgb, t)))


def apply(svg, n):
    """The dark version of a whole SVG. Mask contents are not recoloured."""
    parts = _MASK.split(svg)
    return "".join(p if p.startswith("<mask") else _HEX.sub(lambda m: colour(m.group(0), n), p) for p in parts)
