//! Draws the machine: a core on each side, the queue between them, the table of processes, and the timeline of both cores.
//! Each kind of task has its own pattern as well as its own colour.

use arcade::ui::{badge, badge_width, frame, gauge, hatch, text_in_middle, text_over, BODY};
use arcade::{mix, put, Picture, Sprite};
use qubix::{Canvas, Color, Rect, Theme};

use crate::rules::{Clock, Core, Mark, Rules, BURST, COLUMNS, COMBO, CORES, FULL_COMBO, HOTTEST, SLOTS, SPIKE, WARM};
use crate::task::{Class, Task, PATIENCE};

/// The cores stand where their keys lie: C0 on the left, and C1 on the right.
const PANELS: [Rect; CORES] = [Rect::new(3, 21, 74, 48), Rect::new(243, 21, 74, 48)];
const QUEUE: Rect = Rect::new(81, 21, 158, 76);
const ROW: i32 = 12;
const ROWS: usize = 5;
const ROWS_Y: i32 = QUEUE.y + 15;
/// The gauges below the cores.
const GAUGES_Y: i32 = 72;
const TABLE_Y: i32 = 101;
/// The arrows for the tasks of a load spike, between the places of the table and the number of them.
const ARROWS_X: i32 = 260;
const ARROW: Sprite = Sprite::new(&["....#", "...##", "..#o#", ".#oo#", "#ooo#", ".#oo#", "..#o#", "...##", "....#"]);
const TIMELINE: Rect = Rect::new(23, 116, 2 * COLUMNS as i32, 14);
const TIMELINE_APART: i32 = 18;

fn ink(class: Class, theme: &Theme) -> Color {
    match class {
        Class::Rt => theme.highlight,
        Class::Io => theme.name,
        Class::Cpu => theme.icon,
    }
}

/// Fills an area as a kind of task: solid for RT, striped for IO, and dotted for CPU.
fn fill_as(picture: &mut Picture, class: Class, area: Rect, theme: &Theme) {
    let color = ink(class, theme);
    let quiet = mix(color, theme.background, 150);
    for y in area.y..area.y + area.h {
        for x in area.x..area.x + area.w {
            let is_light = match class {
                Class::Rt => true,
                Class::Io => y % 3 != 0,
                Class::Cpu => x % 4 != 0 || y % 4 != 0,
            };
            picture.set(x, y, if is_light { color } else { quiet });
        }
    }
}

/// The work that is left of a task, as a bar.
fn draw_burst(picture: &mut Picture, task: &Task, area: Rect, theme: &Theme) {
    picture.fill(area.x, area.y, area.w, area.h, theme.wallpaper);
    let width = (area.w as f32 * (task.left / 5.5).clamp(0.05, 1.0)) as i32;
    fill_as(picture, task.class, Rect::new(area.x, area.y, width, area.h), theme);
}

/// A task with a warm cache has a second line around it, and a core that has just finished one lights up.
fn draw_core(picture: &mut Picture, core: &Core, area: Rect, theme: &Theme) {
    let is_paid = core.task.is_none() && core.flash > 0.0;
    picture.fill(area.x, area.y, area.w, area.h, if is_paid { theme.wallpaper } else { theme.tile });
    let is_hung = core.task.is_some_and(|task| task.is_hung);
    if core.switch > 0.0 || is_hung {
        hatch(picture, Rect::new(area.x + 1, area.y + 16, area.w - 2, area.h - 17), 5, theme.wallpaper);
    }
    let edge = if is_hung || is_paid {
        theme.highlight
    } else if core.task.is_some() {
        theme.icon
    } else {
        theme.main
    };
    frame(picture, area, edge);
    if core.task.is_some_and(|task| task.is_hot && !task.is_hung) {
        frame(picture, Rect::new(area.x + 1, area.y + 1, area.w - 2, area.h - 2), theme.highlight);
    }
    if let Some(task) = core.task.filter(|_| core.switch <= 0.0) {
        draw_burst(picture, &task, Rect::new(area.x + 5, area.y + 35, area.w - 10, 7), theme);
    }
}

