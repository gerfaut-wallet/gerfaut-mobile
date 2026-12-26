//! JSON-string bridge over the gerfaut-core wallet manager.
//!
//! Every function takes and returns strings carrying JSON, keeping the
//! Dart side decoupled from the core types: success payloads mirror the
//! core structures serialized with serde, failures serialize to
//! `{"error": {"kind": "...", "message": "..."}}`, where a failure of
//! the core has the core's own code (`ErrorCode`) as its kind and the
//! few kinds this bridge adds are its own. A panic is not one of
//! those: flutter_rust_bridge catches it at the boundary and raises it on
//! the Dart side as an error of its own, outside this shape. The Dart
//! side turns it into an `internal` failure in one place, every call and
//! every stream alike (`PanicGuard`, lib/src/bridge.dart).

use crate::frb_generated::StreamSink;
use flutter_rust_bridge::for_generated::futures::FutureExt;
use gerfaut_core::backup::{BackupOptions, ImportChoices};
use gerfaut_core::chain::BackendConfig;
use gerfaut_core::chain::tor::TorSettings;
use gerfaut_core::diagnostic::DiagnosticContext;
use gerfaut_core::export::ExportOptions;
use gerfaut_core::input::qr::QrScans;
use gerfaut_core::input::{ImportOptions, ParsedInput, ScriptKind};
use gerfaut_core::live::LiveEvent;
use gerfaut_core::live::LiveTx;
use gerfaut_core::live::notice;
use gerfaut_core::lock::LockKind;
use gerfaut_core::manager::WalletSync;
use gerfaut_core::prefs::PreferencesChange;
use gerfaut_core::store::VaultKey;
use gerfaut_core::timelock::{TimelockAlertsChange, WalletTimelockAlerts};
use gerfaut_core::wallet::meta::WalletIcon;
use gerfaut_core::wallet::snapshot::SyncReport;
use gerfaut_core::{CoreError, Network, WalletManager};
use rand::TryRng;
use serde_json::json;
use std::panic::AssertUnwindSafe;
use std::sync::LazyLock;
use std::sync::atomic::{AtomicU32, Ordering};
use tokio::sync::{Mutex, OnceCell, broadcast};

/// The process-wide manager, set once by [`init_manager`].
static MANAGER: OnceCell<WalletManager> = OnceCell::const_new();

/// The key a first launch seals the vault under, drawn once for the
/// whole process by [`fresh_vault_key`], as the manager is opened once.
static FRESH_KEY: OnceCell<String> = OnceCell::const_new();

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    match console_log_level(cfg!(debug_assertions)) {
        Some(level) => flutter_rust_bridge::setup_log_to_console(level),
        None => log::set_max_level(log::LevelFilter::Off),
    }
    // A panic still reaches Dart with its backtrace.
    flutter_rust_bridge::setup_backtrace();
}

/// How much of what the crates log reaches the console, which is logcat
/// on Android: everything in a debug build, nothing in a release one.
///
/// The Electrum client logs every request it sends and every answer it
/// reads at the trace level: the scripts of every wallet, their
/// histories, whole transactions. The WebSocket of a mempool instance
/// logs every message the same way. Logcat is read over adb and goes
/// into bug reports, past the app lock and the disguise, and the live
/// watch would feed it all day.
fn console_log_level(debug_build: bool) -> Option<log::LevelFilter> {
    debug_build.then_some(log::LevelFilter::Trace)
}

// --- helpers -----------------------------------------------------------

fn error_json(kind: &str, message: impl std::fmt::Display) -> String {
    json!({ "error": { "kind": kind, "message": message.to_string() } }).to_string()
}

/// Deserializes one JSON argument, naming what it should have been.
fn from_json<T: serde::de::DeserializeOwned>(raw: &str, what: &str) -> Result<T, String> {
    serde_json::from_str(raw)
        .map_err(|e| error_json("bad_json", format!("invalid {what} JSON: {e}")))
}

/// A failure of the core, under the core's own code: the Dart side
/// decides on it, the way the desktop app does on the same name.
///
/// Every failure of the core crosses here, so this is where the
/// diagnostics learn of it: by its code alone, never its message, which
/// can quote an address, a descriptor or a server.
fn core_error_json(error: &CoreError) -> String {
    gerfaut_core::diagnostic::note(error.code());
    error_json(error.code().as_str(), error)
}

fn ok_json() -> String {
    json!({ "ok": true }).to_string()
}

fn to_json<T: serde::Serialize>(value: &T) -> String {
    match serde_json::to_string(value) {
        Ok(s) => s,
        Err(e) => error_json("internal", format!("serialization failed: {e}")),
    }
}

/// The answer of a core call: its value serialized, or its failure.
fn reply<T: serde::Serialize>(result: Result<T, CoreError>) -> String {
    match result {
        Ok(value) => to_json(&value),
        Err(e) => core_error_json(&e),
    }
}

/// The answer of a core call that returns nothing: `{"ok": true}`, or
/// its failure.
fn reply_ok(result: Result<(), CoreError>) -> String {
    match result {
        Ok(()) => ok_json(),
        Err(e) => core_error_json(&e),
    }
}

/// The initialized manager, or the `{"error": ...}` payload to return.
fn manager() -> Result<&'static WalletManager, String> {
    MANAGER
        .get()
        .ok_or_else(|| error_json("not_initialized", "call init_manager first"))
}

/// The initialized manager, or `None` once the `{"error": ...}` payload
/// has gone down the stream.
fn manager_or_send(sink: &StreamSink<String>) -> Option<&'static WalletManager> {
    match manager() {
        Ok(manager) => Some(manager),
        Err(payload) => {
            let _ = sink.add(payload);
            None
        }
    }
}

fn parse_network(name: &str) -> Result<Network, String> {
    name.parse::<Network>().map_err(|e| core_error_json(&e))
}

fn parse_network_opt(name: Option<String>) -> Result<Option<Network>, String> {
    match name {
        Some(name) => parse_network(&name).map(Some),
        None => Ok(None),
    }
}

/// Decodes exactly 64 hex characters into 32 key bytes.
fn decode_key(key_hex: &str) -> Result<[u8; 32], String> {
    let bad = |detail: &str| error_json("bad_key", detail);
    if key_hex.len() != 64 || !key_hex.is_ascii() {
        return Err(bad("vault key must be 64 hex characters"));
    }
    let mut key = [0u8; 32];
    for (i, byte) in key.iter_mut().enumerate() {
        let pair = &key_hex[i * 2..i * 2 + 2];
        *byte = u8::from_str_radix(pair, 16).map_err(|_| bad("vault key must be hexadecimal"))?;
    }
    Ok(key)
}

macro_rules! try_json {
    ($expr:expr) => {
        match $expr {
            Ok(value) => value,
            Err(payload) => return payload,
        }
    };
}

// --- lifecycle ---------------------------------------------------------

/// Opens (or creates) the vault under `data_dir` with a 32-byte key given
/// as 64 hex characters. Idempotent: once initialized, later calls (hot
/// restarts) succeed without reopening.
///
/// The screens, the periodic task and the live watch each run in an
/// isolate of their own, in this one process, and each calls this when
/// it starts: two of them can call it at once. The vault takes one
/// opener at a time, within a process as between two, so a second open
/// would fail with `vault_in_use` instead of finding the first. One
/// call opens, and any other waits for it and shares its manager.
pub async fn init_manager(data_dir: String, key_hex: String) -> String {
    let key = try_json!(decode_key(&key_hex));
    let opened = MANAGER
        .get_or_try_init(|| async move { WalletManager::open(data_dir, VaultKey::Raw(key)) })
        .await;
    match opened {
        Ok(_) => ok_json(),
        Err(e) => core_error_json(&e),
    }
}

