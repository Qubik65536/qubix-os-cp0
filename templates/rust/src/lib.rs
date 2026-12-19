//! The app: the demo catalogue of the Qubix kit. Change it into your own app.
//!
//! The kit runs the program and calls the five qubix_app_ functions below.

mod catalogue;
mod control;
mod demo;
mod demos;
pub mod qubix;
mod ui;

use std::cell::RefCell;

use catalogue::Catalogue;
use qubix::{Canvas, Context, Key, RawCanvas};

thread_local! {
    static CATALOGUE: RefCell<Catalogue> = RefCell::new(Catalogue::new());
}

#[no_mangle]
pub extern "C" fn qubix_app_start() {}

#[no_mangle]
pub extern "C" fn qubix_app_handle_key(key: Key) -> bool {
    CATALOGUE.with_borrow_mut(|catalogue| catalogue.handle_key(&key))
}

/// # Safety
///
/// The kit passes a canvas and a context that stay valid for this call.
#[no_mangle]
pub unsafe extern "C" fn qubix_app_render(canvas: *mut RawCanvas, context: *const Context) {
    let context = unsafe { &*context };
    let mut canvas = Canvas::new(canvas);
    CATALOGUE.with_borrow(|catalogue| catalogue.render(&mut canvas, context));
}

#[no_mangle]
pub extern "C" fn qubix_app_tick_interval() -> i32 {
    CATALOGUE.with_borrow(|catalogue| catalogue.tick_interval().map_or(-1, |ms| ms as i32))
}

#[no_mangle]
pub extern "C" fn qubix_app_tick(elapsed_ms: u32) {
    CATALOGUE.with_borrow_mut(|catalogue| catalogue.tick(elapsed_ms));
}
