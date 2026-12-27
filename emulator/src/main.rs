//! An emulator for the CardputerZero that runs Qubix OS apps.
//!
//!     cargo run                 runs the system; build it first with `zig build`
//!     cargo run -- path/to/app  runs another app
//!     cargo run -- --panel      starts with the side panel open
//!
//! The panel also offers the apps, see apps.rs.

mod app_process;
mod apps;
mod emulator;
mod keyboard;
mod palette;
mod panel;
#[cfg(unix)]
mod stock_input;
#[cfg(test)]
mod test_files;

use std::path::PathBuf;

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
        window.set_window_title("Qubix Emulator");
        let emulator = cx.new(|cx| Emulator::new(path, panel, window, cx));
        window.resize(emulator.read(cx).window_size());
        emulator
    });
    cx.spawn(async move |cx| {
        if let Err(error) = opened.await {
            eprintln!("The window can't open: {error:#}.");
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
        panel::load_fonts(cx);
        // Closing the window ends the app in it, and the emulator waits for that without a window.
        cx.on_action(|_: &Quit, cx| {
            for window in cx.windows() {
                let _ = window.update(cx, |_, window, _| window.remove_window());
            }
        });
        cx.on_app_quit(|_| {
            app_process::wait_for_ends();
            async {}
        })
        .detach();
        let quit = if cfg!(target_os = "macos") { "cmd-q" } else { "ctrl-q" };
        cx.bind_keys([KeyBinding::new(quit, Quit, None)]);
        cx.on_window_closed(|cx, _| cx.quit()).detach();
        open_window(path, panel, cx);
        cx.activate(true);
    });
}
