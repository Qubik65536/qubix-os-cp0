//! The drawings, as text. A tank points up, and the picture turns it.
//!
//! Tanks: 0 to 3 the tracks, which move; o the outline, b the body, d its dark parts, l its light ones, g the gun.

use arcade::Sprite;

/// Player one: a round turret and one gun.
pub const PLAYER_ONE: Sprite = Sprite::new(&[
    ".......ll.......",
    ".......gg.......",
    ".000o..gg..o000.",
    ".111olbggbbo111.",
    ".222obbggbbo222.",
    ".333obbllbbo333.",
    ".000obllllbo000.",
    ".111ollddllo111.",
    ".222ollddllo222.",
    ".333obllllbo333.",
    ".000obbllbbo000.",
    ".111obbbbbbo111.",
    ".222oddddddo222.",
    ".333o.dddd.o333.",
    ".000........000.",
    "................",
]);

/// Player two: a square turret and two guns, so that it differs without its colour.
pub const PLAYER_TWO: Sprite = Sprite::new(&[
    "....ll....ll....",
    "....gg....gg....",
    ".00.gg....gg.00.",
    ".11ogg.oo.ggo11.",
    ".22oggbbbbggo22.",
    ".33ollllllllo33.",
    ".00olddddddlo00.",
    ".11old.dd.dlo11.",
    ".22old.dd.dlo22.",
    ".33olddddddlo33.",
    ".00ollllllllo00.",
    ".11obbbbbbbbo11.",
    ".22obbbbbbbbo22.",
    ".33oddddddddo33.",
    ".00..oooooo..00.",
    "................",
]);

/// The usual tank of the computer: a small turret on a plain body.
pub const PATROL: Sprite = Sprite::new(&[
    "................",
    ".......gg.......",
    ".00....gg....00.",
    ".11o...gg...o11.",
    ".22obbbggbbbo22.",
    ".33obbbggbbbo33.",
    ".00obboooobbo00.",
    ".11obbolloobo11.",
    ".22obbolloobo22.",
    ".33obboooobbo33.",
    ".00obbbbbbbbo00.",
    ".11obdbddbdbo11.",
    ".22obdbddbdbo22.",
    ".33obbbbbbbbo33.",
    ".00..........00.",
    "................",
]);

/// The scout: slim, with a pointed nose.
pub const SCOUT: Sprite = Sprite::new(&[
    "................",
    ".......gg.......",
    ".......gg.......",
    "......oggo......",
    ".00..obggbo..00.",
    ".11.obbggbbo.11.",
    ".22oblbggblbo22.",
    ".33obloooolbo33.",
    ".00..olllo...00.",
    "....oboooobo....",
    ".22obdbbbbdbo22.",
    ".33obdbbbbdbo33.",
    ".00oddddddddo00.",
    ".11..oo..oo..11.",
    ".22..........22.",
    "................",
]);

/// The heavy tank: wide tracks and a large turret.
pub const HEAVY: Sprite = Sprite::new(&[
    "......oggo......",
    "0000..oggo..0000",
    "1111oooggooo1111",
    "2222obbggbbo2222",
    "3333oboggobo3333",
    "0000oolllloo0000",
    "1111olbbbblo1111",
    "2222olbddblo2222",
    "3333olbddblo3333",
    "0000olbbbblo0000",
    "1111oolllloo1111",
    "2222oboooobo2222",
    "3333obbbbbbo3333",
    "0000oddddddo0000",
    "1111oddddddo1111",
    "2222oooooooo2222",
]);

/// The sharpshooter: a long gun with a wide muzzle.
pub const SHARPSHOOTER: Sprite = Sprite::new(&[
    "......llll......",
    ".......gg.......",
    ".......gg.......",
    ".......gg.......",
    ".......gg.......",
    ".00....gg....00.",
    ".11o..oggo..o11.",
    ".22obobggbobo22.",
    ".33obobllbobo33.",
    ".00obolddlobo00.",
    ".11obolddlobo11.",
    ".22obobllbobo22.",
    ".33odboooobdo33.",
    ".00oddddddddo00.",
    ".11..........11.",
    "................",
]);

/// The base: a flag on a small fort. f is the flag, w the wall, k its dark parts and p the pole.
pub const BASE: Sprite = Sprite::new(&[
    "....pff.........",
    "....pffffff.....",
    "....pffffffff...",
    "....pffffffff...",
    "....pffffffff...",
    "....p..ffffff...",
    "....p...........",
    "ww..p.wwww....ww",
    "ww..p.wwww....ww",
    "wwwwwwwwwwwwwwww",
    "wwwwwwwwwwwwwwww",
    "wkkwwwwkkwwwwkkw",
    "wkkwwwkkkkwwwkkw",
    "wwwwwwkkkkwwwwww",
    "wwwwwwkkkkwwwwww",
    "kkkkkkkkkkkkkkkk",
]);

