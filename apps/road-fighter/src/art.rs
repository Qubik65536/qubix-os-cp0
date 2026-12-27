//! The drawings of the game as text, one character for each pixel. scene.rs says which colour a character has.
//!
//! For the cars: b is the body, d its dark parts, l its light parts, w a window, g a glint in it, t a tyre, h a headlight,
//! r a tail light, c the load, k its frame, and s a stripe.

use arcade::Sprite;

pub const PLAYER: Sprite = Sprite::new(&[
    "...ddbbbdd...",
    "..dbblllbbd..",
    ".hbbblllbbbh.",
    ".hbbblllbbbh.",
    "tbbbblllbbbbt",
    "tbbbblllbbbbt",
    "tbdbblllbbdbt",
    ".dbdwwwwwdbd.",
    ".bwgwwwwwwwb.",
    ".bwwgwwwwwwb.",
    ".bdbblllbbdb.",
    ".bwbblllbbwb.",
    ".bwbblllbbwb.",
    ".bdbblllbbdb.",
    "tbbwwwwwwwbbt",
    "tbbbwwwwwbbbt",
    "tbddddddddddt",
    "tlllllllllllt",
    ".ddddddddddd.",
    ".rrrdddddrrr.",
    "..dd.....dd..",
]);

pub const CAR: Sprite = Sprite::new(&[
    "...bbbbbbb...",
    "..blbbbbblb..",
    ".hbbbbbbbbbh.",
    ".bblbbbbblbb.",
    "tbblbbbbblbbt",
    "tbblbbbbblbbt",
    "tbbbbbbbbbbbt",
    ".bdwwwwwwwdb.",
    ".bwgwwwwwwwb.",
    ".bdbbbbbbbdb.",
    ".bwblllllbwb.",
    ".bwblllllbwb.",
    ".bdblllllbdb.",
    ".bwbbbbbbbwb.",
    ".bwwwwwwwwwb.",
    "tbdwwwwwwwdbt",
    "tbbbbbbbbbbbt",
    "tbbbdddddbbbt",
    ".bbbbbbbbbbb.",
    ".rrdddddddrr.",
    "..ddddddddd..",
]);

pub const SMALL: Sprite = Sprite::new(&[
    "..bbbbbbb..",
    ".hblbbblbh.",
    ".bblbbblbb.",
    "tbblbbblbbt",
    "tbbbbbbbbbt",
    ".bwwwwwwwb.",
    ".bwgwwwwwb.",
    ".bdlllllDb.",
    ".bwlllllwb.",
    ".bwlllllwb.",
    ".bdlllllDb.",
    ".bwwwwwwwb.",
    "tbbwwwwwbbt",
    "tbbbbbbbbbt",
    ".bbdddddbb.",
    ".rrbbbbbrr.",
    "..ddddddd..",
]);

pub const WEAVER: Sprite = Sprite::new(&[
    "....bsbsb....",
    "..bbbsbsbbb..",
    ".hbbbsbsbbbh.",
    ".bbbbsbsbbbb.",
    "tbbbbsbsbbbbt",
    "tbdbbsbsbbdbt",
    "tbbbbsbsbbbbt",
    ".bdwwwwwwwdb.",
    ".bwgwwwwwwwb.",
    ".bwwwwwwwwwb.",
    ".bdblsbslbdb.",
    ".bwblsbslbwb.",
    ".bwblsbslbwb.",
    ".bdblsbslbdb.",
    ".bwwwwwwwwwb.",
    "tbbbbsbsbbbbt",
    "tbdbbsbsbbdbt",
    "tsssssssssssT",
    ".ddddddddddd.",
    ".rrdddddddrr.",
    "...dd...dd...",
]);

