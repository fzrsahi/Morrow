//! `morrow-app`: the Tauri v2 shell on Linux (ADR-0002). Listens at the
//! endpoint, reduces each hook into a session list, and shows it in a
//! tight-fit, nonactivating panel, which answers permission requests.

mod adapters;
mod buddy;
mod cli;
mod commands;
mod completion;
mod diagnostics;
mod discovery;
mod display;
mod feed;
mod hooks;
mod hotkey;
mod island;
mod listener;
mod logfile;
mod music;
mod notifications;
mod peek_window;
mod permissions;
mod position;
mod prayer;
mod prune;
mod reminders;
mod remote;
mod sessions;
mod settings;
mod settings_window;
mod sound;
mod startup;
mod transcripts;
mod tray;
mod workspace;
#[cfg(windows)]
mod windows_panel;

use std::process::ExitCode;
use std::sync::{Arc, Mutex};

use morrow_ipc::{Error, Server, current_endpoint};
use tauri::{Manager, State};
use tauri::ipc::Channel;

use crate::feed::{Feed, Snapshot};
use crate::island::Smoke;
use crate::permissions::Decision;

/// Where the hook installer works: this user's home and the Claude Code config
/// directory, resolved once at launch.
pub struct HooksSite {
    pub paths: morrow_platform::hooks::Paths,
    pub opencode: morrow_platform::opencode::Site,
    pub kimi: morrow_platform::kimi::Site,
    pub yaml: Vec<morrow_platform::yaml_hooks::Site>,
    pub bridge_source: Option<std::path::PathBuf>,
}

/// The frontend's channel for snapshots.
#[tauri::command]
fn subscribe(feed: State<'_, Arc<Feed>>, channel: Channel<Snapshot>) {
    feed.subscribe(channel);
}

/// #197: a locked screen suspends content probes (transcript tails) but does
/// not hide the island window. The frontend owns the lock watch; the shell
/// only gates its own probes.
#[tauri::command]
fn set_probes_active(feed: State<'_, Arc<Feed>>, active: bool) {
    feed.set_probes_active(active);
}

/// The user's Approve or Deny on card `id`. False if the request is no
/// longer held (answered already, or its hook gone).
#[tauri::command]
fn answer_permission(feed: State<'_, Arc<Feed>>, id: u64, decision: Decision) -> bool {
    feed.answer(id, decision)
}

/// #188: one option of a Question card. The shell keys the reply by question
/// text (not header) and writes `updatedInput.answers` exactly as macOS does.
#[tauri::command]
fn answer_question(feed: State<'_, Arc<Feed>>, id: u64, answer: String) -> bool {
    feed.answer_question(id, &answer)
}

/// #190: the wizard's answers, one string per question in request order. The
/// reply is built by the same `question_reply`, so its bytes are #188's shape.
#[tauri::command]
fn answer_questions(feed: State<'_, Arc<Feed>>, id: u64, answers: Vec<String>) -> bool {
    feed.answer_questions(id, answers)
}

/// #188: Skip closes the card without answering it — deny for AskUserQuestion.
#[tauri::command]
fn skip_question(feed: State<'_, Arc<Feed>>, id: u64) -> bool {
    feed.skip_question(id)
}

/// #185: the ✕ on a session card removes it from the shell's store.
#[tauri::command]
fn session_dismiss(feed: State<'_, Arc<Feed>>, session_id: String) {
    feed.dismiss(&session_id);
}