/// The first row that is shown, so that the chosen one is among them.
fn first_row(rules: &Rules) -> usize {
    rules.chosen().saturating_sub(ROWS - 2).min(rules.queue.len().saturating_sub(ROWS))
}

/// The row that is chosen: filled as the theme says, with a frame that stands out from it.
fn draw_chosen(picture: &mut Picture, area: Rect, theme: &Theme) {
    picture.fill(area.x, area.y, area.w, area.h, theme.selected_tile);
    frame(picture, area, if theme.selected_fill { theme.name } else { theme.main });
}

fn draw_queue(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    // The line under the policy fills up until the next step of the combo.
    let steps = if rules.combo >= FULL_COMBO { COMBO } else { rules.combo % COMBO };
    picture.fill(QUEUE.x, ROWS_Y - 2, QUEUE.w, 1, theme.main);
    picture.fill(QUEUE.x, ROWS_Y - 3, QUEUE.w * steps as i32 / COMBO as i32, 2, theme.highlight);
    let first = first_row(rules);
    for (index, task) in rules.queue.iter().enumerate().skip(first).take(ROWS) {
        let y = ROWS_Y + (index - first) as i32 * ROW;
        if index == rules.chosen() {
            // The frame begins in the gap above the row, so that it doesn't touch the letters.
            draw_chosen(picture, Rect::new(QUEUE.x, y - 1, QUEUE.w - 5, ROW + 1), theme);
            // A dark edge keeps the bar apart from the row, whatever colour the row has.
            picture.fill(QUEUE.x + 59, y + 1, 46, 7, theme.background);
        }
        draw_burst(picture, task, Rect::new(QUEUE.x + 60, y + 2, 44, 5), theme);
        if task.is_urgent() && rules.is_blinking() {
            picture.fill(QUEUE.x - 3, y, 3, ROW - 1, theme.highlight);
        }
        // How long it waits already. The line is full when it starves.
        let width = (44.0 * (task.age / PATIENCE).min(1.0)) as i32;
        let is_old = task.age > PATIENCE * 0.65;
        picture.fill(QUEUE.x + 60, y + 9, 44, 1, theme.wallpaper);
        picture.fill(QUEUE.x + 60, y + 8, width, 2, if is_old { theme.highlight } else { theme.text });
        if task.is_hung {
            hatch(picture, Rect::new(QUEUE.x + 60, y + 1, 44, ROW - 2), 4, theme.name);
        }
    }
    if rules.queue.len() > ROWS {
        // The scroll bar.
        let (height, count) = (ROW * ROWS as i32, rules.queue.len() as i32);
        let x = QUEUE.x + QUEUE.w - 3;
        picture.fill(x, ROWS_Y, 3, height, theme.wallpaper);
        picture.fill(x, ROWS_Y + height * first as i32 / count, 3, height * ROWS as i32 / count, theme.icon);
    }
}

/// The place of a task that isn't done. One that runs has a hole, so nobody needs the colour.
fn draw_slot(picture: &mut Picture, (x, y): (i32, i32), is_running: bool, theme: &Theme) {
    picture.fill(x, y, 9, 9, if is_running { theme.icon } else { theme.main });
    if is_running {
        picture.fill(x + 3, y + 3, 3, 3, theme.background);
    }
}