pub const TRUCK: Sprite = Sprite::new(&[
    "...bbbbbbbbb...",
    ".hbbbbbbbbbbbh.",
    ".bwwwwwwwwwwwb.",
    ".bwgwwwwwwwwwb.",
    "tbbbbbbbbbbbbbt",
    "tbblllllllllbbt",
    "tbblllllllllbbt",
    ".bbbbbbbbbbbbb.",
    "....ddddddd....",
    "kkkkkkkkkkkkkkk",
    "kcccccccccccccd",
    "kcCcccccccccCcd",
    "kcccccccccccccd",
    "kdddddddddddddd",
    "kcccccccccccccd",
    "kccccccccccccDd",
    "kcccccccccccccd",
    "kccsssssssssccd",
    "kccsssssssssccd",
    "kcccccccccccccd",
    "kdddddddddddddd",
    "kcccccccccccccd",
    "kccccccccccccDd",
    "kcccccccccccccd",
    "kccsssssssssccd",
    "kccsssssssssccd",
    "kcccccccccccccd",
    "kdddddddddddddd",
    "tcccccccccccccd",
    "tccccccccccccct",
    "tccccccccccccct",
    "tccccccccccccct",
    "kcccccccccccccd",
    "kcccccccccccccd",
    "kdddddddddddddd",
    "krrrdddddddrrrd",
    ".ddddddddddddd.",
    "..dd.......dd..",
]);

/// A pickup with a fuel can on it.
pub const FUEL: Sprite = Sprite::new(&[
    "..bbbbbbbbb..",
    ".hbbbbbbbbbh.",
    ".bblbbbbblbb.",
    "tbblbbbbblbbt",
    "tbbbbbbbbbbbt",
    ".bwwwwwwwwwb.",
    ".bwgwwwwwwwb.",
    ".bbbbbbbbbbb.",
    ".dddddddddddd",
    ".kccccccccck.",
    ".kccccsccccK.",
    ".kccccsccccK.",
    ".kcccssscccK.",
    ".kccssssscck.",
    "tkccssssscckt",
    "tkccssssscckt",
    "tkcccssscccKt",
    ".kccccccccck.",
    ".kkkkkkkkkkk.",
    ".rrdddddddrr.",
    "..ddddddddd..",
]);

/// Oil: o is the puddle, l its shine.
pub const OIL: Sprite = Sprite::new(&[
    "......ooooo.......",
    "...oooooooooo.....",
    "..ooollooooooooo..",
    ".oolloooooooooooo.",
    ".ooloooooooolooooo",
    "oooooooooooolooooo",
    "ooooooooooolloooo.",
    ".oooooooollloooo..",
    "..ooooooooooooooo.",
    "...oolooooooo.ooo.",
    "....ooooooo.......",
    "......oo...oo.....",
    "...........oo.....",
]);

/// Rocks from dark to light: 1 to 4.
pub const ROCK: Sprite = Sprite::new(&[
    ".....3333.......",
    "...33444433.....",
    "..3344444432....",
    ".334444433322...",
    ".3344433333221..",
    ".33333333322211.",
    "233333332222211.",
    "2333332222222113",
    "2233322222221133",
    "1222222222211232",
    ".112222211111221",
    "...1111111..111.",
    "......11........",
]);

/// Road works: two striped barriers with lamps, and a hole between them.
pub const WORKS: Sprite = Sprite::new(&[
    ".y................y.",
    "yyy..............yyy",
    "kkkkkkkkkkkkkkkkkkkk",
    "sskkksskkksskkksskkk",
    "kksskkksskkksskkkssk",
    "kkkkkkkkkkkkkkkkkkkk",
    "..k..............k..",
    "..k...1111111....k..",
    ".....111222111......",
    "....11222222211.....",
    "...1122222222211....",
    "...1222222222221....",
    "...1222222222221....",
    "...1122222222211....",
    "....11222222211.....",
    "...3311222221133....",
    "..333311111113333...",
    "..3333.......3333...",
    "...33.........33....",
    "....................",
    ".y................y.",
    "yyy..............yyy",
    "kkkkkkkkkkkkkkkkkkkk",
    "ksskkksskkksskkksskk",
    "kksskkksskkksskkkssk",
    "kkksskkksskkksskkkss",
    "kkkkkkkkkkkkkkkkkkkk",
    "..k..............k..",
    "..k..............k..",
    "..k..............k..",
    ".kkk............kkk.",
    "....................",
]);

