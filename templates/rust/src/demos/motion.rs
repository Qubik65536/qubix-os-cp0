//! Motion: a ball you push around, with live physics numbers. It animates with ticks.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Motion",
    category: Category::Runtime,
    file: "motion",
    terms: &["tick", "tick_interval", "animation", "physics"],
    use_case: "Animation with tick_interval and tick. The app sleeps when nothing moves.",
    keys: "F/X/Z/C push the ball. Space pauses, Enter stops it.",
    result: "It slows down and stops asking for ticks. Paused, it asks for none.",
};

const SIZE: i32 = 10;
const AREA: Rect = Rect::new(4, 22, 312, 106);
/// Pixels per second, per key press.
const PUSH: f32 = 60.0;
/// The share of speed lost per second.
const FRICTION: f32 = 1.5;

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
    fn info(&self) -> &'static Info {
        &INFO
    }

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
            (self.speed_x, self.speed_y) = (0.0, 0.0);
        }
        match ui::direction(key) {
            Some(Direction::Left) => self.speed_x -= PUSH,
            Some(Direction::Right) => self.speed_x += PUSH,
            Some(Direction::Up) => self.speed_y -= PUSH,
            Some(Direction::Down) => self.speed_y += PUSH,
            None => {}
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
        let (right, bottom) = ((AREA.x + AREA.w - SIZE) as f32, (AREA.y + AREA.h - SIZE) as f32);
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
            (self.speed_x, self.speed_y) = (0.0, 0.0);
        }
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.stroke(AREA, 1, theme.main);
        canvas.fill(Rect::new(self.x as i32, self.y as i32, SIZE, SIZE), theme.highlight);
        let speed = (self.speed_x * self.speed_x + self.speed_y * self.speed_y).sqrt();
        let line = format!(
            "x {:>3}  y {:>3}  {:>3} px/s{}",
            self.x as i32,
            self.y as i32,
            speed as i32,
            if self.paused { "  paused" } else { "" }
        );
        canvas.text(ui::LEFT, 136, &line, theme.text);
        canvas.title_bar("motion");
        let hints = [
            Hint { key: "fxzc", action: "push" },
            Hint { key: "spc", action: "pause" },
            Hint { key: "ent", action: "stop" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
