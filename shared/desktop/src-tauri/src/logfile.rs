//! Beta log file (#486). A Tauri app started from Explorer has nowhere to show
//! stdout, so the few startup lines this shell prints also go to one file the
//! tester can attach to a report. Nothing here touches the network or secrets.

use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::PathBuf;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

static FILE: Mutex<()> = Mutex::new(());

/// `%LOCALAPPDATA%\Morrow\morrow.log` on Windows, the temp dir elsewhere.
fn path() -> PathBuf {
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        PathBuf::from(local).join("Morrow").join("morrow.log")
    } else {
        std::env::temp_dir().join("morrow.log")
    }
}

fn stamp() -> String {
    let seconds = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as f64;
    morrow_core::time::format_iso8601(morrow_core::reduce::Timestamp(seconds))
}

fn write(message: &str, to_stdout: bool) {
    let line = format!("{} {}\n", stamp(), message);
    if let Ok(_guard) = FILE.lock() {
        let path = path();
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path) {
            let _ = file.write_all(line.as_bytes());
        }
    }
    if to_stdout {
        println!("{message}");
    } else {
        eprintln!("{message}");
    }
}

/// A normal startup line: to the file and stdout.
pub fn log(message: &str) {
    write(message, true);
}

/// A failure line: to the file and stderr.
pub fn err(message: &str) {
    write(message, false);
}
