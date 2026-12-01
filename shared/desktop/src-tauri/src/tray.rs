//! The tray icon (#101, L-006): a menu that reaches the island when the island
//! itself is out of the way.
//!
//! On Linux this is a StatusNotifierItem through AppIndicator, which the desktop
//! has to provide. When it is not there the tray is simply absent — the panel
//! keeps working, and Settings says why (`capability::Feature::Tray`).

use std::sync::OnceLock;

use morrow_platform::capability::Capability;
use tauri::image::Image;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{App, Manager};

use crate::island;
use crate::settings_window;

/// What actually happened, for the Capability table: the probe cannot know
/// whether the status notifier registered, only whether the library is there.
static OUTCOME: OnceLock<Capability> = OnceLock::new();

pub fn outcome() -> Option<Capability> {
    OUTCOME.get().cloned()
}

/// Build the tray. A failure is recorded, not fatal: the island is the app.
pub fn create(app: &App) {
    let result = build(app);
    let _ = OUTCOME.set(match &result {
        Ok(()) => Capability::Supported,
        Err(error) => Capability::Degraded(format!("no tray icon: {error}")),
    });
    if let Err(error) = result {
        eprintln!("morrow-app: tray unavailable ({error}); the island still works");
    }
}

fn build(app: &App) -> tauri::Result<()> {
    let toggle = MenuItem::with_id(app, "toggle", "Show or hide the island", true, None::<&str>)?;
    let settings = MenuItem::with_id(app, "settings", "Settings…", true, None::<&str>)?;
    let reset = MenuItem::with_id(
        app,
        "reset-position",
        "Reset island position",
        true,
        None::<&str>,
    )?;
    let quit = MenuItem::with_id(app, "quit", "Quit Morrow", true, None::<&str>)?;
    let menu = Menu::with_items(app, &[&toggle, &settings, &reset, &quit])?;

    let initial_theme = app
        .try_state::<crate::HooksSite>()
        .and_then(|site| morrow_platform::settings::load(&site.paths.codeisland_dir).ok())
        .and_then(|doc| doc.get("theme").and_then(|v| v.as_str()).map(str::to_owned))
        .unwrap_or_else(|| "pixel".to_string());

    TrayIconBuilder::with_id("morrow")
        .icon(icon_for_theme(&initial_theme))
        .tooltip("Morrow")
        .menu(&menu)
        .show_menu_on_left_click(true)
        .on_menu_event(|app, event| match event.id.as_ref() {
            "toggle" => toggle_island(app),
            "settings" => {
                if let Err(error) = settings_window::open_settings(app.clone()) {
                    eprintln!("morrow-app: cannot open Settings ({error})");
                }
            }
            "reset-position" => reset_position(app),
            "quit" => app.exit(0),
            _ => {}
        })
        .build(app)?;
    Ok(())
}

/// Update the tray and Settings window icons when the user flips `theme` (#485).
pub fn sync_theme_icon(app: &tauri::AppHandle, theme: &str) {
    let icon = icon_for_theme(theme);
    if let Some(tray) = app.tray_by_id("morrow") {
        let _ = tray.set_icon(Some(icon.clone()));
    }
    if let Some(window) = app.get_webview_window("settings") {
        let _ = window.set_icon(icon);
    }
}

pub fn icon_for_theme(theme: &str) -> Image<'static> {
    let (rgba, width, height) = render_tomo_rgba(theme != "modern");
    Image::new_owned(rgba, width, height)
}