/// The key to store and open a new vault with, as 64 hex characters,
/// for a first launch: no vault yet, and no key kept for one.
///
/// The screens, the periodic task and the live watch each start in an
/// isolate of their own, and on a first launch each of them finds no
/// vault and no key. Were each to draw its own, the vault would be
/// sealed under the first key to reach [`init_manager`] while the
/// storage kept whichever was written last, and the next launch could
/// not open it. Drawn here, in one cell for the process, every caller
/// gets the same key: they all store that one and open with it.
pub async fn fresh_vault_key() -> String {
    let drawn = FRESH_KEY
        .get_or_try_init(|| async {
            let mut bytes = [0u8; 32];
            rand::rngs::SysRng
                .try_fill_bytes(&mut bytes)
                .map_err(|e| error_json("random", format!("no randomness to draw a key: {e}")))?;
            Ok::<String, String>(bytes.iter().map(|b| format!("{b:02x}")).collect())
        })
        .await;
    match drawn {
        Ok(key) => json!({ "key": key }).to_string(),
        Err(e) => e,
    }
}

// --- input classification ---------------------------------------------

/// Classifies pasted or scanned wallet material. Returns the serialized
/// `ParsedInput` to pass back to [`add_wallet`] after user confirmation.
/// `script` is the user's script type choice for a lone extended key
/// (`legacy`, `nested_segwit`, `segwit`, `taproot`), ignored otherwise.
pub async fn parse_input(input: String, script: Option<String>) -> String {
    let script: Option<ScriptKind> = match script {
        None => None,
        Some(id) => match serde_json::from_value(json!(id)) {
            Ok(kind) => Some(kind),
            Err(_) => return error_json("invalid_input", format!("unknown script type `{id}`")),
        },
    };
    reply(gerfaut_core::input::parse_input_with(&input, script))
}

/// Classifies wallet material with the choices of the import screen:
/// `options_json` is a serialized `ImportOptions` (script type,
/// derivation paths, and the network the wallet goes to), all
/// optional. Everything the input fixes by itself ignores the first
/// two; the network decides the first address shown.
pub async fn parse_input_with_options(input: String, options_json: String) -> String {
    let options: ImportOptions = try_json!(from_json(&options_json, "ImportOptions"));
    reply(gerfaut_core::input::parse_input_with_options(
        &input, &options,
    ))
}

/// Reads a server address scanned or pasted into the backend settings:
/// the Electrum one-liner `host:port:s|t` that node dashboards print,
/// an `ssl://`/`tcp://` address, or an `http(s)://` Esplora endpoint.
/// Returns the serialized `ScannedBackend`; the screen fills its fields
/// with it and the person still presses Save.
pub async fn parse_backend(input: String) -> String {
    reply(gerfaut_core::chain::connect::parse_backend(&input))
}

/// Assembles the QR frames scanned so far (plain text, UR, BBQr) from a
/// JSON array of strings. Returns the serialized `QrProgress`: feed the
/// growing list until `complete` is true, then pass `text` to
/// [`parse_input`]. The scanner sends each frame once to a scan the
/// core holds instead ([`push_qr_frame`]).
pub async fn assemble_qr(frames_json: String) -> String {
    let frames: Vec<String> = try_json!(from_json(&frames_json, "frames"));
    reply(gerfaut_core::input::qr::assemble(&frames))
}

/// The scans the scanner screen holds, bounded in number and size by
/// the core.
static QR_SCANS: LazyLock<QrScans> = LazyLock::new(QrScans::default);

/// Opens a scan the core holds while the scanner screen is up. Returns
/// the number its frames go under.
///
/// The three scan calls are plain functions, which the bridge runs on its
/// pool of worker threads: the decoding of a frame, and the freeing of
/// what a long animated scan held, never hold up the async runtime that
/// Live and the syncs run on.
pub fn open_qr_scan() -> u32 {
    QR_SCANS.open()
}

/// One new frame of an open scan. Returns the serialized `QrProgress`
/// after it, as [`assemble_qr`] says of every frame so far. A scan that
/// answers with its text or a refusal starts again empty.
pub fn push_qr_frame(scan: u32, frame: String) -> String {
    reply(QR_SCANS.push(scan, &frame))
}

/// Lets the core drop a scan: the scanner screen went, done or not.
pub fn close_qr_scan(scan: u32) {
    QR_SCANS.close(scan);
}

// --- wallet lifecycle --------------------------------------------------

/// Adds a wallet from a `ParsedInput` JSON on an explicit network.
/// Returns the new wallet's metadata.
pub async fn add_wallet(name: String, parsed_json: String, network: String) -> String {
    let manager = try_json!(manager());
    let parsed: ParsedInput = try_json!(from_json(&parsed_json, "ParsedInput"));
    let network = try_json!(parse_network(&network));
    reply(manager.add_wallet(&name, &parsed, network).await)
}

/// Lists wallet metadata, optionally restricted to one network.
pub async fn list_wallets(network: Option<String>) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network_opt(network));
    to_json(&manager.list_wallets(network).await)
}

/// What the wallets of a network hold together, each coin once.
/// Returns a serialized `TotalBalance`.
pub async fn total_balance(network: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    reply(manager.total_balance(network).await)
}

/// Removes a wallet from this device.
pub async fn remove_wallet(id: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.remove_wallet(&id).await)
}

pub async fn rename_wallet(id: String, name: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.rename_wallet(&id, &name).await)
}

/// Changes the glyph a wallet shows next to its name. `icon` is the
/// serde name of one of the core's [`WalletIcon`] values.
pub async fn set_wallet_icon(id: String, icon: String) -> String {
    let manager = try_json!(manager());
    let icon: WalletIcon = try_json!(parse_variant(&icon, "wallet icon"));
    reply_ok(manager.set_wallet_icon(&id, icon).await)
}

/// Puts a wallet ahead of the others in the live watch, or back among
/// them. When the watch cannot follow every address, the pinned wallets
/// are followed first. Kept in the vault; the watch takes the new order
/// by itself.
pub async fn set_wallet_live_pinned(id: String, pinned: bool) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.set_wallet_live_pinned(&id, pinned).await)
}

/// Puts the listed wallets in that order. Wallets left out keep their
/// slots, so the list of one network reorders without moving another
/// network's wallets. A repeated id is refused, an unknown one too.
pub async fn reorder_wallets(ids: Vec<String>) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.reorder_wallets(&ids).await)
}

// --- timelock alerts ---------------------------------------------------

/// Changes some of the timelock alerts, from a serialized
/// `TimelockAlertsChange` (the fields left out keep their value), and
/// returns them all as stored, a serialized `TimelockAlerts`. They are
/// read with the settings ([`get_settings`]).
pub async fn set_timelock_settings(change_json: String) -> String {
    let manager = try_json!(manager());
    let change: TimelockAlertsChange = try_json!(from_json(&change_json, "TimelockAlertsChange"));
    reply(manager.set_timelock_settings(change).await)
}

/// Gives one wallet a threshold or paths of its own, or leaves it out of
/// the alerts, from a serialized `WalletTimelockAlerts`; its default
/// follows the settings. Read back with the wallet ([`list_wallets`]).
pub async fn set_wallet_timelock_alerts(id: String, alerts_json: String) -> String {
    let manager = try_json!(manager());
    let alerts: WalletTimelockAlerts = try_json!(from_json(&alerts_json, "WalletTimelockAlerts"));
    reply_ok(manager.set_wallet_timelock_alerts(&id, alerts).await)
}

/// The ids of the wallets of a network whose descriptor holds a
/// timelock, in the order of the list. Returns a serialized
/// `Vec<String>`.
pub async fn wallets_with_timelocks(network: String) -> String {
    let network = try_json!(parse_network(&network));
    let manager = try_json!(manager());
    to_json(&manager.wallets_with_timelocks(network).await)
}

/// The ids of those no path of which is the recovery one, for which the
/// alerts on the recovery path alone say nothing. Returns a serialized
/// `Vec<String>`.
pub async fn wallets_without_recovery(network: String) -> String {
    let network = try_json!(parse_network(&network));
    let manager = try_json!(manager());
    to_json(&manager.wallets_without_recovery(network).await)
}

