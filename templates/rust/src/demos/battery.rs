//! Battery: the charge and charging state, as the host reports them.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, Font, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Battery",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["Context.status"],
    terms: &["battery", "charging", "DeviceStatus"],
    use_case: "Show the real charge. The host sends battery and charging events.",
    keys: "Change the battery and charging in the emulator panel.",
    result: "The next frame shows the new level. At 20% or less the bar turns orange.",
};

/// The drawing of a battery: its body, the frame around the charge, and the terminal.
const BODY_WIDTH: i32 = 120;
const BODY_HEIGHT: i32 = 50;
const FRAME_WIDTH: i32 = 2;
const TERMINAL_WIDTH: i32 = 6;
const TERMINAL_HEIGHT: i32 = 20;
/// At this charge or less, the charge shows in the highlight colour.
const LOW: u8 = 20;

pub struct Battery;

impl Demo for Battery {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hint("Esc", "Back");
        let status = ui.status;
        // The charge sits a frame's width inside the frame. While the battery doesn't answer, `battery` is an old charge.
        let shown = if status.battery_unknown { 0 } else { status.battery };
        let charge = ui.box_().width_percent(shown).fill_height().background(if status.battery <= LOW {
            Role::Highlight
        } else {
            Role::Main
        });
        let body = ui
            .box_()
            .size(BODY_WIDTH, BODY_HEIGHT)
            .border(Role::Main)
            .border_width(FRAME_WIDTH)
            .padding(Space::Small)
            .child(charge);
        // The clock font has digits and the colon only, so the sign is in the system font.
        let number = if status.battery_unknown {
            ui.text("--%").color(Role::Name)
        } else {
            ui.row().alignment(Align::End).children([
                ui.textf(format_args!("{}", status.battery)).font(Font::Clock).color(Role::Name),
                ui.text("%").color(Role::Name),
            ])
        };
        // A full battery takes no current on the charger.
        let state = match (status.battery_unknown, status.charging, status.plugged) {
            (true, _, _) => "No Answer",
            (_, true, _) => "Charging",
            (_, _, true) => "Plugged In",
            _ => "On Battery",
        };
        ui.add(ui.column().padding(Space::Medium).gap(Space::Large).children([
            ui.row().alignment(Align::Center).children([
                body,
                ui.box_().size(TERMINAL_WIDTH, TERMINAL_HEIGHT).background(Role::Main),
                ui.row().padding_left(Space::Large).children([number]),
            ]),
            ui.text(state),
            ui.text("Change both in the emulator panel.").wrap(),
        ]));
    }
}
