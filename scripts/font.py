"""Makes the kit's font file from a desktop font.

    uv run --with freetype-py scripts/font.py Font.otf 13 8 kit/assets/fonts/qubix-mono-8.font

The numbers are the font size and the width of a letter, both in pixels.

Every stroke is fitted onto whole pixels, so a pixel is either full or empty. Soft edges
look fine on a computer, but on a screen of 320 by 170 they turn letters into fog.

This is Python and not OCaml because it needs a library that can read font files.

The file it writes, all numbers one byte:
    "QF1", width of a letter, box width, box height, left edge of the box, capital height
    then one box for each character from space to ~, row by row, 0 (empty) to 255 (full)
"""

import sys

import freetype

SIDE = 2  # room left and right of a letter, for strokes that stick out
ABOVE = 3  # room above capital letters
BELOW = 4  # room below the line, for letters like g

FITTED = freetype.FT_LOAD_RENDER | freetype.FT_LOAD_FORCE_AUTOHINT | freetype.FT_LOAD_TARGET_MONO


def load(face, letter):
    """The pixels of a letter as (x, y) from its start on the line, with y going up."""
    face.load_char(letter, FITTED)
    glyph, bitmap = face.glyph, face.glyph.bitmap
    pixels = [
        (glyph.bitmap_left + x, glyph.bitmap_top - y)
        for y in range(bitmap.rows)
        for x in range(bitmap.width)
        if bitmap.buffer[y * bitmap.pitch + x // 8] >> (7 - x % 8) & 1
    ]
    return pixels, glyph.advance.x // 64


def draw_letter(face, letter, advance, height, capital):
    """One letter in its box, as rows of 0 and 255."""
    width = advance + 2 * SIDE
    box = bytearray(width * height)
    pixels, own_advance = load(face, letter)
    for x, up in pixels:
        column = SIDE + (advance - own_advance) // 2 + x
        row = ABOVE + capital - up
        if not (0 <= column < width and 0 <= row < height):
            sys.exit(f"{letter!r} doesn't fit into its box")
        box[row * width + column] = 255
    return bytes(box)


def main():
    source, size, advance, target = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    face = freetype.Face(source)
    face.set_char_size(round(size * 64))
    capital = max(up for _, up in load(face, "H")[0])
    height = ABOVE + capital + BELOW
    header = b"QF1" + bytes([advance, advance + 2 * SIDE, height, SIDE, capital])
    letters = b"".join(draw_letter(face, chr(code), advance, height, capital) for code in range(32, 127))
    with open(target, "wb") as file:
        file.write(header + letters)
    print(f"{target}: {len(header + letters)} bytes, capitals {capital} pixels high")


if __name__ == "__main__":
    main()