/// The tasks that wait for a device, and the table with a place for every task.
fn draw_table(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    for (index, waiting) in rules.waiting.iter().enumerate().take(5) {
        // It empties like an hourglass until the task comes back.
        let (x, height) = (32 + index as i32 * 11, (waiting.left / 3.6 * 7.0).ceil() as i32);
        frame(picture, Rect::new(x, TABLE_Y, 9, 9), theme.icon);
        picture.fill(x + 1, TABLE_Y + 8 - height.min(7), 7, height.min(7), theme.name);
    }
    let running = rules.cores.iter().filter(|core| core.task.is_some()).count();
    let used = rules.used();
    for slot in 0..SLOTS {
        let (x, y) = (126 + slot as i32 * 11, TABLE_Y);
        let is_zombie = slot < rules.zombies.len();
        if slot >= used {
            frame(picture, Rect::new(x, y, 9, 9), theme.wallpaper);
        } else if is_zombie {
            frame(picture, Rect::new(x, y, 9, 9), theme.highlight);
            for step in 2..7 {
                picture.set(x + step, y + step, theme.highlight);
                picture.set(x + 8 - step, y + step, theme.highlight);
            }
        } else {
            draw_slot(picture, (x, y), slot < rules.zombies.len() + running, theme);
        }
    }
    if rules.is_spike_ahead() {
        // An arrow for each task that will come. They need no free place, as they matter most when there is none. Only their
        // inside blinks, so they are always there.
        for index in 0..SPIKE as i32 {
            picture.sprite(&ARROW, ARROWS_X + 7 * index, TABLE_Y, 0, |mark| {
                (mark == b'#' || rules.is_blinking()).then_some(theme.highlight)
            });
        }
    }
}

fn draw_timeline(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    let Rect { x: left, y: top, w, h } = TIMELINE;
    for core in 0..CORES {
        let y = top + core as i32 * TIMELINE_APART;
        picture.fill(left, y, w, h, theme.tile);
        picture.fill(left, y + h, w, 1, theme.wallpaper);
        for steps in 0..rules.timeline.len() {
            let Some(marks) = rules.timeline.back(steps) else { break };
            let x = left + w - 2 - 2 * steps as i32;
            match marks[core] {
                Mark::Idle => {}
                Mark::Work(class) => fill_as(picture, class, Rect::new(x, y + 1, 2, h - 1), theme),
                Mark::Hot(class) => {
                    // A light line runs above the work with a warm cache.
                    picture.fill(x, y, 2, 2, theme.name);
                    fill_as(picture, class, Rect::new(x, y + 4, 2, h - 4), theme);
                }
                Mark::Switch => {
                    // Hatching that moves along with its column.
                    for (across, down) in (0..2).flat_map(|across| (0..h).map(move |down| (across, down))) {
                        let is_light = (2 * steps as i32 - across + down) % 4 == 0;
                        picture.set(x + across, y + down, if is_light { theme.name } else { theme.background });
                    }
                }
                Mark::Hung => picture.fill(x, y + h / 2 - 1, 2, 3, theme.highlight),
            }
        }
    }
}

pub fn draw(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    for (core, area) in rules.cores.iter().zip(PANELS) {
        draw_core(picture, core, area, theme);
    }
    draw_queue(picture, rules, theme);
    let is_low = rules.sla < 35.0;
    let sla = Rect::new(PANELS[0].x, GAUGES_Y + 14, 74, 9);
    gauge(picture, sla, rules.sla / 100.0, if is_low { theme.highlight } else { theme.icon }, theme);
    let heat = Rect::new(PANELS[1].x + 36, GAUGES_Y + 14, 38, 9);
    // The deadlines on the way to a clean burst.
    for met in 0..BURST {
        let square = Rect::new(PANELS[0].x + 25 + met as i32 * 5, GAUGES_Y + 3, 4, 4);
        frame(picture, square, theme.icon);
        if met < rules.met_shown() {
            picture.fill(square.x, square.y, square.w, square.h, theme.highlight);
        }
    }
    let is_hot = rules.is_throttled || (rules.heat > WARM && rules.is_blinking());
    gauge(picture, heat, rules.heat / HOTTEST, if is_hot { theme.highlight } else { theme.icon }, theme);
    if is_hot && !rules.is_throttled {
        // The two colours are close to each other in some themes, so the frame blinks too.
        frame(picture, heat, theme.name);
    }
    if rules.is_throttled {
        hatch(picture, Rect::new(heat.x + 1, heat.y + 1, heat.w - 2, heat.h - 2), 4, theme.background);
    }
    draw_table(picture, rules, theme);
    draw_timeline(picture, rules, theme);
}