/// Pure 32×32 RGBA Tomo icon renderer for both Modern and 16-bit Pixel themes.
pub fn render_tomo_rgba(pixel: bool) -> (Vec<u8>, u32, u32) {
    const W: usize = 32;
    const H: usize = 32;
    let mut buf = vec![0u8; W * H * 4];

    let mut set_px = |x: usize, y: usize, c: [u8; 4]| {
        if x < W && y < H {
            let i = (y * W + x) * 4;
            buf[i..i + 4].copy_from_slice(&c);
        }
    };

    if pixel {
        // 28×28 stepped 16-bit Pixel Tomo centered with a 2px transparent margin
        let bg_top = [13, 17, 30, 255];
        let bg_bot = [26, 34, 58, 255];
        let border = [125, 211, 252, 255];
        let indigo = [82, 100, 232, 255];
        let white = [255, 255, 255, 255];
        let silver = [226, 232, 240, 255];
        let bevel = [148, 163, 184, 255];
        let led = [255, 226, 154, 255];
        let screen = [8, 11, 20, 255];
        let cyan = [155, 233, 245, 255];

        for y in 0..28 {
            for x in 0..28 {
                let dx = x.min(27 - x);
                let dy = y.min(27 - y);
                if dx + dy < 3 {
                    continue;
                }
                let c = if dx == 0 || dy == 0 || dx + dy == 3 {
                    border
                } else if y < 14 {
                    bg_top
                } else {
                    bg_bot
                };
                set_px(x + 2, y + 2, c);
            }
        }

        let mut fill_rect = |gx: usize, gy: usize, gw: usize, gh: usize, c: [u8; 4]| {
            for yy in gy..gy + gh {
                for xx in gx..gx + gw {
                    set_px(xx + 6, yy + 6, c);
                }
            }
        };

        fill_rect(1, 8, 2, 4, indigo);
        fill_rect(17, 8, 2, 4, indigo);
        fill_rect(4, 3, 12, 1, white);
        fill_rect(3, 4, 14, 12, silver);
        fill_rect(4, 16, 12, 1, bevel);
        fill_rect(3, 4, 1, 12, bevel);
        fill_rect(16, 4, 1, 12, bevel);
        fill_rect(9, 4, 2, 1, led);
        fill_rect(5, 6, 10, 7, screen);

        for (ex, ey) in [
            (6, 9),
            (7, 8),
            (8, 9),
            (11, 9),
            (12, 8),
            (13, 9),
            (8, 11),
            (9, 12),
            (10, 12),
            (11, 11),
        ] {
            // Use the same closure as the other pixels above: calling `set_px`
            // here would borrow it twice while `fill_rect` is still live.
            fill_rect(ex, ey, 1, 1, cyan);
        }
        for cx in [6, 9, 12] {
            fill_rect(cx, 14, 2, 1, indigo);
        }
    } else {
        // 32×32 smooth Modern Tomo rounded squircle
        let in_rrect = |x: f32, y: f32, rx: f32, ry: f32, rw: f32, rh: f32, rad: f32| -> bool {
            let cx = x.clamp(rx + rad, rx + rw - rad);
            let cy = y.clamp(ry + rad, ry + rh - rad);
            (x - cx).powi(2) + (y - cy).powi(2) <= rad * rad
        };

        for y in 0..H {
            for x in 0..W {
                let fx = x as f32 + 0.5;
                let fy = y as f32 + 0.5;
                if !in_rrect(fx, fy, 2.0, 2.0, 28.0, 28.0, 6.5) {
                    continue;
                }
                let mut c = if fy < 16.0 {
                    [13, 17, 30, 255]
                } else {
                    [26, 34, 58, 255]
                };

                // Side nubs
                if in_rrect(fx, fy, 5.0, 13.5, 2.0, 4.5, 1.0)
                    || in_rrect(fx, fy, 25.0, 13.5, 2.0, 4.5, 1.0)
                {
                    c = [108, 123, 255, 255];
                }

                // Porcelain shell
                if in_rrect(fx, fy, 6.5, 7.0, 19.0, 18.0, 4.8) {
                    let t = ((fy - 7.0) / 18.0).clamp(0.0, 1.0);
                    c = [
                        (241.0 - t * 93.0) as u8,
                        (245.0 - t * 82.0) as u8,
                        249,
                        255,
                    ];
                    if (fx - 16.0).powi(2) + (fy - 9.0).powi(2) <= 1.2 * 1.2 {
                        c = [255, 226, 154, 255];
                    }
                    if in_rrect(fx, fy, 9.0, 11.0, 14.0, 9.5, 2.8) {
                        c = [10, 14, 28, 255];
                    }
                }
                set_px(x, y, c);
            }
        }

        // Cyan ^ ^ eyes and smile inside Modern screen
        for (fx, fy) in [
            (11, 15),
            (12, 14),
            (13, 15),
            (18, 15),
            (19, 14),
            (20, 15),
            (14, 17),
            (15, 18),
            (16, 18),
            (17, 17),
        ] {
            set_px(fx, fy, [165, 236, 255, 255]);
        }
    }

    (buf, W as u32, H as u32)
}

/// #196: forget this monitor's offset and refit. The menu item does its work
/// in the shell, so no frontend round-trip (or context menu) is needed.
fn reset_position(app: &tauri::AppHandle) {
    let Some(window) = app.get_webview_window(island::LABEL) else {
        return;
    };
    let result = island::reset(
        &window,
        &app.state::<crate::position::Store>(),
        app.state::<crate::island::Smoke>().0,
    );
    if let Err(error) = result {
        eprintln!("morrow-app: cannot reset island position: {error}");
    }
}

/// Show the island if it is hidden, hide it if it is showing.
pub fn toggle_island(app: &tauri::AppHandle) {
    let Some(window) = app.get_webview_window(island::LABEL) else {
        return;
    };
    let visible = window.is_visible().unwrap_or(false);
    if visible {
        let _ = window.hide();
    } else {
        let _ = window.show();
    }
}

#[cfg(test)]
mod tests {
    use super::render_tomo_rgba;

    #[test]
    fn renders_distinct_modern_and_pixel_32px_icons_with_transparent_corners() {
        let (modern, mw, mh) = render_tomo_rgba(false);
        let (pixel, pw, ph) = render_tomo_rgba(true);

        assert_eq!((mw, mh), (32, 32));
        assert_eq!((pw, ph), (32, 32));
        assert_eq!(modern.len(), 32 * 32 * 4);
        assert_eq!(pixel.len(), 32 * 32 * 4);
        assert_ne!(modern, pixel);

        // Top-left corner pixel is transparent in both themes.
        assert_eq!(modern[3], 0);
        assert_eq!(pixel[3], 0);

        let modern_opaque = modern.chunks_exact(4).filter(|px| px[3] > 0).count();
        let pixel_opaque = pixel.chunks_exact(4).filter(|px| px[3] > 0).count();
        assert!(modern_opaque > 400);
        assert!(pixel_opaque > 400);
    }
}
