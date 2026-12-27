//! The drawings of the game, one character for each pixel. The head and the tongue look up, and are turned.

use arcade::Sprite;

/// h: the skin, l: its light, o: its rim. The eyes are drawn apart, because they move.
pub const HEAD: Sprite = Sprite::new(&[
    ".....oooo.....",
    "....ohhhho....",
    "...ohhllhho...",
    "..ohhhllhhho..",
    ".ohhhhllhhhho.",
    ".ohhhhllhhhho.",
    "ohhhhhhhhhhhho",
    "ohhhhhhhhhhhho",
    "ohhhhhhhhhhhho",
    ".ohhhhhhhhhho.",
    ".ohhhhhhhhhho.",
    "..ohhhhhhhho..",
    "..ohhhhhhhho..",
    "...oohhhhoo...",
]);

/// The same head with the mouth open, m.
pub const HEAD_OPEN: Sprite = Sprite::new(&[
    "..ooo....ooo..",
    ".ohhho..ohhho.",
    ".ohhhommohhho.",
    "ohhhhommohhhho",
    "ohhhhommohhhho",
    "ohhhhhoohhhhho",
    "ohhhhhhhhhhhho",
    "ohhhhhhhhhhhho",
    "ohhhhhhhhhhhho",
    ".ohhhhhhhhhho.",
    ".ohhhhhhhhhho.",
    "..ohhhhhhhho..",
    "..ohhhhhhhho..",
    "...oohhhhoo...",
]);

pub const TONGUE: Sprite = Sprite::new(&["t..t", ".tt.", ".tt.", ".tt."]);
pub const TONGUE_SHORT: Sprite = Sprite::new(&["....", "....", ".tt.", ".tt."]);

/// f: the food, l: its light, d: its shade, s: a stem, g: a leaf.
pub const FOODS: [Sprite; 3] = [
    Sprite::new(&[
        "......gg..",
        "....sgg...",
        ".fff.sfff.",
        "fllffffffd",
        "flfffffffd",
        "fffffffffd",
        "fffffffffd",
        ".fffffffd.",
        ".fffffffd.",
        "..ffd.fd..",
    ]),
    Sprite::new(&[
        ".....ssgg.",
        "....s.sggg",
        "...s...s..",
        "..s....s..",
        ".fff..fff.",
        "flffdflffd",
        "ffffdffffd",
        "ffffdffffd",
        ".fdd..fdd.",
        "..........",
    ]),
    Sprite::new(&[
        "....ss....",
        ".gggssggg.",
        "fffggggffd",
        "flffggfffd",
        "fffflffffd",
        ".flffffld.",
        ".ffffffff.",
        "..ffflfd..",
        "...ffff...",
        "....fd....",
    ]),
];

/// b: the bonus, l: its light, d: its shade.
pub const STAR: Sprite = Sprite::new(&[
    "....bb....",
    "....bb....",
    "...blbd...",
    "bbbllbbbbd",
    ".blllbbbd.",
    "..bbbbbd..",
    "..bbbbbd..",
    ".bbbbbbbd.",
    ".bbd..bbd.",
    ".d......d.",
]);

/// Points to the right.
pub const ARROW: Sprite = Sprite::new(&["#....", "##...", "###..", "####.", "###..", "##...", "#...."]);

#[cfg(test)]
mod tests {
    use super::{ARROW, FOODS, HEAD, HEAD_OPEN, STAR, TONGUE, TONGUE_SHORT};

    #[test]
    fn every_row_of_a_sprite_is_as_wide_as_the_first() {
        let others = [HEAD, HEAD_OPEN, STAR, TONGUE, TONGUE_SHORT, ARROW];
        for sprite in FOODS.iter().chain(&others) {
            assert!(sprite.rows.iter().all(|row| row.len() == sprite.rows[0].len()), "{:?}", sprite.rows);
        }
    }
}