/// The wallets of a network whose timelocks are near or open, the most
/// pressing first, a muted one included. Empty while the badge, the
/// raise to the top and the notifications are all off. Returns a
/// serialized `Vec<TimelockAlert>`.
pub async fn timelock_alerts(network: String) -> String {
    let network = try_json!(parse_network(&network));
    let manager = try_json!(manager());
    to_json(&manager.timelock_alerts(network).await)
}

/// Mutes the alert of a wallet until its next reminder, its path
/// opening, or another coin coming near; or brings it back.
pub async fn mute_timelock_alert(id: String, muted: bool) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.mute_timelock_alert(&id, muted).await)
}

/// The timelocks to announce now, as notifications ready to post, in
/// the words of the core and off the budget of [`live_notices`].
/// `context_json` is a `notice::Context`. What it returns is recorded as
/// said and never returned again, to any isolate: ask only when it can
/// be posted, neither disguised nor refused by the system, and post it
/// all. A notice with something in `opened`, a path that opened, is said
/// again until [`timelock_posted`] is told it was posted. Returns a
/// serialized `Vec<Notice>`, empty while the preference
/// `notify_timelocks` is off.
pub async fn timelock_notices(context_json: String) -> String {
    let context: notice::Context = try_json!(from_json(&context_json, "notice context"));
    let manager = try_json!(manager());
    reply(manager.timelock_notices(&context).await)
}

/// Records as said the paths that opened of a notice of
/// [`timelock_notices`], once it is posted: `opened` as the notice
/// carries it, for the wallet `id`.
pub async fn timelock_posted(id: String, opened: Vec<String>) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.timelock_posted(&id, &opened).await)
}

// --- views -------------------------------------------------------------

pub async fn wallet_snapshot(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.wallet_snapshot(&id).await)
}

/// The wallet's descriptor read as a spending policy: its keys, its
/// branches, and every timelock evaluated against the chain tip and the
/// wallet's coins. Returns a serialized `PolicySnapshot`; a watched
/// address yields one with no keys and no branches.
pub async fn wallet_policy(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.policy(&id).await)
}

pub async fn tx_detail(id: String, txid: String) -> String {
    let manager = try_json!(manager());
    reply(manager.tx_detail(&id, &txid).await)
}

pub async fn utxos(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.utxos(&id).await)
}

/// The next unused receive address plus `lookahead` upcoming ones.
pub async fn receive_addresses(id: String, lookahead: u32) -> String {
    let manager = try_json!(manager());
    reply(manager.receive_addresses(&id, lookahead).await)
}

/// Keeps every receive address up to `index` revealed: shown on screen,
/// it counts as handed out, a sync watches it, and it is never offered
/// as new again. A wallet with a single address has nothing to reveal.
pub async fn reveal_receive_address(id: String, index: u32) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.reveal_receive_address(&id, index).await)
}

/// Revealed addresses of a wallet, by keychain, with usage and balance.
/// Capped by the core: an audit view, not an infinite scroll.
pub async fn address_list(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.address_list(&id).await)
}

/// Builds a CSV export of one wallet's transactions from serialized
/// `ExportOptions`. Returns `{"ok": ExportResult}`; nothing leaves the
/// device.
pub async fn export_transactions(id: String, options_json: String) -> String {
    let manager = try_json!(manager());
    let options: ExportOptions = try_json!(from_json(&options_json, "ExportOptions"));
    match manager.export_transactions(&id, &options).await {
        Ok(result) => json!({ "ok": result }).to_string(),
        Err(e) => core_error_json(&e),
    }
}

// --- sync --------------------------------------------------------------

pub async fn sync_wallet(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.sync_wallet(&id).await)
}

/// Scans a wallet again from its first address with the current gap
/// limit, for funds an incremental sync can no longer see. Returns a
/// serialized `SyncReport`.
pub async fn rescan_wallet(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.rescan_wallet(&id).await)
}

/// Fetches an older round of history for a watched address. Returns how
/// many transactions were added; zero means the history is exhausted.
pub async fn load_more_history(id: String) -> String {
    let manager = try_json!(manager());
    reply(manager.load_more_history(&id).await)
}

pub async fn sync_all(network: Option<String>) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network_opt(network));
    to_json(&manager.sync_all(network).await)
}

/// Subscribes this isolate to where each wallet's sync stands, each a
/// serialized `WalletSync`: first where every wallet stands now, read
/// once the subscription is in place so no change falls between the
/// two (a failure the vault kept from before a restart among them);
/// then every change: the first sync of a wallet
/// that starts, from the app, a rescan, a sync of every wallet or the
/// live watch, and where it stands once the last one ends. Returns once
/// the listener is gone. A listener that lags loses the oldest changes,
/// and is then sent where every wallet stands now, so it never keeps a
/// wallet syncing that no longer is.
pub async fn sync_changes(sink: StreamSink<String>) {
    let Some(manager) = manager_or_send(&sink) else {
        return;
    };
    forward_sync_changes(
        manager.sync_changes(),
        || manager.sync_states(None),
        |payload| sink.add(payload).is_ok(),
    )
    .await;
}

/// Sends the whole of `states`, then each change of `changes`, with
/// `send`, until `send` says the listener is gone or the changes end.
/// Changes lost to a lag are made up for with the whole of `states`
/// again: what a wallet stands at now says all that the lost ones
/// would have.
async fn forward_sync_changes<States, Read>(
    mut changes: broadcast::Receiver<WalletSync>,
    states: States,
    mut send: impl FnMut(String) -> bool,
) where
    States: Fn() -> Read,
    Read: Future<Output = Vec<WalletSync>>,
{
    for state in states().await {
        if !send(to_json(&state)) {
            return;
        }
    }
    loop {
        match changes.recv().await {
            Ok(change) => {
                if !send(to_json(&change)) {
                    return;
                }
            }
            Err(broadcast::error::RecvError::Lagged(_)) => {
                for state in states().await {
                    if !send(to_json(&state)) {
                        return;
                    }
                }
            }
            Err(broadcast::error::RecvError::Closed) => return,
        }
    }
}

// --- settings ----------------------------------------------------------

pub async fn get_settings() -> String {
    let manager = try_json!(manager());
    to_json(&manager.settings().await)
}

pub async fn set_active_network(network: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    reply_ok(manager.set_active_network(network).await)
}

/// Sets the global gap limit applied to every descriptor wallet on the
/// next sync. Bounded to 1..=500 by the core.
pub async fn set_gap_limit(gap_limit: u32) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.set_gap_limit(gap_limit).await)
}

/// Sets the backend for a network from a serialized `BackendConfig`.
pub async fn set_backend(network: String, config_json: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    let config: BackendConfig = try_json!(from_json(&config_json, "BackendConfig"));
    reply_ok(manager.set_backend(network, config).await)
}

/// Sets the backend for a network and trusts the certificate the user
/// accepted for its Electrum server, in one write: both or neither. A
/// backend the core refuses leaves the certificate untrusted too.
pub async fn set_backend_trusting(
    network: String,
    config_json: String,
    url: String,
    fingerprint: String,
) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    let config: BackendConfig = try_json!(from_json(&config_json, "BackendConfig"));
    reply_ok(
        manager
            .set_backend_trusting(network, config, &url, &fingerprint)
            .await,
    )
}

/// Tests the backend stored for a network the way a sync reaches it:
/// the certificates accepted, the Tor route for an onion. Returns a
/// serialized `BackendCheck`; a server that cannot be reached is one of
/// its answers, not an error. Reads only. Through Tor it can take a
/// couple of minutes.
pub async fn check_backend(network: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    reply(manager.check_backend(network).await)
}

/// Stops the test of a network's backend under way, which then answers
/// `cancelled`: whether one was running. The backend stays saved. Sync,
/// so a test asked for right after it is never the one it stops.
#[flutter_rust_bridge::frb(sync)]
pub fn cancel_backend_check(network: String) -> bool {
    let (Ok(manager), Ok(network)) = (manager(), parse_network(&network)) else {
        return false;
    };
    manager.cancel_backend_check(network)
}

/// The public servers offered for a network, in settings order.
/// Returns a serialized `Vec<PublicServer>`, empty on regtest, which
/// has no public server by definition.
pub async fn public_servers(network: String) -> String {
    let network = try_json!(parse_network(&network));
    to_json(&gerfaut_core::chain::public::public_servers(network))
}

