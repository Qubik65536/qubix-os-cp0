"""Rasterises a desktop font into the kit's font files.

    uv run --with pillow scripts/font.py Font.otf 12.9 8 kit/assets/fonts/qubix-mono-8

The numbers are the font size and the advance width (the width of a character cell), both in
pixels at scale 1. One file is written for each scale, such as qubix-mono-8@2x.font.

Glyphs are anti-aliased: each is rendered 8 times larger and averaged down, so every pixel
holds how much of it the outline covers.

This is Python and not OCaml because it needs a library that can read font files.

File format, all numbers one byte:
    "QF1", advance width, cell width, cell height, left bearing, cap height
    then one cell for each character from space to ~, row by row, coverage 0 to 255
"""

import sys

from PIL import Image, ImageDraw, ImageFont

SCALES = (1, 2, 3, 4)
OVERSAMPLING = 8
SIDE = 2  # room left and right of the advance width, for strokes that stick out
ABOVE = 3  # room above the cap height
BELOW = 4  # room below the baseline, for descenders


def rasterise(source, size, advance, scale):
    """The contents of the font file for one scale."""
    font = ImageFont.truetype(source, round(size * scale * OVERSAMPLING))
    _, top, _, bottom = font.getbbox("H")
    cap_height = round((bottom - top) / OVERSAMPLING)
    width = (advance + 2 * SIDE) * scale
    height = ABOVE * scale + cap_height + BELOW * scale

    cells = []
    for code in range(32, 127):
        large = Image.new("L", (width * OVERSAMPLING, height * OVERSAMPLING), 0)
        centred = (advance * scale * OVERSAMPLING - font.getlength(chr(code))) / 2
        origin = (SIDE * scale * OVERSAMPLING + centred, ABOVE * scale * OVERSAMPLING - top)
        ImageDraw.Draw(large).text(origin, chr(code), font=font, fill=255)
        cells.append(large.resize((width, height), Image.BOX).tobytes())
    header = b"QF1" + bytes([advance * scale, width, height, SIDE * scale, cap_height])
    return header + b"".join(cells)


def main():
    source, size, advance, target = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    for scale in SCALES:
        path = f"{target}@{scale}x.font"
        with open(path, "wb") as file:
            file.write(rasterise(source, size, advance, scale))
        print(path)


if __name__ == "__main__":
    main()
