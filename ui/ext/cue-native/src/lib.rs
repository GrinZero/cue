//! `cue-native`: Single-process Native Shell (NSH) native module for Cue.
//! Statically links Swift `libCueCore.a` on macOS (zero HTTP ports, zero sidecar subprocesses)
//! and provides a deterministic in-memory backend for headless `nsh test` runs.

#[cfg(target_os = "macos")]
mod drag_badge;
mod fake;
mod ffi;
mod types;
#[cfg(target_os = "macos")]
mod window_probe;

use std::{
    cell::RefCell,
    ffi::c_void,
    rc::Rc,
    sync::{
        OnceLock,
        atomic::{AtomicBool, Ordering},
    },
};

use nsh_core::prelude::*;
use tokio::sync::{broadcast, oneshot, watch};

pub use crate::types::*;

/// Trained `VCM1-INT8` phoneme neural weights embedded directly into the single binary (~137 KiB).
const EMBEDDED_MODEL_BYTES: &[u8] = include_bytes!(env!("CUE_MODEL_BIN_PATH"));

struct EventHub {
    latest_snapshot: watch::Sender<Option<CueEvent>>,
    actions: broadcast::Sender<CueEvent>,
}

static EVENT_HUB: OnceLock<EventHub> = OnceLock::new();
static FAKE_BACKEND: OnceLock<fake::FakeBackend> = OnceLock::new();
static USE_FAKE: AtomicBool = AtomicBool::new(false);

fn event_hub() -> &'static EventHub {
    EVENT_HUB.get_or_init(|| {
        let (latest_snapshot, _rx) = watch::channel(None);
        let (actions, _arx) = broadcast::channel(64);
        EventHub {
            latest_snapshot,
            actions,
        }
    })
}

fn fake_backend() -> &'static fake::FakeBackend {
    FAKE_BACKEND.get_or_init(|| fake::FakeBackend::new(EMBEDDED_MODEL_BYTES.len() as u32))
}

fn should_use_fake(explicit: Option<bool>) -> bool {
    if !cfg!(target_os = "macos") {
        return true;
    }
    if let Some(flag) = explicit {
        return flag;
    }
    if USE_FAKE.load(Ordering::Acquire) {
        return true;
    }
    std::env::var("CUE_FAKE_BACKEND")
        .map(|v| v == "1" || v.eq_ignore_ascii_case("true"))
        .unwrap_or(false)
}

fn publish_event(event: CueEvent) {
    let hub = event_hub();
    if event.kind == "snapshot" {
        let _ = hub.latest_snapshot.send(Some(event));
    } else {
        let _ = hub.actions.send(event);
    }
}

/// C ABI callback invoked from Swift `CueRuntime`. Copies borrowed bytes synchronously
/// and forwards owned events into thread-safe Rust channels.
unsafe extern "C" fn on_swift_event(ptr: *const u8, len: usize, _ctx: *mut c_void) {
    if ptr.is_null() || len == 0 || len > 4 * 1024 * 1024 {
        return;
    }
    let bytes = unsafe { std::slice::from_raw_parts(ptr, len) };
    if let Ok(event) = serde_json::from_slice::<CueEvent>(bytes) {
        publish_event(event);
    }
}

async fn run_blocking<T, F>(task: F) -> Result<T, String>
where
    T: Send + 'static,
    F: FnOnce() -> Result<T, String> + Send + 'static,
{
    let (tx, rx) = oneshot::channel();
    std::thread::spawn(move || {
        let _ = tx.send(task());
    });
    rx.await.unwrap_or_else(|_| Err("native worker cancelled".into()))
}