// --- certificates ------------------------------------------------------

/// What an Electrum server's certificate amounts to right now, seen
/// through the handshake a sync would open. Returns a serialized
/// `CertificateReport`: the `host:port` an acceptance is recorded
/// against, plus the `status` the settings screen acts on.
pub async fn inspect_certificate(url: String) -> String {
    let manager = try_json!(manager());
    reply(manager.inspect_certificate(&url).await)
}

/// Drops an accepted certificate, keyed by `host:port`: the next
/// connection to that host asks again.
pub async fn forget_certificate(host: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.forget_certificate(&host).await)
}

/// Stores one small preference of this app alone in the encrypted
/// vault. The ones both apps keep go through [`set_preferences`].
pub async fn set_app_pref(key: String, value: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.set_app_pref(key, value).await)
}

/// Changes some of the preferences both apps keep, from a serialized
/// `PreferencesChange` (the fields left out keep their value), and
/// returns them all as stored, a serialized `Preferences`.
pub async fn set_preferences(change_json: String) -> String {
    let manager = try_json!(manager());
    let change: PreferencesChange = try_json!(from_json(&change_json, "PreferencesChange"));
    reply(manager.set_preferences(change).await)
}

// --- broadcast ---------------------------------------------------------

/// Decodes a transaction somebody else signed (PSBT as base64, hex or a
/// binary file passed as hex; raw transaction as hex; a `ur:crypto-psbt`
/// or BBQr envelope) and previews what it does on `network`. Returns a
/// serialized `TxPreview`; nothing is signed, nothing is sent.
pub async fn preview_transaction(input: String, network: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    reply(manager.preview_transaction(&input, network).await)
}

/// Hands a fully signed transaction (hex) to the backend of `network`.
/// Returns a serialized `BroadcastReport`; a refusal comes back verbatim
/// as the error message.
pub async fn broadcast_transaction(network: String, hex: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    reply(manager.broadcast_transaction(network, &hex).await)
}

/// Where a broadcast transaction (hex) stands as the backend of
/// `network` sees it. Returns a serialized `BroadcastStatus`.
pub async fn transaction_status(network: String, hex: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    reply(manager.transaction_status(network, &hex).await)
}

/// The last transactions broadcast on `network`, newest first, as the
/// vault keeps them. Returns a serialized list of `RecentBroadcast`.
pub async fn recent_broadcasts(network: String) -> String {
    let manager = try_json!(manager());
    let network = try_json!(parse_network(&network));
    to_json(&manager.recent_broadcasts(network).await)
}

/// Drops the vault's record of a broadcast; the transaction itself is
/// on the network and untouched.
pub async fn forget_broadcast(txid: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.forget_broadcast(&txid).await)
}

// --- tor ---------------------------------------------------------------

/// Where Tor stands for `.onion` backends. Returns a serialized
/// `TorStatus`: the mode, the route in use, and how far the built-in
/// client has bootstrapped.
pub async fn tor_status() -> String {
    let manager = try_json!(manager());
    to_json(&manager.tor_status().await)
}

/// Whether the connections of the active network go through Tor right
/// now. Returns a serialized `TorActivity`. Starts nothing.
pub async fn tor_activity() -> String {
    let manager = try_json!(manager());
    to_json(&manager.tor_activity().await)
}

/// Sets how `.onion` backends reach Tor from serialized `TorSettings`
/// (`mode`: auto, system, embedded; `socks_proxy`: `host:port` or null).
pub async fn set_tor_settings(settings_json: String) -> String {
    let manager = try_json!(manager());
    let settings: TorSettings = try_json!(from_json(&settings_json, "TorSettings"));
    reply_ok(manager.set_tor_settings(settings).await)
}

/// Resolves the route now, bootstrapping the built-in client if that is
/// the path. Up to a minute and a half on a first run. Returns a
/// serialized `TorRoute`.
pub async fn tor_connect() -> String {
    let manager = try_json!(manager());
    reply(manager.tor_connect().await)
}

// --- diagnostics -------------------------------------------------------

/// The diagnostics text, to show whole before it is copied, from a
/// serialized `DiagnosticContext`: the app's version and the system's
/// language, which the core filters. The core reads the
/// rest and names nothing of the person's. Returns a serialized
/// `Diagnostic`. Sends nothing anywhere and writes nothing down.
pub async fn diagnostic(context_json: String) -> String {
    let manager = try_json!(manager());
    diagnostic_of(manager, &context_json).await
}

async fn diagnostic_of(manager: &WalletManager, context_json: &str) -> String {
    let context: DiagnosticContext = try_json!(from_json(context_json, "DiagnosticContext"));
    to_json(&manager.diagnostic(&context).await)
}

// --- app lock ----------------------------------------------------------

/// The lock in place without its hash, serialized, or `null`.
pub async fn app_lock() -> String {
    let manager = try_json!(manager());
    to_json(&manager.app_lock().await)
}

/// Sets a lock (`kind` is `pin` or `password`), or replaces its secret;
/// replacing needs the current one.
pub async fn set_app_lock(kind: String, secret: String, current: Option<String>) -> String {
    let manager = try_json!(manager());
    let kind: LockKind = try_json!(parse_variant(&kind, "lock kind"));
    reply_ok(
        manager
            .set_app_lock(kind, &secret, current.as_deref())
            .await,
    )
}

pub async fn clear_app_lock(current: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.clear_app_lock(&current).await)
}

/// Tries a secret. Returns a serialized `LockVerdict`, whose delay says
/// when the next attempt is looked at after repeated failures.
pub async fn verify_app_lock(secret: String) -> String {
    let manager = try_json!(manager());
    reply(manager.verify_app_lock(&secret).await)
}

/// Whether the phone's biometric prompt may stand in for the secret.
pub async fn set_biometric_unlock(enabled: bool, current: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.set_biometric_unlock(enabled, &current).await)
}

// --- backup ------------------------------------------------------------

/// Seals the chosen wallets under a password from serialized
/// `BackupOptions`. Returns a serialized `BackupBundle`: base64 for a
/// file, UR frames for an animated QR.
pub async fn export_backup(options_json: String, password: String) -> String {
    let manager = try_json!(manager());
    let options: BackupOptions = try_json!(from_json(&options_json, "BackupOptions"));
    reply(manager.export_backup(&options, &password).await)
}

/// Opens a backup (base64 of the file, or the `gerfaut-backup:` text a
/// scan yields) and lists what it holds. Returns a `BackupPreview`.
pub async fn preview_backup(source: String, password: String) -> String {
    let manager = try_json!(manager());
    reply(manager.preview_backup(&source, &password).await)
}

/// Restores the chosen wallets from serialized `ImportChoices`. Returns
/// a serialized `ImportReport`.
pub async fn import_backup(source: String, password: String, choices_json: String) -> String {
    let manager = try_json!(manager());
    let choices: ImportChoices = try_json!(from_json(&choices_json, "ImportChoices"));
    reply(manager.import_backup(&source, &password, &choices).await)
}

// --- live watch --------------------------------------------------------

/// What the running watch says, as JSON, for the screens: its status,
/// the wallets it synced, blocks, and `{"type":"stopped"}` at its end.
/// Never a transaction to announce: those go to the one caller of
/// [`live_run`] alone, since the core hands each of them out once.
static LIVE_EVENTS: LazyLock<broadcast::Sender<String>> =
    LazyLock::new(|| broadcast::channel(256).0);

/// A [`live_run`] holds the watch. Behind an async lock so that a run
/// asked for while another is still ending waits for it to be gone.
static LIVE_RUNNING: Mutex<bool> = Mutex::const_new(false);

/// How many times [`live_stop`] was called, ever. A run is handed the
/// count as it stood when it was asked for ([`live_stops`]): any stop
/// after that, whenever it is carried out, ends that run, and a watch
/// that ends with the count unchanged ended on its own, which is a
/// failure. A count and not a flag: nothing ever takes a stop back.
static LIVE_STOPS: AtomicU32 = AtomicU32::new(0);