/// The sign at the top of the picture for a hazard that comes: y is the sign, k its mark.
pub const WARNING: Sprite = Sprite::new(&[
    "......y......",
    ".....yyy.....",
    ".....yyy.....",
    "....yykyy....",
    "....yykyy....",
    "...yyykyyy...",
    "...yyykyyy...",
    "..yyyykyyyy..",
    "..yyyyyyyyy..",
    ".yyyyykyyyyy.",
    ".yyyyyyyyyyy.",
]);

/// A car that comes, and a fuel car.
pub const COMING: Sprite = Sprite::new(&["yyyyyyyyy", ".yyyyyyy.", "..yyyyy..", "...yyy...", "....y...."]);
pub const DROP: Sprite =
    Sprite::new(&["...y...", "...y...", "..yyy..", "..yyy..", ".yyyyy.", ".ylyyy.", ".ylyyy.", "..yyy.."]);

/// Beside the road the shades go from 1, dark, to 4, light. h is a light, k is almost black.
pub const PINE: Sprite = Sprite::new(&[
    "........3........",
    ".......234.......",
    ".......234.......",
    "......12334......",
    ".....1223344.....",
    "....112233344....",
    "......12334......",
    ".....1223344.....",
    "....122233344....",
    "...12222333344...",
    "..1122222333344..",
    "....122223334....",
    "...12222233344...",
    "..1222222333344..",
    ".112222223333344.",
    "11222222233333444",
    ".111.12223334.33.",
    ".......kkk.......",
    ".......kkk.......",
]);

pub const PALM: Sprite = Sprite::new(&[
    "....333......33....",
    "..33333333.33333...",
    ".33222.3333322.333.",
    ".32.....3432....23.",
    ".3..3333444333...3.",
    "...33333343.3333...",
    "..3322..3k33..233..",
    ".332...33k.33...23.",
    ".32...33.k..32...3.",
    ".3....3..kk.32.....",
    "......3..1k..3.....",
    ".........1k........",
    ".........1k........",
    "........1kk........",
    "........1k.........",
    "........1k.........",
    ".......11kk........",
]);

pub const CACTUS: Sprite = Sprite::new(&[
    "......33.....",
    ".....2334....",
    ".....2334....",
    ".....2334.33.",
    ".33..2334.234",
    "234..2334.234",
    "234..2334.234",
    "234..23342234",
    "22342233422..",
    ".2222233.....",
    "...22334.....",
    ".....2334....",
    ".....2334....",
    ".....2334....",
    ".....1223....",
    "....11111k...",
]);

pub const BUSH: Sprite =
    Sprite::new(&["...333....", ".2334433..", "2233444332", "1223333322", "1122233221", ".11222211."]);

/// A hut from above, with a light in its window.
pub const HUT: Sprite = Sprite::new(&[
    "....................",
    "....444444444444....",
    "...44444444444444...",
    "..4444444444444444..",
    ".444444444444444444.",
    "33333333333333333333",
    ".222222222222222222.",
    ".222222222222222222.",
    ".22hhh22kkkk22hhh22.",
    ".22hhh22kkkk22hhh22.",
    ".22hhh22kkkk22hhh22.",
    ".22222222kkk2222222.",
    ".11111111kkk1111111.",
]);

/// A sunshade on the beach.
pub const SHADE: Sprite = Sprite::new(&[
    "....hh44....",
    "..44hhh4hh..",
    ".h44hhh44hh.",
    ".hh44hh44hh4",
    "4hhh4h44hh44",
    "444hhkhhh444",
    "4444hh4hh444",
    "hh44h44hhh4h",
    ".hh444hhh4h.",
    ".hhh444hh44.",
    "..hh444h44..",
    "....44hh....",
]);

