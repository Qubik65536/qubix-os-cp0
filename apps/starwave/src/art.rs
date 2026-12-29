//! The ships as text: a dot is see-through. `b` is the body, `l` its light parts, and `d` its dark ones.

use arcade::Sprite;

pub const PLAYER: Sprite = Sprite::new(&[
    "......l......",
    ".....bbb.....",
    ".....bdb.....",
    "..b..bdb..b..",
    ".bb.bbbbb.bb.",
    ".bbbblllbbbb.",
    "bbbbbbbbbbbbb",
    "bb.bb...bb.bb",
]);

/// Both pictures of each kind of enemy, the most precious one first.
pub const ENEMIES: [[Sprite; 2]; 3] = [
    [
        Sprite::new(&[
            ".....l.....",
            "....bbb....",
            "...bbbbb...",
            "..bdbbbdb..",
            ".bbbbbbbbb.",
            "...b.b.b...",
            "..b..b..b..",
            "...........",
        ]),
        Sprite::new(&[
            ".....l.....",
            "....bbb....",
            "...bbbbb...",
            "..bdbbbdb..",
            ".bbbbbbbbb.",
            "...b.b.b...",
            "....b.b....",
            "...........",
        ]),
    ],
    [
        Sprite::new(&[
            "b.........b",
            "bb..bbb..bb",
            "bbbbbbbbbbb",
            ".bbdblbdbb.",
            "..bbbbbbb..",
            "...bb.bb...",
            "...........",
            "...........",
        ]),
        Sprite::new(&[
            "...........",
            "....bbb....",
            ".bbbbbbbbb.",
            "bbbdblbdbbb",
            "bbbbbbbbbbb",
            "bb.bb.bb.bb",
            "b.........b",
            "...........",
        ]),
    ],
    [
        Sprite::new(&[
            "...bbbbb...",
            ".bbbbbbbbb.",
            "bbddbbbddbb",
            "bbbbbbbbbbb",
            ".bbb...bbb.",
            "bb...l...bb",
            "...........",
            "...........",
        ]),
        Sprite::new(&[
            "...bbbbb...",
            ".bbbbbbbbb.",
            "bbddbbbddbb",
            "bbbbbbbbbbb",
            ".bbb...bbb.",
            "..bb.l.bb..",
            "...........",
            "...........",
        ]),
    ],
];

pub const SAUCER: Sprite = Sprite::new(&[
    "......lll......",
    "....bbbbbbb....",
    "..bbbbbbbbbbb..",
    ".bbdbbdbbdbbdb.",
    "bbbbbbbbbbbbbbb",
    "...bb.....bb...",
]);

/// What falls down: two shots, quick shots, and a ship.
pub const GIFTS: [Sprite; 3] = [
    Sprite::new(&["l...l", "l...l", "l...l", "l...l", "l...l"]),
    Sprite::new(&["..l..", ".lll.", "l.l.l", ".lll.", "l.l.l"]),
    Sprite::new(&["..l..", "..l..", ".lll.", "lllll", "l.l.l"]),
];

/// A shield before anything has hit it.
pub const SHIELD: [&str; 12] = [
    "....##############....",
    "..##################..",
    ".####################.",
    "######################",
    "######################",
    "######################",
    "######################",
    "######################",
    "########......########",
    "#######........#######",
    "######..........######",
    "######..........######",
];
