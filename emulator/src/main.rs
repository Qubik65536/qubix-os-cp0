//! An emulator for the CardputerZero that runs Qubix OS apps.
//!
//!     cargo run                 runs the system; build it first with `zig build`
//!     cargo run -- path/to/app  runs another app
//!     cargo run -- --panel      starts with the side panel open

mod app_process;
mod emulator;
mod keyboard;

use std::path::PathBuf;

use gpui_kit::component::theme::{Theme, ThemeMode};
use gpui_kit::*;

use emulator::Emulator;

actions!(qubix_emulator, [Quit]);

fn open_window(path: PathBuf, panel: bool, cx: &mut App) {
    let options = WindowOptions {
        titlebar: None,
        window_background: WindowBackgroundAppearance::Transparent,
        is_resizable: false,
        app_owns_titlebar_drag: true,
        ..WindowOptions::default()
    };
    let opened = cx.open_window(options, move |window, cx| {
        window.set_window_title("Qubix emulator");
        let emulator = cx.new(|cx| Emulator::new(path, panel, window, cx));
        window.resize(emulator.read(cx).window_size());
        emulator
    });
    cx.spawn(async move |cx| {
        if let Err(error) = opened.await {
            eprintln!("can't open a window: {error:#}");
            cx.update(|cx| cx.quit());
        }
    })
    .detach();
}

fn main() {
    let (options, paths): (Vec<_>, Vec<_>) = std::env::args_os().skip(1).partition(|word| word == "--panel");
    let panel = !options.is_empty();
    let Some(path) = paths.into_iter().next().map(PathBuf::from).or_else(app_process::find_system) else {
        eprintln!("There is no app to run. Build the system with `zig build`, or give the path of an app.");
        std::process::exit(1);
    };
    gpui_kit::application().with_assets(gpui_kit::assets::Assets).run(move |cx| {
        gpui_kit::init(cx);
        Theme::change(ThemeMode::Dark, None, cx);
        Theme::update(cx, |theme| {
            theme.colors.button_primary = rgb(0x56728B).into();
            theme.colors.button_primary_hover = rgb(0x6787A3).into();
            theme.colors.button_primary_active = rgb(0x56728B).into();
            theme.colors.button_primary_foreground = rgb(0xFFFFFF).into();
        });
        cx.on_action(|_: &Quit, cx| cx.quit());
        let quit = if cfg!(target_os = "macos") { "cmd-q" } else { "ctrl-q" };
        cx.bind_keys([KeyBinding::new(quit, Quit, None)]);
        cx.on_window_closed(|cx, _| cx.quit()).detach();
        open_window(path, panel, cx);
        cx.activate(true);
    });
}
