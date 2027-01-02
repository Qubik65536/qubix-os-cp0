//! The roads: eight circuits and six rally stages. A circuit is a ring of corners with a radius each, and a stage is a list of
//! straights and bends. Both become a row of nodes, a few metres apart, with the bend and the height of the road.

use std::f32::consts::{PI, TAU};

/// The nodes are about so many metres apart.
const SPACING: f32 = 4.0;
/// A bend begins and ends over about so many metres, as on a real road.
const EASE: f32 = 9.0;
/// A bend with a larger radius than this is no corner.
const WIDEST: f32 = 190.0;
/// The road of a stage goes on behind its finish.
const RUN_OFF: f32 = 90.0;
/// A car stands so far from the start of a stage.
const RUN_UP: f32 = 24.0;

/// What the road is made of.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Surface {
    Tarmac,
    Gravel,
    Snow,
}

impl Surface {
    /// How much of the grip on tarmac is left.
    pub fn grip(self) -> f32 {
        match self {
            Surface::Tarmac => 1.0,
            Surface::Gravel => 0.72,
            Surface::Snow => 0.56,
        }
    }
}

/// What is beside the road.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scenery {
    Woods,
    City,
    Field,
    Mountains,
    Desert,
}

enum Shape {
    /// The points where two straights would meet, in metres to the right and down, with the radius of the corner there. The
    /// start is on the way from the last point to the first one, after that part of it.
    Ring(f32, &'static [(f32, f32, f32)]),
    /// For each bend the straight before it, the angle in degrees, where right is more than 0, and the radius.
    Road(&'static [(f32, f32, f32)]),
}

pub struct Layout {
    pub name: &'static str,
    /// The name in the file.
    pub key: &'static str,
    pub about: &'static str,
    shape: Shape,
    scale: f32,
    /// Half the width of the road, and how far the wall is from its edge.
    pub half: f32,
    pub verge: f32,
    pub surface: Surface,
    pub scenery: Scenery,
    pub is_night: bool,
    /// The height in metres at parts of the length. Between them the road rises and falls evenly.
    hills: &'static [(f32, f32)],
}

/// The circuits. Six follow the character of famous ones, and the last two are made up.
pub const CIRCUITS: [Layout; 8] = [
    Layout {
        name: "Royal Park",
        key: "royal-park",
        about: "Long straights, and hard braking.",
        shape: Shape::Ring(
            0.35,
            &[
                (150.0, 640.0, 11.0),
                (138.0, 600.0, 13.0),
                (20.0, 560.0, 120.0),
                (60.0, 330.0, 13.0),
                (42.0, 292.0, 13.0),
                (50.0, 120.0, 48.0),
                (230.0, 80.0, 40.0),
                (560.0, 330.0, 38.0),
                (620.0, 335.0, 38.0),
                (680.0, 390.0, 60.0),
                (1110.0, 410.0, 62.0),
                (1120.0, 640.0, 100.0),
            ],
        ),
        scale: 1.25,
        half: 5.5,
        verge: 7.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Woods,
        is_night: false,
        hills: &[(0.0, 0.0), (0.3, 3.0), (0.55, -2.0), (0.8, 1.0)],
    },
    Layout {
        name: "Forest",
        key: "forest",
        about: "Fast bends over high hills.",
        shape: Shape::Ring(
            0.5,
            &[
                (60.0, 120.0, 12.0),
                (250.0, 300.0, 66.0),
                (300.0, 290.0, 56.0),
                (380.0, 210.0, 110.0),
                (960.0, 60.0, 32.0),
                (985.0, 110.0, 30.0),
                (1040.0, 135.0, 40.0),
                (1060.0, 260.0, 34.0),
                (960.0, 285.0, 40.0),
                (900.0, 400.0, 110.0),
                (960.0, 520.0, 90.0),
                (1060.0, 560.0, 40.0),
                (1080.0, 640.0, 45.0),
                (1000.0, 720.0, 60.0),
                (800.0, 690.0, 60.0),
                (560.0, 470.0, 260.0),
                (260.0, 430.0, 13.0),
                (240.0, 395.0, 13.0),
            ],
        ),
        scale: 1.25,
        half: 5.5,
        verge: 7.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Woods,
        is_night: false,
        hills: &[
            (0.0, 0.0),
            (0.04, 2.0),
            (0.125, -24.0),
            (0.2, 2.0),
            (0.34, 18.0),
            (0.5, -6.0),
            (0.68, -18.0),
            (0.9, -2.0),
        ],
    },
    Layout {
        name: "Harbour",
        key: "harbour",
        about: "Narrow streets with walls close by.",
        shape: Shape::Ring(
            0.5,
            &[
                (150.0, 90.0, 14.0),
                (330.0, 40.0, 40.0),
                (400.0, -30.0, 50.0),
                (470.0, -20.0, 18.0),
                (500.0, 60.0, 12.0),
                (560.0, 70.0, 10.0),
                (590.0, 140.0, 16.0),
                (560.0, 190.0, 20.0),
                (300.0, 250.0, 160.0),
                (215.0, 235.0, 10.0),
                (190.0, 262.0, 10.0),
                (60.0, 250.0, 24.0),
                (20.0, 300.0, 16.0),
                (-30.0, 290.0, 15.0),
                (-60.0, 330.0, 10.0),
                (-100.0, 300.0, 9.0),
                (-60.0, 200.0, 30.0),
            ],
        ),
        scale: 1.3,
        half: 4.5,
        verge: 1.9,
        surface: Surface::Tarmac,
        scenery: Scenery::City,
        is_night: false,
        hills: &[(0.0, 0.0), (0.08, 1.0), (0.2, 14.0), (0.3, 12.0), (0.42, 0.0), (0.7, -2.0)],
    },
    Layout {
        name: "Airfield",
        key: "airfield",
        about: "Wide open, with a row of fast bends.",
        shape: Shape::Ring(
            0.45,
            &[
                (520.0, 60.0, 80.0),
                (640.0, 110.0, 26.0),
                (590.0, 190.0, 16.0),
                (660.0, 260.0, 70.0),
                (1010.0, 330.0, 30.0),
                (1020.0, 420.0, 34.0),
                (900.0, 440.0, 90.0),
                (820.0, 620.0, 105.0),
                (700.0, 600.0, 66.0),
                (640.0, 680.0, 58.0),
                (560.0, 650.0, 58.0),
                (480.0, 740.0, 55.0),
                (40.0, 560.0, 48.0),
                (60.0, 440.0, 86.0),
                (130.0, 420.0, 16.0),
                (110.0, 370.0, 14.0),
            ],
        ),
        scale: 1.25,
        half: 6.0,
        verge: 9.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Field,
        is_night: false,
        hills: &[(0.0, 0.0), (0.4, 2.0), (0.7, -1.0)],
    },
    Layout {
        name: "Figure 8",
        key: "figure-8",
        about: "Bends to both sides, and a bridge.",
        shape: Shape::Ring(
            0.5,
            &[
                (960.0, 520.0, 70.0),
                (990.0, 380.0, 55.0),
                (900.0, 330.0, 75.0),
                (880.0, 240.0, 75.0),
                (790.0, 200.0, 70.0),
                (770.0, 120.0, 75.0),
                (640.0, 60.0, 110.0),
                (540.0, 150.0, 45.0),
                (560.0, 260.0, 28.0),
                (660.0, 330.0, 90.0),
                (640.0, 470.0, 14.0),
                (480.0, 420.0, 150.0),
                (180.0, 380.0, 60.0),
                (30.0, 440.0, 50.0),
                (60.0, 560.0, 55.0),
                (380.0, 300.0, 150.0),
            ],
        ),
        scale: 1.25,
        half: 5.2,
        verge: 6.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Field,
        is_night: false,
        hills: &[(0.0, 9.0), (0.1, 2.0), (0.3, 14.0), (0.45, 2.0), (0.52, -1.0), (0.7, 6.0), (0.9, 12.0)],
    },
    Layout {
        name: "24 Hours",
        key: "24-hours",
        about: "A very long straight, in the night.",
        shape: Shape::Ring(
            0.3,
            &[
                (260.0, 640.0, 120.0),
                (215.0, 590.0, 22.0),
                (165.0, 585.0, 24.0),
                (110.0, 490.0, 60.0),
                (70.0, 420.0, 45.0),
                (90.0, 330.0, 70.0),
                (480.0, 235.0, 16.0),
                (500.0, 205.0, 16.0),
                (540.0, 222.0, 16.0),
                (900.0, 130.0, 16.0),
                (905.0, 98.0, 16.0),
                (950.0, 115.0, 16.0),
                (1290.0, 40.0, 24.0),
                (1270.0, 290.0, 45.0),
                (1180.0, 330.0, 26.0),
                (1160.0, 400.0, 11.0),
                (960.0, 410.0, 170.0),
                (840.0, 470.0, 70.0),
                (760.0, 440.0, 75.0),
                (660.0, 520.0, 70.0),
                (560.0, 500.0, 60.0),
                (500.0, 600.0, 14.0),
                (470.0, 600.0, 12.0),
                (440.0, 640.0, 16.0),
            ],
        ),
        scale: 1.4,
        half: 5.5,
        verge: 6.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Woods,
        is_night: true,
        hills: &[(0.0, 0.0), (0.05, 6.0), (0.13, 0.0), (0.45, 2.0), (0.54, 7.0), (0.6, 0.0), (0.8, -2.0)],
    },
    Layout {
        name: "Skyline",
        key: "skyline",
        about: "Steep hills around a city.",
        shape: Shape::Ring(
            0.5,
            &[
                (620.0, 40.0, 130.0),
                (760.0, 180.0, 48.0),
                (620.0, 260.0, 17.0),
                (700.0, 350.0, 34.0),
                (900.0, 330.0, 42.0),
                (960.0, 470.0, 55.0),
                (800.0, 560.0, 90.0),
                (560.0, 470.0, 28.0),
                (480.0, 560.0, 24.0),
                (360.0, 480.0, 60.0),
                (200.0, 560.0, 70.0),
                (60.0, 420.0, 40.0),
                (190.0, 310.0, 14.0),
                (90.0, 210.0, 50.0),
                (140.0, 50.0, 90.0),
            ],
        ),
        scale: 1.25,
        half: 5.0,
        verge: 4.0,
        surface: Surface::Tarmac,
        scenery: Scenery::City,
        is_night: true,
        hills: &[(0.0, 0.0), (0.12, 10.0), (0.25, -8.0), (0.4, 16.0), (0.55, 0.0), (0.7, 20.0), (0.86, 2.0)],
    },
    Layout {
        name: "Serpent",
        key: "serpent",
        about: "One bend after the other.",
        shape: Shape::Ring(
            0.5,
            &[
                (420.0, 60.0, 60.0),
                (520.0, 140.0, 45.0),
                (640.0, 60.0, 45.0),
                (760.0, 140.0, 42.0),
                (880.0, 60.0, 36.0),
                (1000.0, 160.0, 32.0),
                (900.0, 260.0, 22.0),
                (980.0, 370.0, 26.0),
                (840.0, 450.0, 34.0),
                (740.0, 350.0, 34.0),
                (620.0, 450.0, 34.0),
                (520.0, 340.0, 30.0),
                (400.0, 450.0, 30.0),
                (300.0, 330.0, 26.0),
                (170.0, 420.0, 30.0),
                (60.0, 300.0, 24.0),
                (150.0, 200.0, 16.0),
                (70.0, 90.0, 40.0),
            ],
        ),
        scale: 1.2,
        half: 4.8,
        verge: 5.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Desert,
        is_night: false,
        hills: &[(0.0, 0.0), (0.2, 5.0), (0.4, -3.0), (0.6, 6.0), (0.8, -2.0)],
    },
];

/// The rally stages, from one place to another. Four follow the character of famous ones, and the last two are made up.
pub const STAGES: [Layout; 6] = [
    Layout {
        name: "Lakes",
        key: "lakes",
        about: "Fast gravel with crests to jump over.",
        shape: Shape::Road(&[
            (180.0, -35.0, 120.0),
            (90.0, 50.0, 90.0),
            (60.0, -70.0, 70.0),
            (150.0, 30.0, 200.0),
            (120.0, 45.0, 80.0),
            (40.0, -60.0, 60.0),
            (200.0, -25.0, 220.0),
            (80.0, 80.0, 45.0),
            (60.0, -75.0, 50.0),
            (160.0, 40.0, 140.0),
            (50.0, -45.0, 110.0),
            (50.0, 50.0, 90.0),
            (240.0, -70.0, 60.0),
            (70.0, 85.0, 38.0),
            (90.0, -30.0, 180.0),
            (110.0, -60.0, 75.0),
            (60.0, 60.0, 75.0),
            (130.0, 35.0, 160.0),
            (40.0, -90.0, 34.0),
            (120.0, 55.0, 100.0),
            (170.0, 0.0, 0.0),
        ]),
        scale: 1.0,
        half: 3.4,
        verge: 2.0,
        surface: Surface::Gravel,
        scenery: Scenery::Woods,
        is_night: false,
        hills: &[
            (0.0, 0.0),
            (0.03, 0.0),
            (0.05, 7.0),
            (0.07, 0.0),
            (0.16, 2.0),
            (0.182, 9.5),
            (0.204, 1.0),
            (0.33, 2.0),
            (0.352, 9.5),
            (0.374, 1.0),
            (0.5, 3.0),
            (0.6, 0.0),
            (0.622, 8.0),
            (0.644, 0.0),
            (0.76, 2.0),
            (0.78, 9.0),
            (0.8, 1.0),
            (1.0, 0.0),
        ],
    },
    Layout {
        name: "High Pass",
        key: "high-pass",
        about: "Hairpins up a mountain and down.",
        shape: Shape::Road(&[
            (110.0, -40.0, 40.0),
            (60.0, 70.0, 24.0),
            (50.0, -165.0, 10.0),
            (90.0, 30.0, 50.0),
            (40.0, 160.0, 10.0),
            (110.0, -50.0, 28.0),
            (30.0, 60.0, 26.0),
            (60.0, -170.0, 9.0),
            (80.0, 45.0, 35.0),
            (30.0, -35.0, 45.0),
            (50.0, 165.0, 10.0),
            (60.0, -80.0, 20.0),
            (110.0, 60.0, 30.0),
            (40.0, -60.0, 24.0),
            (150.0, -95.0, 16.0),
            (70.0, 100.0, 15.0),
            (50.0, -45.0, 40.0),
            (90.0, 170.0, 10.0),
            (60.0, -60.0, 30.0),
            (40.0, -110.0, 13.0),
            (140.0, 70.0, 28.0),
            (50.0, -50.0, 35.0),
            (130.0, 0.0, 0.0),
        ]),
        scale: 1.0,
        half: 3.3,
        verge: 1.2,
        surface: Surface::Tarmac,
        scenery: Scenery::Mountains,
        is_night: false,
        hills: &[(0.0, 0.0), (0.5, 80.0), (0.58, 82.0), (1.0, 6.0)],
    },
    Layout {
        name: "Snowfield",
        key: "snowfield",
        about: "Snow has little grip. Brake early.",
        shape: Shape::Road(&[
            (150.0, 45.0, 80.0),
            (70.0, -60.0, 55.0),
            (50.0, 70.0, 48.0),
            (130.0, -40.0, 110.0),
            (40.0, -50.0, 60.0),
            (90.0, 95.0, 32.0),
            (170.0, -65.0, 60.0),
            (40.0, 60.0, 60.0),
            (40.0, -60.0, 60.0),
            (200.0, 80.0, 40.0),
            (60.0, -90.0, 34.0),
            (110.0, 35.0, 130.0),
            (50.0, 55.0, 62.0),
            (80.0, -105.0, 28.0),
            (140.0, 50.0, 90.0),
            (50.0, -45.0, 80.0),
            (120.0, 75.0, 42.0),
            (60.0, -60.0, 55.0),
            (160.0, 0.0, 0.0),
        ]),
        scale: 1.0,
        half: 3.6,
        verge: 1.2,
        surface: Surface::Snow,
        scenery: Scenery::Woods,
        is_night: false,
        hills: &[(0.0, 0.0), (0.2, 4.0), (0.35, -2.0), (0.55, 8.0), (0.75, 0.0), (1.0, 3.0)],
    },
    Layout {
        name: "Coast Road",
        key: "coast-road",
        about: "Tarmac that never goes straight.",
        shape: Shape::Road(&[
            (100.0, 50.0, 30.0),
            (30.0, -60.0, 26.0),
            (30.0, 55.0, 28.0),
            (40.0, -80.0, 20.0),
            (60.0, 65.0, 24.0),
            (25.0, -50.0, 34.0),
            (90.0, 90.0, 16.0),
            (35.0, -70.0, 22.0),
            (30.0, 60.0, 26.0),
            (70.0, -45.0, 40.0),
            (30.0, 80.0, 18.0),
            (40.0, -95.0, 15.0),
            (60.0, 50.0, 32.0),
            (25.0, -60.0, 26.0),
            (110.0, 70.0, 22.0),
            (30.0, -50.0, 36.0),
            (30.0, 55.0, 30.0),
            (50.0, -150.0, 11.0),
            (70.0, 60.0, 26.0),
            (30.0, 75.0, 20.0),
            (40.0, -65.0, 24.0),
            (90.0, 50.0, 40.0),
            (30.0, -80.0, 18.0),
            (60.0, 60.0, 28.0),
            (30.0, -40.0, 50.0),
            (120.0, 0.0, 0.0),
        ]),
        scale: 1.1,
        half: 3.2,
        verge: 1.0,
        surface: Surface::Tarmac,
        scenery: Scenery::Mountains,
        is_night: false,
        hills: &[(0.0, 0.0), (0.25, 12.0), (0.45, 4.0), (0.7, 18.0), (1.0, 2.0)],
    },
    Layout {
        name: "Red Gorge",
        key: "red-gorge",
        about: "Rough gravel between rocks.",
        shape: Shape::Road(&[
            (130.0, -60.0, 40.0),
            (50.0, 90.0, 22.0),
            (90.0, -45.0, 60.0),
            (40.0, -100.0, 18.0),
            (110.0, 55.0, 45.0),
            (30.0, 65.0, 35.0),
            (60.0, -160.0, 11.0),
            (130.0, 40.0, 80.0),
            (40.0, -70.0, 30.0),
            (50.0, 85.0, 24.0),
            (160.0, -35.0, 120.0),
            (60.0, 155.0, 12.0),
            (70.0, -90.0, 22.0),
            (40.0, 60.0, 40.0),
            (120.0, -50.0, 55.0),
            (30.0, -60.0, 30.0),
            (80.0, 110.0, 17.0),
            (140.0, -45.0, 70.0),
            (50.0, 70.0, 30.0),
            (110.0, 0.0, 0.0),
        ]),
        scale: 1.1,
        half: 3.3,
        verge: 1.2,
        surface: Surface::Gravel,
        scenery: Scenery::Desert,
        is_night: false,
        hills: &[(0.0, 0.0), (0.15, -14.0), (0.3, -4.0), (0.5, -20.0), (0.65, -6.0), (0.85, 6.0), (1.0, 2.0)],
    },
    Layout {
        name: "Badlands",
        key: "badlands",
        about: "Long straights into tight corners.",
        shape: Shape::Road(&[
            (260.0, 90.0, 18.0),
            (120.0, -60.0, 40.0),
            (300.0, -100.0, 15.0),
            (60.0, 70.0, 26.0),
            (60.0, -55.0, 36.0),
            (340.0, 110.0, 16.0),
            (90.0, -130.0, 13.0),
            (220.0, 35.0, 140.0),
            (110.0, -85.0, 22.0),
            (50.0, 80.0, 24.0),
            (280.0, -95.0, 17.0),
            (70.0, 100.0, 16.0),
            (200.0, -40.0, 100.0),
            (60.0, -60.0, 30.0),
            (200.0, 0.0, 0.0),
        ]),
        scale: 1.0,
        half: 3.6,
        verge: 3.0,
        surface: Surface::Gravel,
        scenery: Scenery::Desert,
        is_night: false,
        hills: &[
            (0.0, 0.0),
            (0.06, 3.0),
            (0.2, -2.0),
            (0.24, 2.5),
            (0.28, -1.0),
            (0.5, 4.0),
            (0.7, -3.0),
            (0.74, 2.0),
            (0.78, -2.0),
            (1.0, 0.0),
        ],
    },
];

/// A piece of the way: straight with a turn of 0, or an arc.
#[derive(Clone, Copy, Debug)]
struct Piece {
    x: f32,
    y: f32,
    heading: f32,
    /// In radians, where right is more than 0.
    turn: f32,
    length: f32,
}

impl Piece {
    fn at(&self, way: f32) -> (f32, f32) {
        let bend = self.turn / self.length.max(0.01);
        if self.turn == 0.0 {
            return (self.x + way * self.heading.cos(), self.y + way * self.heading.sin());
        }
        let now = self.heading + bend * way;
        (self.x + (now.sin() - self.heading.sin()) / bend, self.y - (now.cos() - self.heading.cos()) / bend)
    }
}

fn angle_between(from: f32, to: f32) -> f32 {
    (to - from + PI).rem_euclid(TAU) - PI
}

/// Rounds the corners of a ring. Where two corners have no room for both, they get smaller.
fn round_corners(start: f32, points: &[(f32, f32, f32)], scale: f32) -> Vec<Piece> {
    let count = points.len();
    let point = |index: usize| (points[index % count].0 * scale, points[index % count].1 * scale);
    let away = |index: usize| {
        let (from, to) = (point(index + count - 1), point(index));
        ((to.0 - from.0).hypot(to.1 - from.1), (to.1 - from.1).atan2(to.0 - from.0))
    };
    let turn = |index: usize| angle_between(away(index).1, away(index + 1).1);
    // How much of both straights a corner takes.
    let mut cuts: Vec<f32> =
        (0..count).map(|index| points[index].2 * scale * (turn(index).abs() / 2.0).tan()).collect();
    for index in 0..count {
        let before = (index + count - 1) % count;
        let (room, wanted) = (away(index).0, cuts[before] + cuts[index]);
        if wanted > room {
            (cuts[before], cuts[index]) = (cuts[before] * room / wanted, cuts[index] * room / wanted);
        }
    }
    let mut pieces = Vec::with_capacity(2 * count + 1);
    for index in 0..count {
        let before = (index + count - 1) % count;
        let ((x, y), (length, heading)) = (point(before), away(index));
        let straight = Piece {
            x: x + cuts[before] * heading.cos(),
            y: y + cuts[before] * heading.sin(),
            heading,
            turn: 0.0,
            length: (length - cuts[before] - cuts[index]).max(0.0),
        };
        let (x, y) = straight.at(straight.length);
        pieces.push(straight);
        let radius = cuts[index] / (turn(index).abs() / 2.0).tan();
        pieces.push(Piece { x, y, heading, turn: turn(index), length: radius * turn(index).abs() });
    }
    // The first straight is cut in two at the start.
    let first = pieces[0];
    let (x, y) = first.at(first.length * start);
    pieces[0] = Piece { x, y, length: first.length * (1.0 - start), ..first };
    pieces.push(Piece { length: first.length * start, ..first });
    pieces
}

fn follow_bends(bends: &[(f32, f32, f32)], scale: f32) -> Vec<Piece> {
    let (mut x, mut y, mut heading) = (0.0, 0.0, 0.0);
    let mut pieces = Vec::with_capacity(2 * bends.len());
    for (straight, degrees, radius) in bends {
        let turn = degrees.to_radians();
        for (turn, length) in [(0.0, straight * scale), (turn, radius * scale * turn.abs())] {
            let piece = Piece { x, y, heading, turn, length };
            (x, y) = piece.at(length);
            heading += turn;
            pieces.push(piece);
        }
    }
    pieces
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Node {
    /// One over the radius, in 1/m. Right is more than 0.
    pub bend: f32,
    pub height: f32,
    /// The direction from the start on, in radians.
    pub heading: f32,
    /// The place on the map, from 0 to 1 of its larger side.
    pub map: (f32, f32),
}

/// A corner for the signs.
#[derive(Clone, Copy, Debug)]
pub struct Corner {
    pub start: f32,
    pub end: f32,
    /// -1 is left, 1 is right.
    pub side: i32,
    /// From 1, which is a hairpin, to 6, which is almost straight. Rally drivers use these numbers.
    pub grade: u8,
}

pub struct Track {
    pub layout: &'static Layout,
    pub is_ring: bool,
    pub nodes: Vec<Node>,
    /// The metres between two nodes, and of the whole road.
    pub gap: f32,
    pub length: f32,
    pub corners: Vec<Corner>,
    /// The width and the height of the map, of which the larger one is 1.
    pub map_size: (f32, f32),
    /// The number of the node where the road goes under itself.
    pub bridge: Option<usize>,
}

fn grade_of(radius: f32) -> u8 {
    1 + [15.0, 24.0, 38.0, 58.0, 95.0].iter().filter(|limit| radius > **limit).count() as u8
}

impl Track {
    pub fn new(layout: &'static Layout) -> Track {
        let (is_ring, pieces) = match &layout.shape {
            Shape::Ring(start, points) => (true, round_corners(*start, points, layout.scale)),
            Shape::Road(bends) => (false, follow_bends(bends, layout.scale)),
        };
        let length: f32 = pieces.iter().map(|piece| piece.length).sum();
        let count = (length / SPACING).round() as usize;
        let gap = length / count as f32;
        let mut nodes = vec![Node::default(); count];
        // Where each node is, and the bend there.
        let (mut piece, mut begin) = (0, 0.0);
        for (index, node) in nodes.iter_mut().enumerate() {
            let way = index as f32 * gap;
            while piece + 1 < pieces.len() && way >= begin + pieces[piece].length {
                begin += pieces[piece].length;
                piece += 1;
            }
            node.map = pieces[piece].at(way - begin);
        }
        let mut track =
            Track { layout, is_ring, nodes, gap, length, corners: Vec::new(), map_size: (1.0, 1.0), bridge: None };
        track.lay_bends(&pieces);
        track.lay_hills();
        track.fit_map();
        track.find_bridge();
        track.find_corners();
        track
    }

    /// Spreads the turn of each piece over the nodes, with soft ends. So the turns of all nodes together are those of the pieces.
    fn lay_bends(&mut self, pieces: &[Piece]) {
        let count = self.nodes.len();
        // The heading that the road has turned through up to a place, as a line with corners in it.
        let mut starts = vec![(0.0, 0.0)];
        for (index, piece) in pieces.iter().enumerate() {
            starts.push((starts[index].0 + piece.length, starts[index].1 + piece.turn));
        }
        let turned = |way: f32| {
            let next = starts.partition_point(|start| start.0 <= way).clamp(1, pieces.len());
            let ((begin, turn), piece) = (starts[next - 1], pieces[next - 1]);
            turn + piece.turn * ((way - begin) / piece.length.max(0.01)).clamp(0.0, 1.0)
        };
        let whole = turned(self.length);
        let wrapped = |way: f32| match self.is_ring {
            true => turned(way.rem_euclid(self.length)) + whole * way.div_euclid(self.length),
            false => turned(way.clamp(0.0, self.length)),
        };
        let soft = |way: f32| {
            (-4..=4)
                .map(|step| wrapped(way + step as f32 / 4.0 * EASE) * (5 - i32::abs(step)) as f32 / 25.0)
                .sum::<f32>()
        };
        let headings: Vec<f32> = (0..=count).map(|index| soft((index as f32 - 0.5) * self.gap)).collect();
        for (index, node) in self.nodes.iter_mut().enumerate() {
            node.bend = (headings[index + 1] - headings[index]) / self.gap;
            node.heading = (headings[index + 1] + headings[index]) / 2.0;
        }
    }

    fn lay_hills(&mut self) {
        let hills = self.layout.hills;
        let count = self.nodes.len() as f32;
        // A ring ends as high as it begins.
        let last = if self.is_ring { (1.0, hills[0].1) } else { hills[hills.len() - 1] };
        for (index, node) in self.nodes.iter_mut().enumerate() {
            let part = index as f32 / count;
            let next = hills.iter().position(|hill| hill.0 > part).unwrap_or(hills.len());
            let (from, to) = (hills[next - 1], hills.get(next).copied().unwrap_or(last));
            let way = if to.0 > from.0 { (part - from.0) / (to.0 - from.0) } else { 1.0 };
            node.height = from.1 + (to.1 - from.1) * (1.0 - (way.clamp(0.0, 1.0) * PI).cos()) / 2.0;
        }
    }

    fn fit_map(&mut self) {
        let side = |of: fn(&Node) -> f32| {
            let values = self.nodes.iter().map(of);
            (values.clone().fold(f32::MAX, f32::min), values.fold(f32::MIN, f32::max))
        };
        let ((left, right), (top, bottom)) = (side(|node| node.map.0), side(|node| node.map.1));
        let size = (right - left).max(bottom - top);
        for node in &mut self.nodes {
            node.map = ((node.map.0 - left) / size, (node.map.1 - top) / size);
        }
        self.map_size = ((right - left) / size, (bottom - top) / size);
    }

    /// Where the road crosses itself, the lower part goes under a bridge.
    fn find_bridge(&mut self) {
        // Pieces of three nodes are short enough, and make a ninth of the pairs.
        const PIECE: usize = 3;
        let count = self.nodes.len() / PIECE;
        let map = |piece: usize| self.nodes[piece * PIECE].map;
        // Whether two places are on different sides of a piece. On a straight all is on it, and on no side.
        let is_between = |piece: usize, one: usize, two: usize| {
            let (a, b) = (map(piece), map(piece + 1));
            let side = |(x, y): (f32, f32)| (b.0 - a.0) * (y - a.1) - (b.1 - a.1) * (x - a.0);
            let (one, two) = (side(map(one)), side(map(two)));
            one.min(two) < -1e-6 && one.max(two) > 1e-6
        };
        let crossing = (0..count - 1).find_map(|one| {
            (one + 2..count - 1)
                .map(|two| (one, two))
                .find(|(one, two)| is_between(*one, *two, two + 1) && is_between(*two, *one, one + 1))
        });
        let height = |piece: usize| self.nodes[piece * PIECE].height;
        self.bridge = crossing.map(|(one, two)| PIECE * if height(one) < height(two) { one } else { two });
    }

    fn find_corners(&mut self) {
        let mut open: Option<(usize, f32)> = None;
        for index in 0..=self.nodes.len() {
            let bend = self.nodes.get(index).map_or(0.0, |node| node.bend);
            let side = if bend.abs() > 1.0 / WIDEST { bend.signum() } else { 0.0 };
            if let Some((start, tightest)) = open {
                if side == tightest.signum() {
                    open = Some((start, if bend.abs() > tightest.abs() { bend } else { tightest }));
                    continue;
                }
                let (start, end) = (start as f32 * self.gap, index as f32 * self.gap);
                let turn = (self.node(end).heading - self.node(start).heading).abs();
                if turn > 0.2 {
                    let side = tightest.signum() as i32;
                    self.corners.push(Corner { start, end, side, grade: grade_of(1.0 / tightest.abs()) });
                }
            }
            open = (side != 0.0).then_some((index, bend));
        }
    }

    /// The number of the node before a place, and the part of the way to the next one. Places go on from lap to lap, and are
    /// below 0 before the start.
    pub fn index(&self, place: f32) -> (usize, f32) {
        let steps = place / self.gap;
        let count = self.nodes.len() as i32;
        if self.is_ring {
            return ((steps.floor() as i32).rem_euclid(count) as usize, steps - steps.floor());
        }
        let steps = steps.clamp(0.0, count as f32 - 1.0);
        (steps as usize, steps.fract())
    }

    /// The node after this one. At the end of a stage it is the same one.
    pub fn next(&self, index: usize) -> usize {
        match (index + 1 < self.nodes.len(), self.is_ring) {
            (true, _) => index + 1,
            (false, true) => 0,
            (false, false) => index,
        }
    }

    pub fn node(&self, place: f32) -> &Node {
        &self.nodes[self.index(place).0]
    }

    /// The value of a field between two nodes.
    pub fn between(&self, place: f32, of: impl Fn(usize) -> f32) -> f32 {
        let (index, part) = self.index(place);
        let (from, to) = (of(index), of(self.next(index)));
        from + (to - from) * part
    }

    pub fn bend(&self, place: f32) -> f32 {
        self.between(place, |index| self.nodes[index].bend)
    }

    pub fn height(&self, place: f32) -> f32 {
        self.between(place, |index| self.nodes[index].height)
    }

    /// How much the road rises in a metre.
    pub fn slope(&self, place: f32) -> f32 {
        (self.height(place + 2.0) - self.height(place - 2.0)) / 4.0
    }

    /// Where a car stands at the start: of a stage, and of a circuit for a place on the grid, from 0 on.
    pub fn start(&self, grid: usize) -> f32 {
        if self.is_ring {
            -7.0 - 8.0 * grid as f32
        } else {
            RUN_UP
        }
    }

    /// Where the line of the finish is: the end of a lap, or of a stage.
    pub fn finish(&self) -> f32 {
        if self.is_ring {
            self.length
        } else {
            self.length - RUN_OFF
        }
    }

    /// The next corner that a car at this place hasn't left yet, and the metres to its start, which are below 0 in it.
    pub fn corner_ahead(&self, place: f32) -> Option<(Corner, f32)> {
        let here = if self.is_ring { place.rem_euclid(self.length) } else { place };
        if let Some(corner) = self.corners.iter().find(|corner| corner.end > here) {
            return Some((*corner, corner.start - here));
        }
        let first = self.corners.first().filter(|_| self.is_ring)?;
        Some((*first, first.start + self.length - here))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_circuit_is_closed_and_each_stage_goes_from_one_place_to_another() {
        for layout in CIRCUITS.iter().chain(&STAGES) {
            let track = Track::new(layout);
            let turned: f32 = track.nodes.iter().map(|node| node.bend * track.gap).sum();
            assert!((1900.0..4700.0).contains(&track.length), "{} is {} m long", layout.name, track.length);
            assert!(track.corners.len() >= 10, "{} has {} corners", layout.name, track.corners.len());
            let (first, last) = (track.nodes[0], track.nodes[track.nodes.len() - 1]);
            let away = (first.map.0 - last.map.0).hypot(first.map.1 - last.map.1);
            if track.is_ring {
                assert!((turned.abs() - TAU).abs() < 0.05, "{} turns by {turned}", layout.name);
                assert!(away < 0.02, "{} isn't closed", layout.name);
                assert!((first.height - last.height).abs() < 1.0);
            } else {
                assert!(away > 0.3, "{} comes back to its start", layout.name);
            }
            // No two nodes jump, in the height, on the map or in the bend.
            for (index, node) in track.nodes.iter().enumerate() {
                let next = track.nodes[track.next(index)];
                assert!((next.height - node.height).abs() < 1.2, "{} has a step at {index}", layout.name);
                assert!(node.bend.abs() < 1.0 / 7.5, "{} is too tight at {index}", layout.name);
            }
        }
    }

    #[test]
    fn only_the_figure_8_crosses_itself_and_it_has_room_for_a_bridge() {
        for layout in CIRCUITS.iter().chain(&STAGES) {
            let track = Track::new(layout);
            assert_eq!(track.bridge.is_some(), layout.key == "figure-8", "{}", layout.name);
        }
    }

    #[test]
    fn the_roads_are_narrow() {
        // A car is two metres wide, and the old road had room for eight of them.
        for (layout, most) in
            CIRCUITS.iter().map(|layout| (layout, 6.0)).chain(STAGES.iter().map(|layout| (layout, 3.6)))
        {
            assert!(layout.half <= most, "{}", layout.name);
        }
    }

    #[test]
    fn every_name_and_key_is_there_once_and_fits() {
        let all: Vec<&Layout> = CIRCUITS.iter().chain(&STAGES).collect();
        for (index, layout) in all.iter().enumerate() {
            assert!(layout.name.len() <= 10 && layout.about.len() <= 38, "{}", layout.name);
            assert!(all[..index].iter().all(|other| other.key != layout.key && other.name != layout.name));
        }
    }

    #[test]
    fn the_sign_shows_the_corner_that_comes() {
        for layout in CIRCUITS.iter().chain(&STAGES) {
            let track = Track::new(layout);
            for (index, corner) in track.corners.iter().enumerate() {
                let (found, metres) = track.corner_ahead(corner.start - 1.0).unwrap();
                let is_same = found.start == corner.start;
                // Another corner may still go on there.
                assert!(is_same || index > 0 && found.start < corner.start, "{} {index}", layout.name);
                assert!(metres <= 1.5 && (1..=6).contains(&found.grade));
            }
            let after = track.corners[track.corners.len() - 1].end + 1.0;
            assert_eq!(track.corner_ahead(after).is_some(), track.is_ring);
        }
    }
}