/// The number of stops asked so far, for the caller to hand to the
/// [`live_run`] it asks for next. Read on the caller's own thread, in
/// the order of its calls: a stop it asks after this read counts against
/// that run even if it is carried out before the run starts.
#[flutter_rust_bridge::frb(sync)]
pub fn live_stops() -> u32 {
    LIVE_STOPS.load(Ordering::SeqCst)
}

/// What the screens and the caller hear once a run is over.
fn stopped_json() -> String {
    json!({ "type": "stopped" }).to_string()
}

/// How a run of the watch came to its end.
enum RunEnd {
    /// [`live_stop`] was called.
    Stopped,
    /// The caller went away; the watch was stopped for it.
    CallerGone,
    /// The watch ended with nobody asking: a panic inside the core's
    /// own tasks is the one way there.
    OnItsOwn,
}

/// Starts the live watch of the active network and hands everything it
/// says to this one caller, each a serialized `LiveEvent`, then
/// `{"type":"stopped"}` once the watch has ended. The caller announces
/// every transaction it gets: the core hands each one out once, and has
/// already taken it off its record.
///
/// One caller at a time: with a watch already held, the stream carries
/// a `{"error":{"kind":"live_running"}}` payload and ends. A caller
/// that goes away without [`live_stop`] stops the watch at the next
/// event, so nothing more is taken for nobody; the event in hand then
/// is lost with it, which is why the host stops the watch first.
///
/// However the run ends, a panic included, the watch is put down before
/// anything else is said: stopped, free for the next run, and the
/// screens told. A panic is raised again after that, for the Dart side
/// to turn into a failure as it does every other; a watch that ended
/// with nobody asking ends the stream on an `internal` error, so the
/// caller says it rather than wait in silence.
///
/// `stops_seen` is what [`live_stops`] answered when the run was asked
/// for: a stop asked since, even during the start, ends the run as a
/// stop.
pub async fn live_run(sink: StreamSink<String>, stops_seen: u32) {
    let Some(manager) = manager_or_send(&sink) else {
        return;
    };
    let mut events = {
        let mut running = LIVE_RUNNING.lock().await;
        if *running {
            let _ = sink.add(error_json("live_running", "the live watch is held already"));
            return;
        }
        match manager.live_start().await {
            Ok(events) => {
                *running = true;
                events
            }
            Err(e) => {
                let _ = sink.add(core_error_json(&e));
                return;
            }
        }
    };
    // A stop asked since the run was asked for may have come before the
    // watch was in place, and found nothing to stop: carried out now.
    let stopped = || LIVE_STOPS.load(Ordering::SeqCst) != stops_seen;
    if stopped() {
        manager.live_stop().await;
    }
    let forward = async {
        while let Some(event) = events.next().await {
            let payload = to_json(&event);
            if !matches!(event, LiveEvent::Transaction(_)) {
                // The screens may not be listening; nothing is lost then.
                let _ = LIVE_EVENTS.send(payload.clone());
            }
            if sink.add(payload).is_err() {
                return RunEnd::CallerGone;
            }
        }
        if stopped() {
            RunEnd::Stopped
        } else {
            RunEnd::OnItsOwn
        }
    };
    let end = then_always(forward, put_down(manager)).await;
    if matches!(end, RunEnd::OnItsOwn) {
        let _ = sink.add(error_json("internal", "the live watch ended on its own"));
    }
    let _ = sink.add(stopped_json());
}

/// Puts the watch down after a run, whatever ended it: the core's watch
/// stopped (again, if that is what ended it: it is idempotent), the
/// hold released for the next run, and the screens told.
async fn put_down(manager: &WalletManager) {
    manager.live_stop().await;
    *LIVE_RUNNING.lock().await = false;
    let _ = LIVE_EVENTS.send(stopped_json());
}

/// Runs `work`, then `after`, even when `work` panics; the panic is
/// raised again once `after` is done. What a stream function must undo
/// is undone, and the panic still reaches the one place on the Dart
/// side that catches them all.
async fn then_always<T>(work: impl Future<Output = T>, after: impl Future<Output = ()>) -> T {
    let outcome = AssertUnwindSafe(work).catch_unwind().await;
    after.await;
    match outcome {
        Ok(value) => value,
        Err(panic) => std::panic::resume_unwind(panic),
    }
}

/// Stops the live watch and closes its connection. Returns at once; the
/// stream of [`live_run`] ends right after what the watch still held.
/// Idempotent.
pub async fn live_stop() -> String {
    let manager = try_json!(manager());
    LIVE_STOPS.fetch_add(1, Ordering::SeqCst);
    manager.live_stop().await;
    ok_json()
}

/// Checks the connection now: the call an alarm makes every few
/// minutes, and a change of network makes at once, because the timers
/// of a sleeping phone do not run. Cheap, and nothing with no watch.
pub async fn live_tick() -> String {
    let manager = try_json!(manager());
    manager.live_tick().await;
    ok_json()
}

/// Where the watch stands. Returns a serialized `WatchStatus`, whose
/// state is `off` when none runs.
pub async fn live_status() -> String {
    let manager = try_json!(manager());
    to_json(&manager.live_status().await)
}

/// What the watch takes on any server and on the user's own node, for
/// the words under "This is my node". Returns the serialized
/// `WatchLimitsChoice`; needs no manager, the limits are the same for
/// everyone.
pub async fn live_limits() -> String {
    to_json(&gerfaut_core::watch::WatchLimitsChoice::CURRENT)
}

/// Subscribes this isolate to what the running watch says for the
/// screens (its status, the wallets it synced, blocks), each a
/// serialized `LiveEvent`, plus
/// `{"type":"stopped"}` when the watch ends. Returns once the listener
/// is gone. A listener that lags loses the oldest events, never the
/// watch, and never a transaction to announce.
pub async fn live_events(sink: StreamSink<String>) {
    let mut events = LIVE_EVENTS.subscribe();
    loop {
        match events.recv().await {
            Ok(event) => {
                if sink.add(event).is_err() {
                    return;
                }
            }
            Err(broadcast::error::RecvError::Lagged(_)) => continue,
            Err(broadcast::error::RecvError::Closed) => return,
        }
    }
}

/// What the syncs of one wallet found that nobody has announced yet,
/// taken off the record in the vault: call it after every sync this
/// app runs of that wallet, whatever the report lists, and announce
/// everything it returns, or drop it on purpose (notices off, the app
/// disguised). Nothing it returns is ever returned again, to this
/// caller or to the live watch. Returns a serialized `Vec<LiveTx>`.
pub async fn claim_announcements(wallet_id: String) -> String {
    let manager = try_json!(manager());
    // The claim reads the wallet of the report and nothing else: what
    // the sync found is already in the vault.
    let report = SyncReport {
        wallet_id,
        new_tx_count: 0,
        new_txs: Vec::new(),
        confirmed_txs: Vec::new(),
        balance: Default::default(),
        tip_height: 0,
        took_ms: 0,
        backend: String::new(),
    };
    reply(manager.claim_announcements(&report).await)
}

/// What a batch of announced transactions amounts to, as notifications
/// ready to post: their title, their text, and the payment and wallet
/// each is about. The core composes the words, the same as the desktop
/// app's, and counts them against the budget it keeps for the whole
/// process, twenty a minute: the screens, Live and the periodic task
/// draw on the same one. `txs_json` is a `Vec<LiveTx>`, as
/// [`claim_announcements`] and [`live_run`] hand them out; `context_json`
/// a `notice::Context`: the wallet names, the unit, the mask and the
/// choice of details. Returns a serialized `Vec<Notice>`. Ask only for
/// what is about to be posted: what comes back has been counted.
pub async fn live_notices(txs_json: String, context_json: String) -> String {
    let txs: Vec<LiveTx> = try_json!(from_json(&txs_json, "announced transactions"));
    let context: notice::Context = try_json!(from_json(&context_json, "notice context"));
    let manager = try_json!(manager());
    to_json(&manager.notices_of(txs, &context).await)
}