async fn swift_request_json<Req, Resp>(op: &'static str, req: &Req) -> Result<Resp, String>
where
    Req: serde::Serialize,
    Resp: serde::de::DeserializeOwned + Send + 'static,
{
    let payload = serde_json::to_vec(req).map_err(|e| format!("encode {op}: {e}"))?;
    run_blocking(move || {
        let raw = ffi::request(op, &payload)?;
        serde_json::from_str::<Resp>(&raw).map_err(|e| format!("decode {op}: {e}"))
    })
    .await
}

/// Process-wide singleton native bridge exposed to NSH TSX as `import { Cue } from "cue-native"`.
#[module]
pub struct Cue;

#[module]
impl Cue {
    /// Idempotently initializes the native Cue runtime (event tap, VCM1 neural net, magnifier, orb).
    pub async fn start(options: Option<StartOptions>) -> Result<CueSnapshot, String> {
        let opts = options.unwrap_or_default();
        if should_use_fake(opts.fake) {
            USE_FAKE.store(true, Ordering::Release);
            let snap = fake_backend().start();
            publish_event(CueEvent {
                kind: "snapshot".into(),
                generation: snap.generation,
                seq: snap.seq,
                snapshot: Some(snap.clone()),
                message: None,
                amber: None,
            });
            return Ok(snap);
        }

        let payload = serde_json::to_vec(&opts).map_err(|e| format!("encode start options: {e}"))?;
        run_blocking(move || {
            ffi::set_event_callback(Some(on_swift_event));
            let raw = ffi::start(&payload, EMBEDDED_MODEL_BYTES)?;
            serde_json::from_str::<CueSnapshot>(&raw).map_err(|e| format!("decode start snapshot: {e}"))
        })
        .await
    }

    /// Returns the latest full runtime snapshot.
    pub async fn snapshot() -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            return Ok(fake_backend().snapshot());
        }
        swift_request_json("snapshot", &serde_json::json!({})).await
    }

    /// Pure on-device VCM1 + MagnifierVoiceIntent simulation (zero keystrokes, zero side effects).
    pub async fn predict(input: PredictInput) -> Result<PredictResult, String> {
        if should_use_fake(None) {
            return Ok(fake_backend().predict(input));
        }
        swift_request_json("predict", &input).await
    }

    /// Toggles the 120Hz optical reading magnifier on/off.
    pub async fn toggle_magnifier() -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().toggle_magnifier();
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("toggle_magnifier", &serde_json::json!({})).await
    }

    /// Toggles pin-in-place mode for the reading magnifier.
    pub async fn toggle_magnifier_pin() -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().toggle_magnifier_pin();
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("toggle_magnifier_pin", &serde_json::json!({})).await
    }

    /// Applies a partial configuration update to the magnifier.
    pub async fn patch_magnifier(patch: MagnifierPatch) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().patch_magnifier(patch);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("patch_magnifier", &patch).await
    }

    /// Applies a named reading-pane footprint preset (`compact`, `balanced`, `large`, `codeStrip`).
    pub async fn apply_magnifier_preset(preset: String) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().apply_preset(&preset);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("apply_magnifier_preset", &serde_json::json!({ "preset": preset })).await
    }

    /// Steps the reading-pane dimensions by `(deltaWidth, deltaHeight)`.
    pub async fn step_magnifier_area(delta_width: f64, delta_height: f64) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().step_area(delta_width, delta_height);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json(
            "step_magnifier_area",
            &serde_json::json!({ "deltaWidth": delta_width, "deltaHeight": delta_height }),
        )
        .await
    }

    /// Sets the reading-pane scale along `[0.0, 1.0]`.
    pub async fn set_magnifier_area_scale(progress: f64) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().set_area_scale(progress);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("set_magnifier_area_scale", &serde_json::json!({ "progress": progress })).await
    }

    /// Steps gentle magnification by `delta` (`1.10x` to `2.20x`).
    pub async fn step_magnifier_zoom(delta: f64) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().step_zoom(delta);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("step_magnifier_zoom", &serde_json::json!({ "delta": delta })).await
    }

    /// Sets the 46pt floating orb display policy (`smartAuto`, `alwaysCompact`, `hidden`).
    pub async fn set_orb_mode(mode: String) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().set_orb_mode(&mode);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("set_orb_mode", &serde_json::json!({ "mode": mode })).await
    }

    /// Briefly previews the 46pt floating orb on screen.
    pub async fn preview_orb() -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            return Ok(fake_backend().snapshot());
        }
        swift_request_json("preview_orb", &serde_json::json!({})).await
    }

    /// Cycles voice core mode: Live -> Preview -> Paused -> Live.
    pub async fn cycle_core_mode() -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().cycle_core_mode();
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("cycle_core_mode", &serde_json::json!({})).await
    }

    /// Applies a partial configuration update to voice/mouse settings.
    pub async fn patch_config(patch: ConfigPatch) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().patch_config(patch);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("patch_config", &patch).await
    }

    /// Enables or disables a semantic voice capability pack (`editing`, `window`, `system`, `optics`).
    pub async fn toggle_voice_pack(pack_id: String) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().toggle_voice_pack(&pack_id);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json("toggle_voice_pack", &serde_json::json!({ "packId": pack_id })).await
    }

    /// Enables or disables a single voice command rule by canonical name.
    pub async fn toggle_command_rule(canonical_name: String) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            let snap = fake_backend().toggle_command_rule(&canonical_name);
            publish_snapshot(&snap);
            return Ok(snap);
        }
        swift_request_json(
            "toggle_command_rule",
            &serde_json::json!({ "canonicalName": canonical_name }),
        )
        .await
    }

    /// Opens the requested macOS privacy pane (`accessibility`, `screen`, `microphone`).
    pub async fn request_permission(kind: String) -> Result<CueSnapshot, String> {
        if should_use_fake(None) {
            return Ok(fake_backend().snapshot());
        }
        swift_request_json("request_permission", &serde_json::json!({ "kind": kind })).await
    }

    /// Fallback visibility sync for the NSH Hub popup alongside the native NSView probe.
    pub fn report_hub_open(open: bool) {
        if !should_use_fake(None) && !open {
            ffi::set_hub_window(0, false);
        }
    }

    /// Returns isolated visual preview overrides when `CUE_NO_TAP=1` or `CUE_TEST_MODE=1`.
    /// Always returns empty overrides in normal production launches.
    pub fn preview_overrides() -> PreviewOverrides {
        let isolated = std::env::var("CUE_NO_TAP").as_deref() == Ok("1")
            || std::env::var("CUE_TEST_MODE").as_deref() == Ok("1");
        if !isolated {
            return PreviewOverrides::default();
        }
        let non_empty = |key: &str| {
            std::env::var(key)
                .ok()
                .map(|v| v.trim().to_string())
                .filter(|v| !v.is_empty())
        };
        PreviewOverrides {
            appearance: non_empty("CUE_PREVIEW_APPEARANCE"),
            missing_permission: non_empty("CUE_PREVIEW_PERM"),
            view: non_empty("CUE_PREVIEW_VIEW"),
        }
    }

    /// Subscribes to native snapshots and UI actions (`orb_clicked`, `hub_toggle`, `hub_close`, `pulse`).
    /// Returns an unsubscribe function that cancels the background listener immediately.
    pub fn on_event(listener: Callback<CueEvent>, cx: CallCx<'_>) -> Stop {
        let held = Rc::new(RefCell::new(Some(listener)));
        let held_task = held.clone();
        let (cancel_tx, mut cancel_rx) = oneshot::channel::<()>();
        let cancel_cell = RefCell::new(Some(cancel_tx));

        cx.start(async move {
            let hub = event_hub();
            let mut snap_rx = hub.latest_snapshot.subscribe();
            let mut act_rx = hub.actions.subscribe();

            if let Some(initial) = snap_rx.borrow_and_update().clone() {
                if let Some(cb) = held_task.borrow().clone() {
                    cb.post(initial);
                }
            }

            loop {
                tokio::select! {
                    biased;
                    _ = &mut cancel_rx => {
                        break;
                    }
                    changed = snap_rx.changed() => {
                        if changed.is_err() {
                            break;
                        }
                        if let Some(ev) = snap_rx.borrow_and_update().clone() {
                            let Some(cb) = held_task.borrow().clone() else { break };
                            cb.post(ev);
                        }
                    }
                    action = act_rx.recv() => {
                        match action {
                            Ok(ev) => {
                                let Some(cb) = held_task.borrow().clone() else { break };
                                cb.post(ev);
                            }
                            Err(broadcast::error::RecvError::Lagged(_)) => {
                                if let Some(cb) = held_task.borrow().clone() {
                                    cb.post(CueEvent {
                                        kind: "resync".into(),
                                        ..Default::default()
                                    });
                                }
                            }
                            Err(broadcast::error::RecvError::Closed) => break,
                        }
                    }
                }
            }
        });

        Stop::new(move || {
            if let Some(tx) = cancel_cell.borrow_mut().take() {
                let _ = tx.send(());
            }
            drop(held.take());
        })
    }

    /// Idempotent bounded shutdown releasing EventTap, ScreenCaptureKit, CADisplayLink, and lock.
    pub async fn shutdown() -> Result<(), String> {
        if should_use_fake(None) {
            fake_backend().shutdown();
            return Ok(());
        }
        run_blocking(move || {
            ffi::set_event_callback(None);
            ffi::shutdown();
            Ok(())
        })
        .await
    }
}

fn publish_snapshot(snap: &CueSnapshot) {
    publish_event(CueEvent {
        kind: "snapshot".into(),
        generation: snap.generation,
        seq: snap.seq,
        snapshot: Some(snap.clone()),
        message: None,
        amber: None,
    });
}

#[native_module("cue-native")]
fn native(registry: &mut Registry) {
    registry.module::<Cue>();
}

#[cfg(target_os = "macos")]
#[native_components(macos)]
fn components(components: &nsh_platform_macos::Components) {
    window_probe::register(components);
    drag_badge::register(components);
}