/// The base after its last hit.
pub const RUIN: Sprite = Sprite::new(&[
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    ".........w......",
    "w........ww.....",
    "ww......www...w.",
    "wkk..w..kkw..ww.",
    "wkkw.wkkkkw..kkw",
    "wwwwkwkkkkwwkwww",
    "wwkwwwkkkkwkwwww",
    "kkkkkkkkkkkkkkkk",
]);

/// The pickups, 10 x 10 pixels, for the middle of their box.
pub const SHIELD: Sprite = Sprite::new(&[
    "xxxxxxxxxx",
    "x........x",
    "x.xxxx...x",
    "x.xxxx...x",
    "x.xxxx...x",
    "x........x",
    ".x......x.",
    ".xx....xx.",
    "..xx..xx..",
    "...xxxx...",
]);
pub const SHELLS: Sprite = Sprite::new(&[
    "..x....x..",
    ".xxx..xxx.",
    ".xxx..xxx.",
    ".xxx..xxx.",
    ".xxx..xxx.",
    ".xxx..xxx.",
    "..........",
    ".xxx..xxx.",
    ".xxx..xxx.",
    ".xxx..xxx.",
]);
pub const REPAIR: Sprite = Sprite::new(&[
    "...xxxx...",
    "...xxxx...",
    "...xxxx...",
    "xxxxxxxxxx",
    "xxxxxxxxxx",
    "xxxxxxxxxx",
    "xxxxxxxxxx",
    "...xxxx...",
    "...xxxx...",
    "...xxxx...",
]);
pub const FREEZE: Sprite = Sprite::new(&[
    "....xx....",
    ".x..xx..x.",
    "..x.xx.x..",
    "...xxxx...",
    "xxxxxxxxxx",
    "xxxxxxxxxx",
    "...xxxx...",
    "..x.xx.x..",
    ".x..xx..x.",
    "....xx....",
]);
pub const BOMB: Sprite = Sprite::new(&[
    "......x.x.",
    ".....x..x.",
    "....xx....",
    "..xxxxxx..",
    ".xxxxxxxx.",
    ".x.xxxxxx.",
    ".x.xxxxxx.",
    ".xxxxxxxx.",
    "..xxxxxx..",
    "...xxxx...",
]);

/// The star in which a tank appears, small and large.
pub const STARS: [Sprite; 3] = [
    Sprite::new(&[
        "................",
        "................",
        "................",
        "................",
        "................",
        ".......xx.......",
        ".......xx.......",
        ".....xxxxxx.....",
        ".....xxxxxx.....",
        ".......xx.......",
        ".......xx.......",
        "................",
        "................",
        "................",
        "................",
        "................",
    ]),
    Sprite::new(&[
        "................",
        "................",
        "................",
        ".......xx.......",
        ".......xx.......",
        ".....x.xx.x.....",
        "......xxxx......",
        "...xxxxxxxxxx...",
        "...xxxxxxxxxx...",
        "......xxxx......",
        ".....x.xx.x.....",
        ".......xx.......",
        ".......xx.......",
        "................",
        "................",
        "................",
    ]),
    Sprite::new(&[
        ".......xx.......",
        ".......xx.......",
        ".......xx.......",
        "...x...xx...x...",
        "....x..xx..x....",
        ".....xxxxxx.....",
        ".....xxxxxx.....",
        "xxxxxxxxxxxxxxxx",
        "xxxxxxxxxxxxxxxx",
        ".....xxxxxx.....",
        ".....xxxxxx.....",
        "....x..xx..x....",
        "...x...xx...x...",
        ".......xx.......",
        ".......xx.......",
        ".......xx.......",
    ]),
];

/// The flash at a gun, pointing up.
pub const FLASH: Sprite = Sprite::new(&["...ww...", ".w.ww.w.", ".wwwwww.", "..wwww..", "...ww..."]);

/// A tank of the computer that is still to come.
pub const SMALL_TANK: Sprite = Sprite::new(&[
    "..xx..", //
    "x.xx.x", "xxxxxx", "xxxxxx", "xxxxxx", "x....x",
]);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_row_of_a_drawing_is_equally_long() {
        let tanks = [PLAYER_ONE, PLAYER_TWO, PATROL, SCOUT, HEAVY, SHARPSHOOTER, BASE, RUIN];
        for sprite in tanks.iter().chain(&STARS) {
            assert_eq!((sprite.width(), sprite.height()), (16, 16));
        }
        let pickups = [SHIELD, SHELLS, REPAIR, FREEZE, BOMB];
        assert!(pickups.iter().all(|sprite| (sprite.width(), sprite.height()) == (10, 10)));
        for sprite in tanks.iter().chain(&STARS).chain(&pickups).chain(&[FLASH, SMALL_TANK]) {
            assert!(sprite.rows.iter().all(|row| row.is_ascii() && row.len() as i32 == sprite.width()), "{sprite:?}");
        }
    }
}