/// Whether anything this app sends has to go through Tor.
pub async fn uses_tor() -> String {
    let manager = try_json!(manager());
    to_json(&manager.uses_tor().await)
}

// --- price and updates -------------------------------------------------

/// Parses one serde snake_case enum value from its string spelling.
fn parse_variant<T: serde::de::DeserializeOwned>(
    name: &str,
    kind: &'static str,
) -> Result<T, String> {
    serde_json::from_value(serde_json::Value::String(name.to_owned()))
        .map_err(|_| error_json("bad_json", format!("unknown {kind} `{name}`")))
}

/// The currencies and price sources the settings offer, and how often
/// the price is asked. Returns a serialized `PriceTable`: a fixed
/// table, which only changes with the core.
pub async fn price_table() -> String {
    to_json(&gerfaut_core::price::price_table())
}

/// Reads the current BTC price, in the currency and from the source of
/// the preferences. Returns a `PriceReading`: the quote, fresh or kept
/// while the source fails, and the trouble when there is one.
///
/// Through the manager, so the request takes the route the syncs take:
/// with a .onion node on any network it goes through Tor, and with Tor
/// out of reach it does not go at all and the reading says `tor`. A
/// source that fails is in the reading too, never an error: only an
/// internal failure or a pair the core refuses come back as one.
pub async fn fetch_price() -> String {
    let manager = try_json!(manager());
    reply(manager.fetch_price().await)
}

/// [`fetch_price`] at a person's request, the "Try again" of the
/// settings: the source is asked now, unless it asked for the wait
/// itself. Returns a `PriceReading`.
pub async fn retry_price() -> String {
    let manager = try_json!(manager());
    reply(manager.retry_price().await)
}

/// The file of the site this build reads its latest release from.
const UPDATE_FEED: gerfaut_core::updates::ReleaseFeed = gerfaut_core::updates::ReleaseFeed::Android;

/// What to say about releases to someone running `current_version`, as
/// the core decides it from what the vault keeps. Reads only. Returns a
/// serialized `UpdateStatus`.
pub async fn update_status(current_version: String) -> String {
    let manager = try_json!(manager());
    to_json(&manager.update_status(&current_version).await)
}

/// The wallets came on screen, unlocked and not disguised: the core
/// asks for the latest release if a check is due, at most once a day,
/// and says what to announce. Returns a serialized `UpdateStatus`.
pub async fn update_session(current_version: String) -> String {
    let manager = try_json!(manager());
    to_json(&manager.update_session(UPDATE_FEED, &current_version).await)
}

/// Checks the latest published release now, due or not. Returns a
/// serialized `UpdateStatus`.
///
/// Through the manager, so the request takes the route the syncs take:
/// with an onion backend it goes through Tor, and with Tor out of reach
/// it does not go at all and comes back as `tor`.
pub async fn check_update(current_version: String) -> String {
    let manager = try_json!(manager());
    reply(manager.check_update(UPDATE_FEED, &current_version).await)
}

/// Closes the notice on the release it announced.
pub async fn dismiss_update(version: String) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.dismiss_update(&version).await)
}

/// Turns the daily check on or off.
pub async fn set_update_automatic(automatic: bool) -> String {
    let manager = try_json!(manager());
    reply_ok(manager.set_update_automatic(automatic).await)
}

#[cfg(test)]
mod tests {
    use super::*;
    use gerfaut_core::manager::WalletSyncState;
    use serde_json::Value;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn payload(error: &CoreError) -> Value {
        serde_json::from_str(&core_error_json(error)).expect("the payload is JSON")
    }

    /// A stream function that panics still puts down what it holds
    /// (the live watch, its hold, the screens' word that it stopped),
    /// and the panic still goes on to the boundary, where the Dart side
    /// turns it into a failure it can say.
    #[tokio::test]
    async fn a_panic_puts_the_watch_down_before_it_goes_on() {
        let put_down = std::sync::atomic::AtomicBool::new(false);
        let outcome = AssertUnwindSafe(then_always(
            async {
                panic!("a simulated panic of the watch");
            },
            async { put_down.store(true, Ordering::SeqCst) },
        ))
        .catch_unwind()
        .await;
        assert!(outcome.is_err(), "the panic goes on to the boundary");
        assert!(
            put_down.load(Ordering::SeqCst),
            "the watch was put down first"
        );

        let calm = then_always(async { 7 }, async {}).await;
        assert_eq!(calm, 7);
    }

    fn sync_of(wallet_id: &str, state: WalletSyncState) -> WalletSync {
        WalletSync {
            wallet_id: wallet_id.to_owned(),
            state,
        }
    }

    /// A listener of the sync changes that falls behind is not left
    /// with a wallet syncing that no longer is: it is sent where every
    /// wallet stands now, in place of what it lost, and the changes go
    /// on after that until they end.
    #[tokio::test]
    async fn a_lagging_listener_of_the_sync_changes_is_told_where_each_wallet_stands() {
        let (changes, listener) = broadcast::channel(1);
        changes
            .send(sync_of("w1", WalletSyncState::Syncing))
            .unwrap();
        changes.send(sync_of("w1", WalletSyncState::Idle)).unwrap();
        let mut sent = Vec::new();
        let now = vec![
            sync_of("w1", WalletSyncState::Idle),
            sync_of("w2", WalletSyncState::Syncing),
        ];
        let forwarding = forward_sync_changes(
            listener,
            || async { now.clone() },
            |payload| {
                sent.push(serde_json::from_str::<Value>(&payload).unwrap());
                true
            },
        );
        // Every change sent is in the channel's hands before it closes.
        drop(changes);
        forwarding.await;
        let now = [
            json!({ "wallet_id": "w1", "state": "idle" }),
            json!({ "wallet_id": "w2", "state": "syncing" }),
        ];
        // Where each wallet stands as the listener comes, again for
        // what it lost, then the change it did not lose.
        let expected: Vec<Value> = now
            .iter()
            .chain(now.iter())
            .cloned()
            .chain([json!({ "wallet_id": "w1", "state": "idle" })])
            .collect();
        assert_eq!(sent, expected);
    }

    /// A listener that went away ends the forwarding at the next change,
    /// rather than keep a subscription for nobody.
    #[tokio::test]
    async fn the_sync_changes_end_with_their_listener() {
        let (changes, listener) = broadcast::channel(8);
        changes
            .send(sync_of("w1", WalletSyncState::Syncing))
            .unwrap();
        changes.send(sync_of("w1", WalletSyncState::Idle)).unwrap();
        let mut tries = 0;
        forward_sync_changes(
            listener,
            || async { Vec::new() },
            |_| {
                tries += 1;
                false
            },
        )
        .await;
        assert_eq!(tries, 1);
        // Still open on the core's side: the end was the listener's.
        assert_eq!(changes.receiver_count(), 0);
    }

    /// A frame of a multi-part UR announcing `total` parts.
    fn frame_of(total: u64) -> String {
        format!(
            "ur:bytes/{}-{total}/lpadascfadaxcywenbpljkhdcahkadaemej",
            total + 1
        )
    }

    fn kind_of(payload: &str) -> Value {
        serde_json::from_str::<Value>(payload).expect("JSON")["error"]["kind"].clone()
    }

