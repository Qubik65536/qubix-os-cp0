//! Parts of a screen that games share: key badges, gauges, cards and simple shapes. Every colour comes from the theme that
//! the game passes on.

use qubix::{cap_height, text_width, Canvas, Color, Font, Rect, Theme};

use crate::picture::Picture;

/// The room between the title bar and the hint bar.
pub const BODY: Rect = Rect::new(0, 19, 320, 134);

/// How wide a key badge is.
pub fn badge_width(key: &str) -> i32 {
    text_width(key) + 6
}

/// A key as the hint bar shows it. It returns where a text beside it begins.
pub fn badge(canvas: &mut Canvas, x: i32, y: i32, key: &str, theme: &Theme) -> i32 {
    let width = badge_width(key);
    canvas.fill(Rect::new(x, y, width, cap_height(Font::Mono) + 4), theme.main);
    canvas.text(x + 3, y + 2, key, theme.text_on_main);
    x + width + 4
}

pub fn text_in_middle(canvas: &mut Canvas, middle: i32, y: i32, text: &str, color: Color) {
    canvas.text(middle - text_width(text) / 2, y, text, color);
}

/// Text with a dark edge, for over a moving scene.
pub fn text_over(canvas: &mut Canvas, x: i32, y: i32, text: &str, color: Color, edge: Color) {
    for (right, down) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
        canvas.text(x + right, y + down, text, edge);
    }
    canvas.text(x, y, text, color);
}

/// A line around an area, one pixel wide.
pub fn frame(picture: &mut Picture, area: Rect, color: Color) {
    let Rect { x, y, w, h } = area;
    picture.fill(x, y, w, 1, color);
    picture.fill(x, y + h - 1, w, 1, color);
    picture.fill(x, y, 1, h, color);
    picture.fill(x + w - 1, y, 1, h, color);
}

/// Diagonal lines over an area, each `every` pixels. They mark what stands still or may not be used, without a colour.
pub fn hatch(picture: &mut Picture, area: Rect, every: i32, color: Color) {
    for y in area.y..area.y + area.h {
        for x in area.x..area.x + area.w {
            if (x + y).rem_euclid(every) == 0 {
                picture.set(x, y, color);
            }
        }
    }
}

/// A bar that is filled from the left by a part of 1.
pub fn gauge(picture: &mut Picture, area: Rect, part: f32, color: Color, theme: &Theme) {
    picture.fill(area.x, area.y, area.w, area.h, theme.wallpaper);
    picture.fill(area.x + 1, area.y + 1, area.w - 2, area.h - 2, theme.background);
    let room = area.w - 4;
    let filled = (part.clamp(0.0, 1.0) * room as f32).ceil() as i32;
    picture.fill(area.x + 2, area.y + 2, filled, area.h - 4, color);
}

/// A straight line of single pixels.
pub fn line(picture: &mut Picture, (x, y): (i32, i32), (to_x, to_y): (i32, i32), color: Color) {
    let steps = (to_x - x).abs().max((to_y - y).abs()).max(1);
    for step in 0..=steps {
        let at = |from: i32, to: i32| from + ((to - from) as f32 * step as f32 / steps as f32).round() as i32;
        picture.set(at(x, to_x), at(y, to_y), color);
    }
}

/// A filled circle.
pub fn disc(picture: &mut Picture, x: i32, y: i32, radius: i32, color: Color) {
    for down in -radius..=radius {
        for right in -radius..=radius {
            if right * right + down * down <= radius * radius + radius / 2 {
                picture.set(x + right, y + down, color);
            }
        }
    }
}

