"""Makes the kit's font file from a desktop font.

    uv run --with pillow scripts/font.py Font.otf 12.9 8 kit/assets/fonts/qubix-mono-8.font

The numbers are the font size and the width of a letter, both in pixels. Each letter is
drawn 8 times larger and averaged down, which gives smooth and even edges.

This is Python and not OCaml because it needs a library that can read font files.

The file it writes, all numbers one byte:
    "QF1", width of a letter, box width, box height, left edge of the box, capital height
    then one box for each character from space to ~, row by row, 0 (empty) to 255 (full)
"""

import sys

from PIL import Image, ImageDraw, ImageFont

SCALE = 8
SIDE = 2  # room left and right of a letter, for strokes that stick out
ABOVE = 3  # room above capital letters
BELOW = 4  # room below the line, for letters like g


def draw_letter(font, letter, advance, height, capital_top):
    """One letter in its box, as rows of 0 to 255."""
    width = advance + 2 * SIDE
    large = Image.new("L", (width * SCALE, height * SCALE), 0)
    left = SIDE * SCALE + (advance * SCALE - font.getlength(letter)) / 2
    ImageDraw.Draw(large).text((left, ABOVE * SCALE - capital_top), letter, font=font, fill=255)
    return large.resize((width, height), Image.BOX).tobytes()


def main():
    source, size, advance, target = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    font = ImageFont.truetype(source, round(size * SCALE))
    _, top, _, bottom = font.getbbox("H")
    capital = round((bottom - top) / SCALE)
    height = ABOVE + capital + BELOW
    header = b"QF1" + bytes([advance, advance + 2 * SIDE, height, SIDE, capital])
    letters = b"".join(draw_letter(font, chr(code), advance, height, top) for code in range(32, 127))
    with open(target, "wb") as file:
        file.write(header + letters)
    print(f"{target}: {len(header + letters)} bytes, capitals {capital} pixels high")


if __name__ == "__main__":
    main()