    /// One frame announcing four billion parts would make the decoder
    /// ask for tens of gigabytes, and the app would die on the spot.
    /// The core turns away any count past the 5,000 parts it reads,
    /// before it decodes a thing, and the refusal reaches the screens
    /// under a kind of its own, wherever the frame was handed over.
    #[tokio::test]
    async fn a_frame_announcing_too_many_parts_reaches_the_screens_by_name() {
        for total in [5_001, 10_001, 4_294_967_294] {
            let hostile = frame_of(total);
            let alone = serde_json::to_string(&[&hostile]).unwrap();
            assert_eq!(kind_of(&assemble_qr(alone).await), "too_many_parts");
            assert_eq!(
                kind_of(&parse_input(hostile.clone(), None).await),
                "too_many_parts"
            );
            assert_eq!(
                kind_of(&parse_input_with_options(hostile.to_uppercase(), "{}".into()).await),
                "too_many_parts"
            );
        }
        // Among the frames of an honest scan it is passed over, and the
        // scan goes on.
        let frames = serde_json::to_string(&[
            "ur:bytes/1-2/lpadaocfadaxcywenbpljkhdcahkadaemej".to_owned(),
            frame_of(4_294_967_294),
        ])
        .unwrap();
        let progress: Value = serde_json::from_str(&assemble_qr(frames).await).unwrap();
        assert!(progress.get("error").is_none(), "{progress}");
        assert_eq!(progress["total"], 2);

        // Frame by frame, in a scan the core holds, the same.
        let scan = open_qr_scan();
        assert_eq!(
            kind_of(&push_qr_frame(scan, frame_of(5_001))),
            "too_many_parts"
        );
        let first = "ur:bytes/1-2/lpadaocfadaxcywenbpljkhdcahkadaemej".to_owned();
        let progress: Value = serde_json::from_str(&push_qr_frame(scan, first)).unwrap();
        assert_eq!(progress["total"], 2);
        let progress: Value =
            serde_json::from_str(&push_qr_frame(scan, frame_of(4_294_967_294))).unwrap();
        assert!(progress.get("error").is_none(), "{progress}");
        assert_eq!(progress["total"], 2);
        close_qr_scan(scan);
        assert_eq!(
            kind_of(&push_qr_frame(scan, frame_of(5_001))),
            "invalid_input"
        );
    }

    /// A release build writes nothing to logcat: what the Electrum
    /// client traces is every script and transaction of every wallet.
    /// A debug build keeps the traces a developer reads.
    #[test]
    fn a_release_build_logs_nothing() {
        assert_eq!(console_log_level(false), None);
        assert_eq!(console_log_level(true), Some(log::LevelFilter::Trace));
    }

    /// What the app sends for the words of a notification is read
    /// strictly, before anything is composed: a context that does not
    /// say whether the wallet and the amount may show is refused, never
    /// taken for one that may say everything.
    #[tokio::test]
    async fn the_words_of_a_notification_are_asked_with_the_whole_context() {
        let txs = r#"[{"wallet_id":"w1","txid":"aa","net_sats":1000,"stage":"mempool"}]"#;
        let partial = r#"{"names":{},"unit":"btc","masked":false}"#;
        let whole = r#"{"names":{},"unit":"btc","masked":false,"details":true}"#;
        assert_eq!(
            kind_of(&live_notices(txs.into(), partial.into()).await),
            "bad_json"
        );
        assert_eq!(
            kind_of(&live_notices("[{}]".into(), whole.into()).await),
            "bad_json"
        );
    }