fn write_core(canvas: &mut Canvas, rules: &Rules, index: usize, theme: &Theme, text: &mut String) {
    let core = &rules.cores[index];
    let area = PANELS[index];
    let (name, key) = [("C0", "Z"), ("C1", "C")][index];
    // The key stands on the outer side, as on the keyboard.
    let key_x = [area.x + 3, area.x + area.w - 3 - badge_width(key)][index];
    let name_x = [area.x + 22, area.x + area.w - 38][index];
    canvas.text(name_x, area.y + 5, name, theme.name);
    badge(canvas, key_x, area.y + 3, key, theme);
    let middle = area.x + area.w / 2;
    let Some(task) = core.task else {
        if core.flash > 0.0 {
            text_in_middle(canvas, middle, area.y + 25, put(text, format_args!("+{}", core.paid)), theme.highlight);
            return;
        }
        let word = if core.switch > 0.0 { "CTX" } else { "Idle" };
        text_in_middle(canvas, middle, area.y + 25, word, theme.text);
        return;
    };
    // It blinks when only a faster clock can still meet it.
    if let Some(deadline) = task.deadline.filter(|_| !rules.is_too_slow(index) || rules.is_blinking()) {
        let x = [area.x + area.w - 28, area.x + 4][index];
        canvas.text(x, area.y + 5, put(text, format_args!("{:.0}s", deadline.ceil())), theme.highlight);
    }
    let words = put(text, format_args!("{} {}", task.class.name(), task.pid));
    text_in_middle(canvas, middle, area.y + 20, words, theme.name);
    if core.switch > 0.0 {
        text_over(canvas, middle - 12, area.y + 33, "CTX", theme.name, theme.tile);
    } else if task.is_hung {
        text_over(canvas, middle - 16, area.y + 33, "Hung", theme.highlight, theme.tile);
    }
}

fn write_queue(canvas: &mut Canvas, rules: &Rules, theme: &Theme, text: &mut String) {
    let after = badge(canvas, QUEUE.x, QUEUE.y, "L", theme);
    canvas.text(after, QUEUE.y + 2, rules.policy.name(), theme.name);
    let color = if rules.multiplier() > 1 { theme.highlight } else { theme.text };
    canvas.text(QUEUE.x + 72, QUEUE.y + 2, put(text, format_args!("x{}", rules.multiplier())), color);
    let right = QUEUE.x + QUEUE.w;
    canvas.text_right(right, QUEUE.y + 2, put(text, format_args!("Wave {}", rules.wave.min(99))), theme.text);
    if rules.queue.is_empty() {
        text_in_middle(canvas, QUEUE.x + QUEUE.w / 2, ROWS_Y + 24, "No Task Waits", theme.disabled);
    }
    let first = first_row(rules);
    for (index, task) in rules.queue.iter().enumerate().skip(first).take(ROWS) {
        let y = ROWS_Y + (index - first) as i32 * ROW;
        let is_chosen = index == rules.chosen();
        let color = match (is_chosen, theme.selected_fill) {
            (true, true) => theme.text_on_main,
            (true, false) => theme.name,
            (false, _) => theme.text,
        };
        canvas.text(QUEUE.x + 2, y, task.class.name(), color);
        canvas.text(QUEUE.x + 30, y, put(text, format_args!("{}", task.pid)), color);
        if let Some(left) = task.countdown() {
            let words = put(text, format_args!("{:.0}s", left.ceil()));
            canvas.text_right(QUEUE.x + 132, y, words, if is_chosen { color } else { theme.highlight });
        }
        if let Some(core) = task.warm {
            canvas.text(QUEUE.x + 135, y, ["C0", "C1"][core], color);
        }
    }
}