/// A drawing around a middle, turned to any angle. `paint` gets a place along its length and across it, both from the
/// middle, and says the colour there. At the angle 0 it points up, and a larger one turns it clockwise.
pub fn turned(
    picture: &mut Picture,
    (x, y): (f32, f32),
    (length, width): (f32, f32),
    angle: f32,
    paint: impl Fn(f32, f32) -> Option<Color>,
) {
    let (sin, cos) = angle.sin_cos();
    let reach = ((length + width) / 2.0).ceil() as i32 + 1;
    let (middle_x, middle_y) = (x.round() as i32, y.round() as i32);
    for down in -reach..=reach {
        for right in -reach..=reach {
            let (dx, dy) = ((middle_x + right) as f32 - x, (middle_y + down) as f32 - y);
            let (along, across) = (dx * sin - dy * cos, dx * cos + dy * sin);
            if along.abs() <= length / 2.0 && across.abs() <= width / 2.0 {
                if let Some(color) = paint(along, across) {
                    picture.set(middle_x + right, middle_y + down, color);
                }
            }
        }
    }
}

/// Darkens what is between the bars, for a card over it.
pub fn darken(picture: &mut Picture, theme: &Theme) {
    for y in BODY.y..BODY.y + BODY.h {
        for x in 0..BODY.w {
            picture.blend(x, y, theme.background, 110);
        }
    }
}

/// Darkens what is between the bars, and draws a card over it.
pub fn card(picture: &mut Picture, area: Rect, theme: &Theme) {
    darken(picture, theme);
    plate(picture, area, theme);
}

/// A tile with a line around it, and a dark edge that keeps it apart from what is behind it.
pub fn plate(picture: &mut Picture, area: Rect, theme: &Theme) {
    let Rect { x, y, w, h } = area;
    picture.fill(x - 2, y - 2, w + 4, h + 4, theme.background);
    picture.fill(x, y, w, h, theme.main);
    picture.fill(x + 1, y + 1, w - 2, h - 2, theme.tile);
}

#[cfg(test)]
mod tests {
    use super::{disc, frame, gauge, hatch, line, turned};
    use crate::picture::Picture;
    use crate::testing::themes;
    use qubix::{Color, Rect};

    const RED: Color = Color { r: 200, g: 0, b: 0 };

    fn count(picture: &Picture, color: Color) -> usize {
        (0..170).flat_map(|y| (0..320).map(move |x| (x, y))).filter(|(x, y)| picture.get(*x, *y) == Some(color)).count()
    }

    #[test]
    fn shapes_cover_what_they_say() {
        let mut picture = Picture::new();
        frame(&mut picture, Rect::new(10, 10, 5, 4), RED);
        assert_eq!(count(&picture, RED), 14);
        picture = Picture::new();
        hatch(&mut picture, Rect::new(0, 0, 8, 8), 4, RED);
        assert_eq!(count(&picture, RED), 16);
        picture = Picture::new();
        line(&mut picture, (0, 0), (9, 3), RED);
        assert_eq!((count(&picture, RED), picture.get(9, 3)), (10, Some(RED)));
        picture = Picture::new();
        disc(&mut picture, 50, 50, 1, RED);
        assert_eq!(count(&picture, RED), 5);
    }

    #[test]
    fn a_gauge_fills_from_the_left_and_stays_in_its_frame() {
        for theme in &themes() {
            for (part, filled) in [(-1.0, 0), (0.0, 0), (0.5, 8), (1.0, 16), (9.0, 16)] {
                let mut picture = Picture::new();
                gauge(&mut picture, Rect::new(4, 4, 20, 6), part, RED, theme);
                assert_eq!(count(&picture, RED), filled * 2);
            }
        }
    }

    #[test]
    fn a_turned_drawing_points_where_its_angle_says() {
        for (angle, x, y) in [(0.0, 0, -4), (1.0, 4, 0), (2.0, 0, 4), (3.0, -4, 0)] {
            let mut picture = Picture::new();
            let nose = |along: f32, _: f32| (along > 3.0).then_some(RED);
            turned(&mut picture, (40.0, 40.0), (9.0, 1.0), angle * std::f32::consts::FRAC_PI_2, nose);
            assert_eq!(picture.get(40 + x, 40 + y), Some(RED), "{angle}");
        }
    }
}