    /// A failure crosses in the form the core writes down for both
    /// bridges, `CoreError.json` of its reference files in the
    /// gerfaut-core checkout beside this repository: the code as `kind`
    /// and the error's words as `message`, nothing else.
    #[test]
    fn a_failure_crosses_in_the_form_the_core_writes_down() {
        let path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../gerfaut-core/tests/bridge/CoreError.json"
        );
        let text = std::fs::read_to_string(path).expect("gerfaut-core beside this repository");
        let cases: Value = serde_json::from_str(&text).expect("the reference file is JSON");
        let keys = |value: &Value| -> Vec<String> {
            let mut keys: Vec<String> = value
                .as_object()
                .expect("an object")
                .keys()
                .cloned()
                .collect();
            keys.sort();
            keys
        };
        let sent = payload(&CoreError::WalletNotFound("w1".to_owned()));
        let case = &cases["wallet_not_found"];
        assert_eq!(keys(&sent), ["error"]);
        assert_eq!(keys(&sent["error"]), keys(case));
        assert_eq!(sent["error"]["kind"], case["kind"]);
    }

    /// What Android posts when the core cannot put a batch into words is
    /// the core's own line for "more is waiting", word for word. The
    /// Dart tests read the app's constants against this reference file;
    /// this test reads the file against the core, so a line the core
    /// rewords fails here first.
    #[test]
    fn the_fallback_notices_are_the_cores_words() {
        let reference: Value =
            serde_json::from_str(include_str!("../../../test/fixtures/fallback_notices.json"))
                .expect("the reference reads as JSON");
        let line = |body: &str, kind: notice::NoticeKind| notice::Notice {
            title: notice::APP_TITLE.to_owned(),
            body: body.to_owned(),
            kind,
            id: None,
            wallet_id: None,
            opened: Vec::new(),
            behind: 0,
        };
        let cores = vec![
            line(notice::MORE_TRANSACTIONS, notice::NoticeKind::Transaction),
            line(notice::MORE_DROPPED, notice::NoticeKind::Dropped),
        ];
        assert_eq!(reference, serde_json::to_value(cores).unwrap());
    }

    /// The kind a screen reads is the core's code, unchanged, with the
    /// core's words beside it. A vault another open holds is its own
    /// kind, a healthy vault no screen may take for one that cannot be
    /// opened; a wrong password, a file that is not a backup and one a
    /// newer Gerfaut wrote are three, so the restore screen says "wrong
    /// password" for the first and for nothing else.
    #[test]
    fn the_core_code_goes_through_as_the_kind() {
        use gerfaut_core::error::VaultError;

        let relayed = |error: CoreError| {
            let sent = payload(&error);
            assert_eq!(sent["error"]["kind"], error.code().as_str());
            assert_eq!(sent["error"]["message"], error.to_string());
            sent["error"]["kind"].as_str().unwrap().to_owned()
        };
        assert_eq!(
            relayed(CoreError::Vault(VaultError::AlreadyOpen)),
            "vault_in_use"
        );
        assert_eq!(
            relayed(CoreError::Vault(VaultError::Kdf("no memory".into()))),
            "vault"
        );
        assert_eq!(
            relayed(CoreError::Vault(VaultError::WrongKeyOrCorrupted)),
            "wrong_key"
        );
        assert_eq!(
            relayed(CoreError::UnreadableBackup(
                "this is not a Gerfaut backup".into()
            )),
            "unreadable_backup"
        );
        assert_eq!(
            relayed(CoreError::NewerBackup(
                "this backup was written by a newer Gerfaut (backup version 2)".into()
            )),
            "newer_format"
        );
        assert_eq!(relayed(CoreError::TooManyParts(6_000)), "too_many_parts");
    }

    /// The isolates of the app call `init_manager` together at a cold
    /// start: every one of them gets the manager, none `vault_in_use`,
    /// and the vault is opened once, so a second opener is still kept
    /// out.
    #[test]
    fn isolates_opening_the_vault_together_share_one_manager() {
        let dir = std::env::temp_dir().join(format!(
            "gerfaut-mobile-init-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let key_hex = "07".repeat(32);
        let start = std::sync::Arc::new(std::sync::Barrier::new(8));
        let callers: Vec<_> = (0..8)
            .map(|_| {
                let (dir, key_hex, start) = (dir.clone(), key_hex.clone(), start.clone());
                std::thread::spawn(move || {
                    let runtime = tokio::runtime::Builder::new_current_thread()
                        .build()
                        .unwrap();
                    start.wait();
                    runtime.block_on(init_manager(dir.to_string_lossy().into_owned(), key_hex))
                })
            })
            .collect();
        for caller in callers {
            let answer: Value = serde_json::from_str(&caller.join().unwrap()).unwrap();
            assert_eq!(answer, json!({ "ok": true }), "{answer}");
        }
        let second = WalletManager::open(&dir, VaultKey::Raw([7u8; 32]))
            .err()
            .expect("the vault is held");
        assert_eq!(payload(&second)["error"]["kind"], "vault_in_use");
        // The manager stays open for the process, so a system that keeps
        // open files in place may refuse: the folder is left then.
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Isolates that find no vault together on a first launch are all
    /// handed the one key, and it is a key: 64 hex characters.
    #[test]
    fn isolates_drawing_a_key_together_get_the_same_one() {
        let start = std::sync::Arc::new(std::sync::Barrier::new(8));
        let callers: Vec<_> = (0..8)
            .map(|_| {
                let start = start.clone();
                std::thread::spawn(move || {
                    let runtime = tokio::runtime::Builder::new_current_thread()
                        .build()
                        .unwrap();
                    start.wait();
                    runtime.block_on(fresh_vault_key())
                })
            })
            .collect();
        let keys: Vec<String> = callers
            .into_iter()
            .map(|caller| {
                let answer: Value = serde_json::from_str(&caller.join().unwrap()).unwrap();
                answer["key"].as_str().expect("a key").to_owned()
            })
            .collect();
        assert!(decode_key(&keys[0]).is_ok(), "{}", keys[0]);
        assert!(keys.iter().all(|key| key == &keys[0]), "{keys:?}");
    }

    // --- the diagnostics ---------------------------------------------------

    /// The public BIP-32 test vectors the core tests with.
    const XPUB: &str = "xpub661MyMwAqRbcFtXgS5sYJABqqG9YLmC4Q1Rdap9gSE8NqtwybGhePY2gZ29ESFjqJoCu1Rupje8YtGqsefD265TMg7usUDFdp6W1EGMcet8";
    const XPUB_B: &str = "xpub68Gmy5EdvgibQVfPdqkBBCHxA5htiqg55crXYuXoQRKfDBFA1WEjWgP6LHhwBZeNK1VTsfTFUHCdrfp1bgwQ9xv5ski8PX9rL2dZXvgGDnw";
    const XPUB_C: &str = "xpub6ASuArnXKPbfEwhqN6e3mwBcDTgzisQN1wXN9BJcM47sSikHjJf3UFHKkNAWbWMiGj7Wf5uMash7SyYq527Hqck2AxYysAA7xmALppuCkwQ";
    const ADDRESS: &str = "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq";
    const TXID: &str = "4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b";
    /// An onion host of the right length, every letter of it a secret.
    const ONION: &str = "qzv6lrdk2mnyh4wecbt7jxpsfa5gu3oiqzv6lrdk2mnyh4wecbt7jxps.onion";
    const PORT: &str = "50002";

    /// Fails when [text] holds any of [secrets], or any eight characters
    /// in a row of one: a truncated key is still a key.
    fn assert_absent(secrets: &[String], text: &str) {
        for secret in secrets {
            let chars: Vec<char> = secret.chars().collect();
            let width = chars.len().min(8);
            for window in chars.windows(width) {
                let piece: String = window.iter().collect();
                assert!(
                    !text.contains(&piece),
                    "{piece:?}, from {secret:?}, is in the diagnostics:\n{text}"
                );
            }
        }
    }

    /// A vault on mainnet watching a single key, a multisig and an
    /// address under telling names, an onion node of one's own, a system
    /// Tor at an address nothing answers, and failures that quote all of
    /// it, crossing the bridge the way every failure does: the text the
    /// bridge hands the screens holds none of it, not even eight
    /// characters of it, and still counts the failures.
    #[tokio::test]
    async fn the_diagnostics_name_nothing_the_vault_holds() {
        let dir = std::env::temp_dir().join(format!(
            "gm-vault-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let manager = WalletManager::open(&dir, VaultKey::Raw([9u8; 32])).unwrap();
        manager.set_active_network(Network::Mainnet).await.unwrap();

        let single = format!("wpkh({XPUB}/<0;1>/*)");
        let multisig = format!("wsh(sortedmulti(2,{XPUB}/0/*,{XPUB_B}/0/*,{XPUB_C}/0/*))");
        let names = [
            "Grandma's stash",
            "Qx7 cold storage vault",
            "Rent from Bobby",
        ];
        let mut ids = Vec::new();
        for (name, input) in [
            (names[0], single.as_str()),
            (names[1], multisig.as_str()),
            (names[2], ADDRESS),
        ] {
            let parsed = gerfaut_core::input::parse_input(input).unwrap();
            let meta = manager
                .add_wallet(name, &parsed, Network::Mainnet)
                .await
                .unwrap();
            ids.push(meta.id);
        }
        // A port nothing listens on: the proxy is never reached.
        let proxy = {
            let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
            listener.local_addr().unwrap().to_string()
        };
        manager
            .set_tor_settings(TorSettings {
                mode: gerfaut_core::chain::tor::TorMode::System,
                socks_proxy: Some(proxy.clone()),
            })
            .await
            .unwrap();
        let server = format!("ssl://{ONION}:{PORT}");
        manager
            .set_backend(
                Network::Mainnet,
                BackendConfig::CustomElectrum {
                    url: server.clone(),
                    own_node: true,
                },
            )
            .await
            .unwrap();

        // Failures the core really returns, then failures that quote
        // everything at once, all through the bridge's one conversion.
        let mut sent = Vec::new();
        if let Err(error) = manager.sync_wallet(&ids[0]).await {
            sent.push(core_error_json(&error));
        }
        let parsed = gerfaut_core::input::parse_input(&single).unwrap();
        if let Err(error) = manager
            .add_wallet(names[0], &parsed, Network::Mainnet)
            .await
        {
            sent.push(core_error_json(&error));
        }
        for error in [
            CoreError::Sync {
                backend: server.clone(),
                detail: format!("{ADDRESS} {TXID} unknown to {ONION}"),
            },
            CoreError::Tor(format!("no proxy answers at {proxy}")),
            CoreError::DuplicateWallet(names[1].to_owned()),
            CoreError::InvalidInput {
                kind: "descriptor",
                detail: format!("{multisig} is not {single}"),
            },
            CoreError::Broadcast {
                backend: ONION.to_owned(),
                detail: format!("{TXID} pays 21000000 sats to {ADDRESS}"),
            },
        ] {
            sent.push(core_error_json(&error));
        }
        // The trap is set: the screens still get the failures whole.
        assert!(
            sent.iter().any(|payload| payload.contains(ADDRESS)),
            "{sent:?}"
        );

        let context = json!({
            "app_version": "0.1.1",
            "language": "fr-FR",
        })
        .to_string();
        let answer: Value = serde_json::from_str(&diagnostic_of(&manager, &context).await).unwrap();
        let text = answer["text"].as_str().expect("a text").to_owned();

        let mut secrets: Vec<String> = vec![
            // The region of the locale: only the language goes through.
            "fr-FR".into(),
            XPUB.into(),
            XPUB_B.into(),
            XPUB_C.into(),
            single,
            multisig,
            ADDRESS.into(),
            TXID.into(),
            ONION.into(),
            format!(":{PORT}"),
            server,
            proxy,
            "21000000".into(),
            dir.display().to_string(),
            // The words of the messages themselves.
            "unknown to".into(),
            "no proxy answers".into(),
            "already exists".into(),
            "is not wpkh".into(),
        ];
        secrets.extend(names.iter().map(|name| name.to_string()));
        secrets.extend(ids);
        if let Some(user) = std::env::var("USER").ok().filter(|user| user.len() >= 4) {
            secrets.push(user);
        }
        assert_absent(&secrets, &text);

        // What it does say: the shape of things, and the failures by
        // their code.
        assert!(text.starts_with("Gerfaut diagnostics\n"), "{text}");
        // The platform is the core's to read, from the system it runs on.
        assert!(text.contains("App: 0.1.1 ("), "{text}");
        assert!(text.contains("Language: fr\n"), "{text}");
        assert!(text.contains("Connection: own node (Electrum)"), "{text}");
        assert!(text.contains("Wallets: 3"), "{text}");
        assert!(text.contains("broadcast/broadcast"), "{text}");
        drop(manager);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A context that does not read is refused in the bridge's own form,
    /// and nothing of it is echoed back.
    #[tokio::test]
    async fn a_context_that_does_not_read_is_refused() {
        let dir = std::env::temp_dir().join(format!(
            "gm-refused-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let manager = WalletManager::open(&dir, VaultKey::Raw([5u8; 32])).unwrap();
        let answer: Value =
            serde_json::from_str(&diagnostic_of(&manager, r#"{"app_version":"0.1.1"}"#).await)
                .unwrap();
        assert_eq!(answer["error"]["kind"], "bad_json", "{answer}");
        drop(manager);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
