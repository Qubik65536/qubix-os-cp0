//! The temporary files of a test: one folder, which goes when the test ends, also when it fails.

use std::cell::RefCell;
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::thread;
use std::time::{Duration, Instant};

/// Longer than an app may take to end. See GRACE in app_process.rs.
const LONGEST_END: Duration = Duration::from_secs(3);

#[derive(Default)]
struct Own {
    folder: Option<PathBuf>,
    /// Become true when an app of the test has ended.
    ends: Vec<Arc<AtomicBool>>,
}

impl Drop for Own {
    /// A thread waits for each app that ends, and removes its files. The test program waits for no such thread, but it does
    /// for that of the test, which this is. On Windows no thread of the program can start or end while this runs, so waiting
    /// here would hold up every other test. There an app has ended when it is dropped, and this finds nothing to wait for.
    fn drop(&mut self) {
        let start = Instant::now();
        while start.elapsed() < LONGEST_END && !self.ends.iter().all(|has_ended| has_ended.load(Ordering::SeqCst)) {
            thread::sleep(Duration::from_millis(5));
        }
        if let Some(folder) = &self.folder {
            let _ = fs::remove_dir_all(folder);
        }
    }
}

thread_local! {
    /// Each test runs in a thread of its own.
    static OWN: RefCell<Own> = RefCell::default();
}

/// The folder of this test.
pub fn root() -> PathBuf {
    static COUNT: AtomicUsize = AtomicUsize::new(0);
    OWN.with_borrow_mut(|own| {
        let new = || {
            let number = COUNT.fetch_add(1, Ordering::Relaxed);
            let folder = std::env::temp_dir().join(format!("qubix-test-{}-{number}", std::process::id()));
            fs::create_dir_all(&folder).expect("a folder for the test");
            folder
        };
        own.folder.get_or_insert_with(new).clone()
    })
}

/// A folder of this name in that of the test.
pub fn folder(name: &str) -> PathBuf {
    let folder = root().join(name);
    fs::create_dir_all(&folder).expect("a folder for the test");
    folder
}

/// The folder of this test stays until this app has ended.
pub fn wait_for(has_ended: Arc<AtomicBool>) {
    OWN.with_borrow_mut(|own| own.ends.push(has_ended));
}
