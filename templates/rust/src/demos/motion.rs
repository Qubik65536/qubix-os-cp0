//! Motion: a ball you push around, with live physics numbers. It animates with ticks.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Hint, Key, Nav, Rect, Space, Ui};

pub static INFO: Info = Info {
    name: "Motion",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["tickInterval", "tick", "ui.paint"],
    terms: &["animation", "physics"],
    use_case: "Animation with ticks. The app sleeps when nothing moves.",
    keys: "F/X/Z/C push the ball. Space pauses, Enter stops it.",
    result: "It slows down and stops asking for ticks. Paused, it asks for none.",
};

const SIZE: i32 = 10;
/// Where the ball moves, in screen pixels: the top of the content box, the full width.
const AREA: Rect = Rect::new(4, 22, 312, 106);
const PUSH: f32 = 60.0; // pixels per second, per key press
const FRICTION: f32 = 1.5; // the share of speed lost per second

pub struct Motion {
    x: f32,
    y: f32,
    speed_x: f32,
    speed_y: f32,
    paused: bool,
}

impl Default for Motion {
    fn default() -> Self {
        Motion { x: 150.0, y: 70.0, speed_x: 0.0, speed_y: 0.0, paused: false }
    }
}

impl Motion {
    fn moving(&self) -> bool {
        self.speed_x.abs() + self.speed_y.abs() > 1.0
    }
}

impl Demo for Motion {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::SPACE) {
            self.paused = !self.paused;
        }
        if key.is(key::ENTER) {
            self.speed_x = 0.0;
            self.speed_y = 0.0;
        }
        match nav(key) {
            Some(Nav::Left) => self.speed_x -= PUSH,
            Some(Nav::Right) => self.speed_x += PUSH,
            Some(Nav::Up) => self.speed_y -= PUSH,
            Some(Nav::Down) => self.speed_y += PUSH,
            _ => {}
        }
        Reply::Stay
    }

    /// 50 ticks a second while the ball moves; none while it rests or is paused.
    fn tick_interval(&self) -> Option<u32> {
        (!self.paused && self.moving()).then_some(20)
    }

    /// Moves the ball, bounces it off the walls and slows it down.
    fn tick(&mut self, elapsed_ms: u32) {
        let seconds = elapsed_ms.min(100) as f32 / 1000.0;
        self.x += self.speed_x * seconds;
        self.y += self.speed_y * seconds;
        let (left, top) = (AREA.x as f32, AREA.y as f32);
        let right = (AREA.x + AREA.w - SIZE) as f32;
        let bottom = (AREA.y + AREA.h - SIZE) as f32;
        if self.x < left || self.x > right {
            self.speed_x = -self.speed_x;
        }
        if self.y < top || self.y > bottom {
            self.speed_y = -self.speed_y;
        }
        self.x = self.x.clamp(left, right);
        self.y = self.y.clamp(top, bottom);
        let keep = (1.0 - FRICTION * seconds).max(0.0);
        self.speed_x *= keep;
        self.speed_y *= keep;
        if !self.moving() {
            self.speed_x = 0.0;
            self.speed_y = 0.0;
        }
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "fxzc", action: "push" },
            Hint { key: "spc", action: "pause" },
            Hint { key: "ent", action: "stop" },
        ]);
        let speed = (self.speed_x * self.speed_x + self.speed_y * self.speed_y).sqrt();
        let ball = Rect::new(self.x as i32, self.y as i32, SIZE, SIZE);
        let paused = if self.paused { "  paused" } else { "" };
        // The area is the top of the content box, so the ball's numbers are screen pixels.
        ui.add([
            ui.paint(move |canvas, rect, theme| {
                canvas.stroke(rect, 1, theme.main);
                canvas.fill(ball, theme.highlight);
            })
            .height(AREA.h),
            ui.textf(format_args!("x {:>3}  y {:>3}  {:>3} px/s{paused}", self.x as u32, self.y as u32, speed as u32))
                .padding_x(Space::Small),
        ]);
    }
}
