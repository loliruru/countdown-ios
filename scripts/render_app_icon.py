"""Render the original Countdown icon for the three iOS asset appearances."""

from math import cos, pi, sin
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024
SCALE = 3
CENTER = (512, 518)
RADIUS = 287
START, END = -90, 187

VARIANTS = {
    "Light": ((20, 23, 67), (61, 65, 142), (153, 166, 255), (248, 246, 255), (89, 111, 225)),
    "Dark": ((9, 12, 26), (25, 28, 61), (121, 137, 234), (231, 237, 255), (70, 88, 194)),
    "Tinted": ((13, 13, 13), (46, 46, 46), (166, 166, 166), (249, 249, 249), (121, 121, 121)),
}


def blend(start, end, fraction):
    return tuple(round(a + (b - a) * fraction) for a, b in zip(start, end))


def point(radius, degrees):
    angle = degrees * pi / 180
    return CENTER[0] + radius * cos(angle), CENTER[1] + radius * sin(angle)


def box(center, radius):
    x, y = center
    return tuple(round(value * SCALE) for value in (x - radius, y - radius, x + radius, y + radius))


def render(variant, colors):
    base, wash, arc_start, arc_end, accent = colors
    canvas = Image.new("RGB", (SIZE, SIZE))
    pixels = []
    for y in range(SIZE):
        for x in range(SIZE):
            glow = max(0, 1 - ((x - 774) / 880) ** 2 - ((y - 125) / 940) ** 2)
            depth = 0.62 * glow ** 1.4 + 0.18 * (1 - y / SIZE)
            pixels.append(blend(base, wash, depth))
    canvas.putdata(pixels)

    layer = Image.new("RGBA", (SIZE * SCALE, SIZE * SCALE))
    draw = ImageDraw.Draw(layer)
    draw.ellipse(box(CENTER, 363), outline=(*arc_start, 56), width=2 * SCALE)
    draw.ellipse(box(CENTER, 320), outline=(*arc_start, 92), width=2 * SCALE)
    for angle in range(-90, 270, 6):
        major = (angle + 90) % 30 == 0
        a = point(343 if major else 349, angle)
        b = point(360, angle)
        draw.line([tuple(round(v * SCALE) for v in a), tuple(round(v * SCALE) for v in b)],
                  fill=(*arc_end, 134 if major else 53), width=(4 if major else 2) * SCALE)

    draw.ellipse(box(CENTER, RADIUS), outline=(*arc_start, 70), width=50 * SCALE)
    draw.arc(box(CENTER, RADIUS + 23), START, END, fill=(*accent, 110), width=17 * SCALE)
    draw.ellipse(box(point(RADIUS - 25, START), 24), fill=(*arc_start, 255))
    segments = 92
    for index in range(segments):
        a = START + (END - START) * index / segments
        b = START + (END - START) * (index + 1) / segments
        fraction = index / (segments - 1)
        draw.arc(box(CENTER, RADIUS), a - 0.3, b + 0.3,
                 fill=(*blend(arc_start, arc_end, fraction ** 0.58), 255), width=50 * SCALE)
    draw.ellipse(box(point(RADIUS - 25, END), 24), fill=(*arc_end, 255))

    draw.ellipse(box(CENTER, 54), outline=(*arc_start, 78), width=2 * SCALE)
    draw.ellipse(box(CENTER, 18), fill=(*arc_end, 255))
    hand_end = point(168, -37)
    draw.line([tuple(round(v * SCALE) for v in CENTER), tuple(round(v * SCALE) for v in hand_end)],
              fill=(*arc_end, 255), width=27 * SCALE)
    draw.ellipse(box(hand_end, 13.5), fill=(*arc_end, 255))
    draw.ellipse(box(point(261, -90), 9), fill=(255, 255, 255, 214))

    layer = layer.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    canvas.paste(layer, (0, 0), layer)
    directory = Path(__file__).resolve().parents[1] / "Countdown" / "Assets.xcassets" / "AppIcon.appiconset"
    canvas.save(directory / f"AppIcon-{variant}.png", optimize=True)


if __name__ == "__main__":
    for name, palette in VARIANTS.items():
        render(name, palette)
