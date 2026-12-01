//! #489: startup diagnosis. `panel show ok` proves a window exists, not that
//! WebView2 loaded `index.html` and mounted `App.svelte`. When the frontend
//! never calls `set_island_size`, say why in the log instead of leaving a beta
//! tester to guess at "not responding". A healthy startup writes no timer line.

use std::ffi::OsStr;
#[cfg(windows)]
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

/// How long after `panel show ok` to wait for the frontend's first size.
/// Fifteen seconds covers a cold WebView2 start on a slow Windows machine.
pub const FRONTEND_STARTUP_WAIT: Duration = Duration::from_secs(15);

/// Pure form of the watchdog. `Some(elapsed)` means the deadline passed while
/// the frontend was still silent; `None` means it mounted, or we have not
/// waited long enough. A clock that moved backwards is also `None`.
pub fn frontend_report_late(
    shown_at: Instant,
    now: Instant,
    reported: bool,
    wait: Duration,
) -> Option<Duration> {
    if reported {
        return None;
    }
    let elapsed = now.checked_duration_since(shown_at)?;
    (elapsed >= wait).then_some(elapsed)
}

/// Spawn one watchdog after a successful `panel show ok`. It sleeps once,
/// reads the same flag `set_island_size` sets, and writes three lines only when
/// the frontend missed the deadline. The healthy path changes no state at all.
// The caller is Windows-only (#489); keep the body type-checked on every host.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn watch_frontend(shown_at: Instant, reported: &'static AtomicBool) {
    let _ = std::thread::Builder::new()
        .name("morrow-startup-watch".to_owned())
        .spawn(move || {
            std::thread::sleep(FRONTEND_STARTUP_WAIT);
            if let Some(elapsed) = frontend_report_late(
                shown_at,
                Instant::now(),
                reported.load(Ordering::Acquire),
                FRONTEND_STARTUP_WAIT,
            ) {
                crate::logfile::err(&format!(
                    "morrow: startup state: no 'frontend reported island size' {:.1}s after 'panel show ok'",
                    elapsed.as_secs_f64()
                ));
                crate::logfile::err(
                    "morrow: likely cause: WebView2 did not mount App.svelte (runtime missing, or the page failed to load); the island stays at its initial 240x34 pill",
                );
                crate::logfile::err(
                    "morrow: see the WebView2 line above; capture Tauri/WebView2 errors with MORROW_SMOKE=1 and cmd /c \"morrow-app.exe >> morrow.log 2>&1\"",
                );
            }
        });
}

/// Highest Evergreen version among names such as `137.0.3296.68`. Folders like
/// `Deps` or `EBWebView` are not versions and are ignored. Pure so the parsing
/// is testable off Windows; `log_webview2_runtime` feeds it real directory names.
pub fn newest_version<'a>(names: impl IntoIterator<Item = &'a OsStr>) -> Option<&'a OsStr> {
    names
        .into_iter()
        .filter_map(|name| version_key(name).map(|key| (key, name)))
        .max_by_key(|(key, _)| *key)
        .map(|(_, name)| name)
}

fn version_key(name: &OsStr) -> Option<[u64; 4]> {
    let text = name.to_str()?;
    let mut key = [0u64; 4];
    let mut parts = text.split('.');
    for slot in &mut key {
        let part = parts.next()?;
        if part.is_empty() || !part.bytes().all(|byte| byte.is_ascii_digit()) {
            return None;
        }
        *slot = part.parse().ok()?;
    }
    parts.next().is_none().then_some(key)
}

/// One line at startup with the runtime the tester actually has, even when the
/// frontend mounts. No registry read or subprocess: the version folder under
/// `%ProgramFiles%\Microsoft\EdgeWebView\Application` is enough to answer
/// "is WebView2 present?". A no-op off Windows.
pub fn log_webview2_runtime() {
    #[cfg(not(windows))]
    return;

    #[cfg(windows)]
    {
        let mut names = Vec::new();
        for base in ["ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA"] {
            if let Some(root) = std::env::var_os(base) {
                let dir = PathBuf::from(root)
                    .join("Microsoft")
                    .join("EdgeWebView")
                    .join("Application");
                if let Ok(entries) = std::fs::read_dir(dir) {
                    names.extend(
                        entries
                            .flatten()
                            .filter_map(|entry| entry.file_name().into_string().ok()),
                    );
                }
            }
        }
        match newest_version(names.iter().map(OsStr::new)) {
            Some(version) => crate::logfile::log(&format!(
                "morrow: WebView2 runtime: {} (in the EdgeWebView Application folders)",
                version.to_string_lossy()
            )),
            None => crate::logfile::log(
                "morrow: WebView2 runtime: no version folder found; install the Evergreen Runtime",
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn after(start: Instant, secs: u64) -> Instant {
        start.checked_add(Duration::from_secs(secs)).unwrap()
    }

    #[test]
    fn a_healthy_mount_is_never_late() {
        let now = Instant::now();
        assert_eq!(
            frontend_report_late(now, after(now, 60), true, FRONTEND_STARTUP_WAIT),
            None
        );
    }

    #[test]
    fn before_the_deadline_is_not_late() {
        let now = Instant::now();
        assert_eq!(
            frontend_report_late(now, after(now, 14), false, FRONTEND_STARTUP_WAIT),
            None
        );
    }

    #[test]
    fn the_deadline_and_beyond_are_late() {
        let now = Instant::now();
        assert_eq!(
            frontend_report_late(now, after(now, 15), false, FRONTEND_STARTUP_WAIT),
            Some(FRONTEND_STARTUP_WAIT)
        );
        assert_eq!(
            frontend_report_late(now, after(now, 21), false, FRONTEND_STARTUP_WAIT),
            Some(Duration::from_secs(21))
        );
    }

    #[test]
    fn a_backwards_clock_is_not_late() {
        let now = Instant::now();
        assert_eq!(
            frontend_report_late(after(now, 5), now, false, FRONTEND_STARTUP_WAIT),
            None
        );
    }

    #[test]
    fn picks_the_highest_webview2_version_folder() {
        let names = [
            OsStr::new("137.0.3296.68"),
            OsStr::new("Deps"),
            OsStr::new("136.0.3240.92"),
            OsStr::new("EBWebView"),
        ];
        assert_eq!(
            newest_version(names).map(OsStr::to_str),
            Some(Some("137.0.3296.68"))
        );
    }

    #[test]
    fn a_non_version_folder_means_no_runtime_confirmed() {
        assert_eq!(newest_version([OsStr::new("Deps")]), None);
        assert_eq!(newest_version(Vec::<&OsStr>::new()), None);
        assert_eq!(
            newest_version([OsStr::new("137.0.3296.68.1"), OsStr::new("v137.0.3296.68")]),
            None
        );
    }
}