pub fn write(canvas: &mut Canvas, rules: &Rules, message: Option<&str>, theme: &Theme, text: &mut String) {
    for index in 0..CORES {
        write_core(canvas, rules, index, theme, text);
    }
    write_queue(canvas, rules, theme, text);
    let [left, right] = [PANELS[0].x, PANELS[1].x];
    canvas.text(left, GAUGES_Y, "SLA", theme.text);
    canvas.text_right(left + 74, GAUGES_Y, put(text, format_args!("{:.0}%", rules.sla.ceil())), theme.name);
    let after = badge(canvas, right, GAUGES_Y - 2, "K", theme);
    // The number has the place of the word when the clock is slow.
    if rules.clock != Clock::Cool {
        canvas.text(after, GAUGES_Y, "Cool", theme.text);
    }
    let color = if rules.clock == Clock::Normal { theme.name } else { theme.highlight };
    canvas.text_right(right + 74, GAUGES_Y, rules.clock.name(), color);
    canvas.text(right, GAUGES_Y + 13, "Heat", theme.text);
    canvas.text(3, TABLE_Y - 1, "I/O", theme.text);
    canvas.text(97, TABLE_Y - 1, "PID", theme.text);
    let used = put(text, format_args!("{}/{SLOTS}", rules.used()));
    canvas.text_right(317, TABLE_Y - 1, used, if rules.used() + 2 > SLOTS { theme.highlight } else { theme.text });
    for (index, name) in ["C0", "C1"].into_iter().enumerate() {
        canvas.text(3, TIMELINE.y + 2 + index as i32 * TIMELINE_APART, name, theme.text);
    }
    if let Some(message) = message {
        // On a plate of its own, as nobody could read it over a busy timeline.
        let (width, y) = (qubix::text_width(message), TIMELINE.y + 10);
        let x = BODY.x + (BODY.w - width) / 2;
        canvas.fill(Rect::new(x - 7, y - 4, width + 14, 17), theme.main);
        canvas.fill(Rect::new(x - 6, y - 3, width + 12, 15), theme.background);
        canvas.text(x, y, message, theme.name);
    }
}