fn main() -> ExitCode {
    // #243: `--hooks …` is the installer without the GUI, for a gate script and
    // for anyone who would rather not click. Anything else starts the island.
    if let Some(code) = cli::run(&std::env::args().collect::<Vec<_>>()) {
        return code;
    }

    let smoke = std::env::var("MORROW_SMOKE").is_ok_and(|v| v == "1");

    logfile::log("morrow: starting");
    // #489: record the runtime before the webview starts, so a later hang can
    // be tied to a missing or old WebView2 install. No-op off Windows.
    startup::log_webview2_runtime();
    let endpoint = current_endpoint();
    let server = match Server::bind(&endpoint) {
        Ok(server) => server,
        Err(Error::AlreadyRunning { path }) => {
            logfile::err(&format!(
                "morrow-app: an island already listens at {path}, exiting"
            ));
            return ExitCode::SUCCESS;
        }
        Err(error) => {
            logfile::err(&format!("morrow-app: cannot listen at {endpoint}: {error}"));
            return ExitCode::FAILURE;
        }
    };
    logfile::log("morrow: endpoint bound");
    if smoke {
        logfile::log(&format!("morrow-smoke: listening {}", server.path()));
    }

    let hooks_site = hooks::site();
    // #448: the remote tunnel forwards to this island's own endpoint. The
    // manager also holds the hosts from the same settings document the pages
    // edit; the pump thread is the only driver of the engine's `poll()`.
    let remote = Arc::new(Mutex::new(remote::RemoteManager::new(
        hooks_site.paths.codeisland_dir.clone(),
        endpoint.as_str().to_owned(),
    )));
    let remote_pump = Arc::clone(&remote);
    let position = position::Store::new(&hooks_site.paths.codeisland_dir);
    let feed = Arc::new(Feed::with_settings_dir(
        hooks_site.paths.codeisland_dir.clone(),
    ));
    listener::spawn(server, Arc::clone(&feed));
    Feed::spawn_pruner(Arc::clone(&feed));
    // #248: the discovery tick — a visible, unlocked panel looks for sessions the
    // hooks have not announced yet. A hidden or locked one does not.
    Feed::spawn_discovery(Arc::clone(&feed));
    Feed::spawn_pusher(Arc::clone(&feed), move |sessions, cards| {
        if smoke {
            logfile::log(&format!(
                "morrow-smoke: pushed sessions={sessions} cards={cards}"
            ));
        }
    });

    // #241: AppLaunch is the one cue with no hook to carry it — the app's own
    // start is the event. A locked screen stays silent, as it does for hook
    // cues in `Feed::record`; the Sound page switches apply here too (#462).
    if adapters::screen_locked() != Some(true) {
        feed.play_launch();
    }

    logfile::log("morrow: starting tauri runtime");
    let result = tauri::Builder::default()
        .plugin(tauri_plugin_global_shortcut::Builder::new().build())
        .manage(feed)
        .manage(hooks_site)
        .manage(remote)
        .manage(Smoke(smoke))
        .manage(position)
        .manage(prayer::PrayerWakeState::new())
        .invoke_handler(tauri::generate_handler![
            subscribe,
            set_probes_active,
            answer_permission,
            answer_question,
            answer_questions,
            skip_question,
            session_dismiss,
            island::set_island_size,
            island::move_island,
            island::commit_island_position,
            island::reset_island_position,
            island::smoke_card,
            island::quit,
            island::island_visible,
            hooks::hooks_status,
            hooks::hooks_install,
            hooks::hooks_uninstall,
            hooks::target_install,
            hooks::target_uninstall,
            hooks::opencode_install,
            hooks::opencode_uninstall,
            hooks::kimi_install,
            hooks::kimi_uninstall,
            hooks::yaml_install,
            hooks::yaml_uninstall,
            settings::capabilities,
            settings::autostart_status,
            settings::autostart_set,
            settings::settings_load,
            settings::settings_set,
            settings::settings_path,
            settings::shortcut_list,
            settings::shortcut_set,
            diagnostics::diagnostics_export,
            diagnostics::diagnostics_suggested_name,
            display::display_snapshot,
            display::display_set,
            display::display_island_enabled,
            display::display_activate,
            buddy::buddy_frame_preview,
            notifications::notification_preview,
            notifications::power_banner_preview,
            prayer::prayer_settings_set,
            prayer::prayer_cities,
            prayer::prayer_next,
            prayer::prayer_tick,
            prayer::prayer_preview_chime,
            prayer::prayer_test_banner,
            remote::remote_hosts,
            remote::remote_status,
            remote::remote_host_save,
            remote::remote_host_remove,
            remote::remote_connect,
            remote::remote_disconnect,
            sound::sound_cues,
            sound::sound_preview,
            settings_window::open_settings,
            peek_window::close_peek,
            music::music_track,
            music::music_play_pause,
            music::music_next,
            music::music_previous,
            music::music_seek,
            music::music_volume,
            music::music_volume_set,
            music::music_volume_mute,
            music::music_lyrics,
            adapters::terminal_activate,
            adapters::screen_locked,
            adapters::fullscreen,
            adapters::quiet_hours,
            island::island_question_focus,
            island::anchoring,
            workspace::workspace_status
        ])
        .setup(|app| {
            remote::spawn_status_pump(app.handle().clone(), remote_pump);
            island::create(app)?;
            peek_window::maybe_show(app)?;
            tray::create(app);
            hotkey::install(app.handle(), &app.state::<HooksSite>().paths.codeisland_dir);
            Ok(())
        })
        .run(tauri::generate_context!());
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            logfile::err(&format!("morrow-app: {error}"));
            ExitCode::FAILURE
        }
    }
}