/// A boat with a sail.
pub const BOAT: Sprite = Sprite::new(&[
    ".....4.....",
    "....44.....",
    "....444....",
    "...4444....",
    "...44444...",
    "..444443...",
    "..4444433..",
    ".44444433..",
    ".....k.....",
    "hhhhhhhhhhh",
    ".hhhhhhhhh.",
    "..1111111..",
]);

/// A snowman.
pub const SNOWMAN: Sprite = Sprite::new(&[
    "...kkkk...",
    "...kkkk...",
    "..kkkkkk..",
    "...4444...",
    "...k4k4...",
    "...4hh4...",
    "..hhhhhh..",
    "..4444h4..",
    ".444k4443.",
    ".444444433",
    ".444k44433",
    ".444444433",
    "..4444433.",
    "...33333..",
]);

/// The letters of the name at the start, 9 rows high.
pub const LETTERS: [(char, Sprite); 11] = [
    ('R', Sprite::new(&["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#", ".....", "....."])),
    ('o', Sprite::new(&[".....", ".....", ".###.", "#...#", "#...#", "#...#", ".###.", ".....", "....."])),
    ('a', Sprite::new(&[".....", ".....", ".###.", "....#", ".####", "#...#", ".####", ".....", "....."])),
    ('d', Sprite::new(&["....#", "....#", ".####", "#...#", "#...#", "#...#", ".####", ".....", "....."])),
    ('F', Sprite::new(&["#####", "#....", "#....", "####.", "#....", "#....", "#....", ".....", "....."])),
    ('i', Sprite::new(&["##", "..", "##", ".#", ".#", ".#", ".#", "..", ".."])),
    ('g', Sprite::new(&[".....", ".....", ".####", "#...#", "#...#", "#...#", ".####", "....#", ".###."])),
    ('h', Sprite::new(&["#....", "#....", "#.##.", "##..#", "#...#", "#...#", "#...#", ".....", "....."])),
    ('t', Sprite::new(&[".#..", ".#..", "####", ".#..", ".#..", ".#..", "..##", "....", "...."])),
    ('e', Sprite::new(&[".....", ".....", ".###.", "#...#", "#####", "#....", ".###.", ".....", "....."])),
    ('r', Sprite::new(&["....", "....", "#.##", "##..", "#...", "#...", "#...", "....", "...."])),
];

#[cfg(test)]
mod tests {
    use super::*;
    use crate::stage::Hazard;
    use crate::traffic::Kind;

    #[test]
    fn every_row_of_a_drawing_is_as_long_as_the_others() {
        let all = [
            PLAYER, CAR, SMALL, WEAVER, TRUCK, FUEL, OIL, ROCK, WORKS, WARNING, COMING, DROP, PINE, PALM, CACTUS, BUSH,
            HUT, SHADE, BOAT, SNOWMAN,
        ];
        for sprite in all.into_iter().chain(LETTERS.map(|(_, letter)| letter)) {
            for row in sprite.rows {
                assert_eq!(row.len() as i32, sprite.width(), "{row}");
            }
        }
    }

    #[test]
    fn the_cars_are_as_large_as_the_rules_say() {
        let sizes = [
            (CAR, Kind::Car),
            (SMALL, Kind::Small),
            (WEAVER, Kind::Weaver),
            (TRUCK, Kind::Truck),
            (FUEL, Kind::Fuel),
            (WORKS, Kind::Lying(Hazard::Works)),
        ];
        for (sprite, kind) in sizes {
            assert!((sprite.width() - kind.width() as i32).abs() <= 2, "{kind:?}");
            assert_eq!(sprite.height(), kind.length() as i32, "{kind:?}");
        }
        assert_eq!((PLAYER.width() as f32, PLAYER.height() as f32), (crate::race::CAR_WIDTH, crate::race::CAR_LENGTH));
    }
}