/// A chip with two cores and some of their timeline, for the menu.
pub fn draw_sample(picture: &mut Picture, area: Rect, theme: &Theme) {
    for (index, y) in [area.y + 2, area.y + 30].into_iter().enumerate() {
        frame(picture, Rect::new(area.x, y, 24, 22), theme.main);
        picture.fill(area.x + 5, y + 5, 14, 12, [theme.highlight, theme.icon][index]);
        for pin in 0..4 {
            picture.fill(area.x + 24, y + 3 + 5 * pin, 3, 1, theme.main);
        }
        let mut x = area.x + 32;
        let parts = [
            [(Class::Rt, 20), (Class::Cpu, 34), (Class::Io, 10)],
            [(Class::Cpu, 26), (Class::Io, 12), (Class::Rt, 26)],
        ];
        for (class, width) in parts[index] {
            fill_as(picture, class, Rect::new(x, y + 4, width, 14), theme);
            x += width + 4;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{draw, draw_chosen, draw_slot, draw_table, fill_as, first_row};
    use super::{ARROW, ARROWS_X, GAUGES_Y, PANELS, ROWS, TABLE_Y};
    use crate::rules::{Rules, SLOTS, WARM, WAVE};
    use crate::task::{Class, Task};
    use arcade::testing::themes;
    use arcade::Picture;
    use qubix::Rect;

    #[test]
    fn the_kinds_of_tasks_have_patterns_of_their_own() {
        for theme in &themes() {
            let patterns = [Class::Rt, Class::Io, Class::Cpu].map(|class| {
                let mut picture = Picture::new();
                fill_as(&mut picture, class, Rect::new(0, 0, 12, 12), theme);
                let first = picture.get(1, 1);
                (0..144).map(|at| picture.get(at % 12, at / 12) == first).collect::<Vec<bool>>()
            });
            assert!(patterns[0] != patterns[1] && patterns[1] != patterns[2] && patterns[0] != patterns[2]);
        }
    }

    #[test]
    fn a_task_that_runs_has_another_shape_in_the_table() {
        for theme in &themes() {
            let holes = [true, false].map(|is_running| {
                let mut picture = Picture::new();
                draw_slot(&mut picture, (0, 0), is_running, theme);
                (0..81).filter(|at| picture.get(at % 9, at / 9) == Some(theme.background)).count()
            });
            assert_eq!(holes, [9, 0]);
        }
    }

    #[test]
    fn the_chosen_row_stands_out_from_the_bars_on_it() {
        for theme in &themes() {
            let mut picture = Picture::new();
            draw_chosen(&mut picture, Rect::new(0, 0, 20, 12), theme);
            let (edge, middle) = (picture.get(0, 0), picture.get(9, 5));
            assert!(edge != middle && middle == Some(theme.selected_tile));
            assert!([theme.icon, theme.name, theme.highlight].iter().all(|bar| Some(*bar) != middle));
        }
    }

    #[test]
    fn both_arrows_of_a_load_spike_are_there_all_the_time_also_with_a_full_table() {
        for theme in &themes() {
            for tasks in [1, SLOTS] {
                let mut rules = Rules::new(1, 2);
                rules.queue.clear();
                (0..tasks as u32).for_each(|pid| _ = rules.queue.push(Task { pid, ..Task::default() }));
                let lit = |rules: &Rules| {
                    let mut picture = Picture::new();
                    draw_table(&mut picture, rules, theme);
                    let width = ARROW.width();
                    [ARROWS_X, ARROWS_X + 7].map(|left| {
                        let places = (0..width * ARROW.height()).map(|at| (left + at % width, TABLE_Y + at / width));
                        places.filter(|(x, y)| picture.get(*x, *y) == Some(theme.highlight)).count()
                    })
                };
                assert_eq!(lit(&rules), [0, 0]);
                rules.set_time(WAVE - 4.9);
                let mut seen = Vec::new();
                for step in 0..48 {
                    rules.set_time(WAVE - 4.9 + step as f32 * 0.1);
                    let arrows = lit(&rules);
                    assert!(arrows[0] == arrows[1] && arrows[0] >= 16, "{arrows:?}");
                    seen.push(arrows[0]);
                }
                assert!(seen.iter().any(|count| *count != seen[0]), "nothing blinks");
            }
        }
    }

    #[test]
    fn heat_that_rises_changes_more_than_its_colour() {
        for theme in &themes() {
            let edge = |heat: f32, time: f32| {
                let mut rules = Rules::new(1, 1);
                rules.heat = heat;
                rules.set_time(time);
                let mut picture = Picture::new();
                draw(&mut picture, &rules, theme);
                picture.get(PANELS[1].x + 36, GAUGES_Y + 14)
            };
            assert_eq!([edge(WARM - 1.0, 0.1), edge(WARM + 1.0, 0.3)], [Some(theme.wallpaper); 2]);
            assert_eq!(edge(WARM + 1.0, 0.1), Some(theme.name));
        }
    }

    #[test]
    fn the_chosen_row_is_always_shown() {
        let mut rules = Rules::new(1, 1);
        rules.queue.clear();
        for pid in 1..=9 {
            rules.queue.push(Task { pid, turn: pid, ..Task::default() });
        }
        rules.choose(-9);
        for _ in 0..12 {
            let first = first_row(&rules);
            assert!((first..first + ROWS).contains(&rules.chosen()) && first + ROWS <= 9);
            rules.choose(1);
        }
        assert_eq!(first_row(&rules), 4);
    }
}
