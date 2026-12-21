"""Rasterises a desktop font into the kit's font files.

    uv run --with pillow scripts/font.py Font.otf 12.9 8 kit/assets/fonts/qubix-mono-8
    uv run --with pillow scripts/font.py Font.otf 11.3 7 kit/assets/fonts/qubix-mono-7
    uv run --with pillow scripts/font.py Font.otf 25.8 16 kit/assets/fonts/qubix-mono-16 0:
    uv run --with pillow scripts/font.py Font.otf 25.8 16 kit/assets/fonts/qubix-mono-16-ascii

The numbers are the font size and the advance width (the width of a character cell), both in
pixels at scale 1. One file is written for each scale, such as qubix-mono-8@2x.font. The last
argument is the first and the last character, to leave out those that nothing needs.

Glyphs are anti-aliased: each is rendered 8 times larger and averaged down, so every pixel
holds how much of it the outline covers.

This is Python and not OCaml because it needs a library that can read font files.

File format, all numbers one byte:
    "QF2", advance width, cell width, cell height, left bearing, cap height,
    first character, last character
    then one cell for each character, row by row, coverage 0 to 255
"""

import sys

from PIL import Image, ImageDraw, ImageFont

SCALES = (1, 2, 3, 4)
OVERSAMPLING = 8
SIDE = 2  # room left and right of the advance width, for strokes that stick out
ABOVE = 3  # room above the cap height
BELOW = 4  # room below the baseline, for descenders


def rasterise(source, size, advance, characters, scale):
    """The contents of the font file for one scale."""
    font = ImageFont.truetype(source, round(size * scale * OVERSAMPLING))
    _, top, _, bottom = font.getbbox("H")
    cap_height = round((bottom - top) / OVERSAMPLING)
    width = (advance + 2 * SIDE) * scale
    height = ABOVE * scale + cap_height + BELOW * scale

    cells = []
    first, last = map(ord, characters)
    for code in range(first, last + 1):
        large = Image.new("L", (width * OVERSAMPLING, height * OVERSAMPLING), 0)
        centred = (advance * scale * OVERSAMPLING - font.getlength(chr(code))) / 2
        origin = (SIDE * scale * OVERSAMPLING + centred, ABOVE * scale * OVERSAMPLING - top)
        ImageDraw.Draw(large).text(origin, chr(code), font=font, fill=255)
        cells.append(large.resize((width, height), Image.BOX).tobytes())
    header = b"QF2" + bytes([advance * scale, width, height, SIDE * scale, cap_height, first, last])
    return header + b"".join(cells)


def main():
    source, size, advance, target = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    characters = sys.argv[5] if len(sys.argv) > 5 else " ~"
    for scale in SCALES:
        path = f"{target}@{scale}x.font"
        with open(path, "wb") as file:
            file.write(rasterise(source, size, advance, characters, scale))
        print(path)


if __name__ == "__main__":
    main()
