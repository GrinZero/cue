//! Deterministic in-memory backend for `nsh test` and non-macOS environments.
//! Never touches hardware, EventTaps, TCC prompts, or disk configs.

use std::sync::Mutex;

use crate::types::*;

pub(crate) struct FakeBackend {
    state: Mutex<FakeState>,
}

struct FakeState {
    generation: u64,
    seq: u64,
    running: bool,
    snapshot: CueSnapshot,
}

impl FakeBackend {
    pub(crate) fn new(model_size_bytes: u32) -> Self {
        let mut snap = default_snapshot(model_size_bytes);
        snap.generation = 1;
        snap.seq = 1;
        Self {
            state: Mutex::new(FakeState {
                generation: 1,
                seq: 1,
                running: false,
                snapshot: snap,
            }),
        }
    }

    pub(crate) fn start(&self) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if !g.running {
            g.running = true;
            g.snapshot.running = true;
            g.snapshot.no_tap_mode = true;
        }
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.generation = g.generation;
        g.snapshot.clone()
    }

    pub(crate) fn snapshot(&self) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn predict(&self, input: PredictInput) -> PredictResult {
        let trimmed = input.text.trim().to_string();
        if trimmed.is_empty() {
            return PredictResult {
                input_text: String::new(),
                canonical_name: "PASS_DICTATION".into(),
                display_name: "静默放行 (普通口述)".into(),
                shortcut: "—".into(),
                confidence: 1.0,
                pass_prob: 1.0,
                ..Default::default()
            };
        }
        let g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        let pack_enabled = |id: &str| {
            g.snapshot
                .voice_packs
                .iter()
                .find(|p| p.id == id)
                .map(|p| p.enabled)
                .unwrap_or(true)
        };
        let feature_on = g.snapshot.magnifier.feature_enabled;
        let optics_pack_on = pack_enabled("optics");
        let optics_on = feature_on && optics_pack_on;
        let window_on = pack_enabled("window");
        let system_on = pack_enabled("system");
        let editing_on = pack_enabled("editing");
        drop(g);

        if trimmed.contains("放大镜") || trimmed.contains("大屏模式") {
            let reject = if !feature_on {
                Some("magnifier_feature_disabled".into())
            } else if !optics_pack_on {
                Some("pack_disabled:optics".into())
            } else {
                None
            };
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: true,
                canonical_name: if optics_on { "MAGNIFIER_ON".into() } else { "PASS_DICTATION".into() },
                display_name: if optics_on { "开启视窗".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if optics_on { "⌥⌘Z".into() } else { "—".into() },
                confidence: 0.97,
                pass_prob: 0.03,
                phonemes: vec!["f".into(), "ang".into(), "d".into(), "a".into()],
                latency_ms: 0.12,
                guardrail_rejection: reject,
                rule_disabled: !optics_on,
                would_execute: optics_on,
                top3: vec![PredictTopItem {
                    canonical_name: "MAGNIFIER_ON".into(),
                    display_name: "开启视窗".into(),
                    shortcut: "⌥⌘Z".into(),
                    prob: 0.97,
                }],
            };
        }
        if trimmed.contains("新建标签") {
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: false,
                canonical_name: if window_on { "NEW_TAB".into() } else { "PASS_DICTATION".into() },
                display_name: if window_on { "新建标签".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if window_on { "⌘T".into() } else { "—".into() },
                confidence: 0.96,
                pass_prob: 0.04,
                phonemes: vec!["x".into(), "in".into(), "j".into(), "ian".into()],
                latency_ms: 0.12,
                guardrail_rejection: if window_on { None } else { Some("pack_disabled:window".into()) },
                rule_disabled: !window_on,
                would_execute: window_on,
                top3: vec![PredictTopItem {
                    canonical_name: "NEW_TAB".into(),
                    display_name: "新建标签".into(),
                    shortcut: "⌘T".into(),
                    prob: 0.96,
                }],
            };
        }
        if trimmed.contains("刷新") {
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: false,
                canonical_name: if window_on { "REFRESH_PAGE".into() } else { "PASS_DICTATION".into() },
                display_name: if window_on { "刷新页面".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if window_on { "⌘R".into() } else { "—".into() },
                confidence: 0.96,
                pass_prob: 0.04,
                phonemes: vec!["sh".into(), "ua".into(), "x".into(), "in".into()],
                latency_ms: 0.12,
                guardrail_rejection: if window_on { None } else { Some("pack_disabled:window".into()) },
                rule_disabled: !window_on,
                would_execute: window_on,
                top3: vec![PredictTopItem {
                    canonical_name: "REFRESH_PAGE".into(),
                    display_name: "刷新页面".into(),
                    shortcut: "⌘R".into(),
                    prob: 0.96,
                }],
            };
        }
        if trimmed.contains("聚焦") {
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: false,
                canonical_name: if system_on { "SPOTLIGHT".into() } else { "PASS_DICTATION".into() },
                display_name: if system_on { "聚焦搜索".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if system_on { "⌘Space".into() } else { "—".into() },
                confidence: 0.96,
                pass_prob: 0.04,
                phonemes: vec!["j".into(), "u".into(), "j".into(), "iao".into()],
                latency_ms: 0.12,
                guardrail_rejection: if system_on { None } else { Some("pack_disabled:system".into()) },
                rule_disabled: !system_on,
                would_execute: system_on,
                top3: vec![PredictTopItem {
                    canonical_name: "SPOTLIGHT".into(),
                    display_name: "聚焦搜索".into(),
                    shortcut: "⌘Space".into(),
                    prob: 0.96,
                }],
            };
        }
        if trimmed.contains("全选复制") {
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: false,
                canonical_name: if editing_on { "COPY_ALL".into() } else { "PASS_DICTATION".into() },
                display_name: if editing_on { "全选复制".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if editing_on { "⌘A+⌘C".into() } else { "—".into() },
                confidence: 0.96,
                pass_prob: 0.04,
                phonemes: vec!["q".into(), "uan".into(), "x".into(), "uan".into()],
                latency_ms: 0.12,
                guardrail_rejection: if editing_on { None } else { Some("pack_disabled:editing".into()) },
                rule_disabled: !editing_on,
                would_execute: editing_on,
                top3: vec![PredictTopItem {
                    canonical_name: "COPY_ALL".into(),
                    display_name: "全选复制".into(),
                    shortcut: "⌘A+⌘C".into(),
                    prob: 0.96,
                }],
            };
        }
        if trimmed.contains("贴一下") || trimmed.contains("粘贴") {
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: false,
                canonical_name: if editing_on { "PASTE".into() } else { "PASS_DICTATION".into() },
                display_name: if editing_on { "粘贴".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if editing_on { "⌘V".into() } else { "—".into() },
                confidence: 0.97,
                pass_prob: 0.01,
                phonemes: vec!["zh".into(), "an".into(), "t".into(), "ie".into()],
                latency_ms: 0.38,
                guardrail_rejection: if editing_on { None } else { Some("pack_disabled:editing".into()) },
                rule_disabled: !editing_on,
                would_execute: editing_on,
                top3: vec![PredictTopItem {
                    canonical_name: "PASTE".into(),
                    display_name: "粘贴".into(),
                    shortcut: "⌘V".into(),
                    prob: 0.97,
                }],
            };
        }
        if trimmed.contains("钉在屏幕上") || trimmed.contains("贴图") {
            return PredictResult {
                input_text: trimmed,
                is_magnifier_intent: false,
                canonical_name: if system_on { "PIN_IMAGE".into() } else { "PASS_DICTATION".into() },
                display_name: if system_on { "贴图".into() } else { "静默放行 (普通口述)".into() },
                shortcut: if system_on { "F3".into() } else { "—".into() },
                confidence: 0.96,
                pass_prob: 0.02,
                phonemes: vec!["t".into(), "ie".into(), "t".into(), "u".into()],
                latency_ms: 0.41,
                guardrail_rejection: if system_on { None } else { Some("pack_disabled:system".into()) },
                rule_disabled: !system_on,
                would_execute: system_on,
                top3: vec![PredictTopItem {
                    canonical_name: "PIN_IMAGE".into(),
                    display_name: "贴图".into(),
                    shortcut: "F3".into(),
                    prob: 0.96,
                }],
            };
        }
        PredictResult {
            input_text: trimmed,
            canonical_name: "PASS_DICTATION".into(),
            display_name: "静默放行 (普通口述)".into(),
            shortcut: "—".into(),
            confidence: 0.98,
            pass_prob: 0.98,
            phonemes: vec!["p".into(), "u".into(), "t".into(), "ong".into()],
            latency_ms: 0.35,
            would_execute: false,
            top3: vec![PredictTopItem {
                canonical_name: "PASS_DICTATION".into(),
                display_name: "静默放行 (普通口述)".into(),
                shortcut: "—".into(),
                prob: 0.98,
            }],
            ..Default::default()
        }
    }

    pub(crate) fn toggle_magnifier(&self) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if !g.snapshot.magnifier.feature_enabled {
            g.snapshot.magnifier.enabled = false;
            g.snapshot.magnifier.pinned = false;
            g.snapshot.magnifier.lens_visible = false;
            g.snapshot.magnifier.target_fps = 0;
            g.snapshot.magnifier.refresh_tier = "休眠 0Hz".into();
            g.seq += 1;
            g.snapshot.seq = g.seq;
            return g.snapshot.clone();
        }
        g.snapshot.magnifier.enabled = !g.snapshot.magnifier.enabled;
        g.snapshot.magnifier.lens_visible = g.snapshot.magnifier.enabled;
        g.snapshot.magnifier.target_fps = if g.snapshot.magnifier.enabled { 120 } else { 0 };
        g.snapshot.magnifier.refresh_tier = if g.snapshot.magnifier.enabled {
            "活跃跟随 120Hz".into()
        } else {
            "休眠 0Hz".into()
        };
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn toggle_magnifier_pin(&self) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if !g.snapshot.magnifier.feature_enabled {
            g.snapshot.magnifier.pinned = false;
            g.snapshot.magnifier.enabled = false;
            g.snapshot.magnifier.lens_visible = false;
            g.seq += 1;
            g.snapshot.seq = g.seq;
            return g.snapshot.clone();
        }
        g.snapshot.magnifier.pinned = !g.snapshot.magnifier.pinned;
        if g.snapshot.magnifier.pinned {
            g.snapshot.magnifier.enabled = true;
            g.snapshot.magnifier.lens_visible = true;
        }
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn patch_magnifier(&self, patch: MagnifierPatch) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        let m = &mut g.snapshot.magnifier;
        if let Some(v) = patch.feature_enabled {
            m.feature_enabled = v;
            if !v {
                m.enabled = false;
                m.pinned = false;
                m.lens_visible = false;
                m.target_fps = 0;
                m.refresh_tier = "休眠 0Hz".into();
            }
        }
        if let Some(v) = patch.enabled {
            let eff = m.feature_enabled && v;
            m.enabled = eff;
            m.lens_visible = eff;
            m.target_fps = if eff { 120 } else { 0 };
            m.refresh_tier = if eff {
                "活跃跟随 120Hz".into()
            } else {
                "休眠 0Hz".into()
            };
        }
        if let Some(v) = patch.lens_width {
            m.lens_width = v.clamp(220.0, 2240.0);
        }
        if let Some(v) = patch.lens_height {
            m.lens_height = v.clamp(140.0, 1400.0);
        }
        if let Some(v) = patch.zoom_factor {
            m.zoom_factor = (v.clamp(1.10, 3.00) * 20.0).round() / 20.0;
        }
        if let Some(v) = patch.shape {
            m.shape = v;
        }
        if let Some(v) = patch.placement {
            m.placement = v;
        }
        if let Some(v) = patch.tracking_mode {
            m.tracking_mode = v;
        }
        if let Some(v) = patch.deadzone_ratio {
            m.deadzone_ratio = v.clamp(0.55, 0.90);
        }
        if let Some(v) = patch.crosshair {
            m.crosshair = v;
        }
        if let Some(v) = patch.pinned {
            m.pinned = m.feature_enabled && v;
        }
        if let Some(v) = patch.crisp_pixel_mode {
            m.crisp_pixel_mode = v;
        }
        refresh_mag_labels(m);
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn apply_preset(&self, preset: &str) -> CueSnapshot {
        let (w, h) = match preset {
            "compact" => (560.0, 350.0),
            "large" => (1360.0, 850.0),
            "codeStrip" => (1520.0, 520.0),
            _ => (960.0, 600.0),
        };
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        g.snapshot.magnifier.lens_width = w;
        g.snapshot.magnifier.lens_height = h;
        g.snapshot.magnifier.active_preset = Some(preset.to_string());
        refresh_mag_labels(&mut g.snapshot.magnifier);
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn step_area(&self, dw: f64, dh: f64) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        g.snapshot.magnifier.lens_width = (g.snapshot.magnifier.lens_width + dw).clamp(220.0, 2240.0);
        g.snapshot.magnifier.lens_height = (g.snapshot.magnifier.lens_height + dh).clamp(140.0, 1400.0);
        g.snapshot.magnifier.active_preset = None;
        refresh_mag_labels(&mut g.snapshot.magnifier);
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn set_area_scale(&self, progress: f64) -> CueSnapshot {
        let clamped = progress.clamp(0.0, 1.0);
        let w = 220.0 + (2240.0 - 220.0) * clamped;
        let h = (w / (960.0 / 600.0)).clamp(140.0, 1400.0);
        self.patch_magnifier(MagnifierPatch {
            enabled: Some(true),
            lens_width: Some(w),
            lens_height: Some(h),
            ..Default::default()
        })
    }

    pub(crate) fn step_zoom(&self, delta: f64) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        g.snapshot.magnifier.zoom_factor = ((g.snapshot.magnifier.zoom_factor + delta).clamp(1.10, 3.00) * 20.0).round() / 20.0;
        refresh_mag_labels(&mut g.snapshot.magnifier);
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn set_orb_mode(&self, mode: &str) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        g.snapshot.orb_mode = mode.to_string();
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn cycle_core_mode(&self) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if !g.snapshot.copilot_enabled {
            g.snapshot.copilot_enabled = true;
            g.snapshot.execution_mode = "live".into();
        } else if g.snapshot.execution_mode == "live" {
            g.snapshot.execution_mode = "preview".into();
        } else {
            g.snapshot.copilot_enabled = false;
        }
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn patch_config(&self, patch: ConfigPatch) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(v) = patch.copilot_enabled {
            g.snapshot.copilot_enabled = v;
        }
        if let Some(v) = patch.execution_mode {
            g.snapshot.execution_mode = v;
        }
        if let Some(v) = patch.enable_right_path_asr {
            g.snapshot.enable_right_path_asr = v;
        }
        if let Some(v) = patch.enable_context_command_router {
            g.snapshot.enable_context_command_router = v;
        }
        if let Some(v) = patch.swap_buttons {
            g.snapshot.mouse.swap_buttons = v;
        }
        if let Some(v) = patch.up_hold_fn_ms {
            g.snapshot.mouse.up_hold_fn_ms = v.clamp(120, 350);
        }
        if let Some(v) = patch.down_hold_delete_ms {
            g.snapshot.mouse.down_hold_delete_ms = v.clamp(150, 400);
        }
        if let Some(v) = patch.delete_repeat_ms {
            g.snapshot.mouse.delete_repeat_ms = v.clamp(25, 120);
        }
        if let Some(v) = patch.chord_hold_esc_ms {
            g.snapshot.mouse.chord_hold_esc_ms = v.clamp(150, 450);
        }
        g.snapshot.mouse.middle_button_passthrough = true;
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn toggle_voice_pack(&self, pack_id: &str) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        for pack in &mut g.snapshot.voice_packs {
            if pack.id == pack_id {
                pack.enabled = !pack.enabled;
            }
        }
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn toggle_command_rule(&self, canonical_name: &str) -> CueSnapshot {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        for rule in &mut g.snapshot.command_rules {
            if rule.canonical_name == canonical_name {
                rule.enabled = !rule.enabled;
            }
        }
        g.seq += 1;
        g.snapshot.seq = g.seq;
        g.snapshot.clone()
    }

    pub(crate) fn shutdown(&self) {
        let mut g = self.state.lock().unwrap_or_else(|e| e.into_inner());
        g.running = false;
        g.snapshot.running = false;
        g.generation += 1;
    }
}

fn refresh_mag_labels(m: &mut CueMagnifierState) {
    m.formatted_size = format!("{}×{}", m.lens_width.round() as i32, m.lens_height.round() as i32);
    let scaled = m.zoom_factor * 10.0;
    m.formatted_zoom = if (scaled - scaled.rounded_nearest()).abs() > 0.01 {
        format!("{:.2}×", m.zoom_factor)
    } else {
        format!("{:.1}×", m.zoom_factor)
    };
}

trait RoundExt {
    fn rounded_nearest(self) -> Self;
}
impl RoundExt for f64 {
    fn rounded_nearest(self) -> Self {
        self.round()
    }
}

fn default_snapshot(model_size_bytes: u32) -> CueSnapshot {
    let rules = vec![
        ("PASTE", "粘贴", "⌘V", false),
        ("COPY", "复制", "⌘C", false),
        ("CUT", "剪切", "⌘X", true),
        ("SELECT_ALL", "全选", "⌘A", false),
        ("UNDO", "撤销", "⌘Z", true),
        ("REDO", "重做", "⌘⇧Z", false),
        ("PIN_IMAGE", "贴图", "F3", false),
        ("SCREENSHOT", "截图", "F1", false),
        ("ENTER", "发送 / 回车", "↵", true),
        ("NEWLINE", "换行", "⇧↵", false),
        ("SAVE", "保存", "⌘S", false),
        ("PASTE_AND_SEND", "粘贴并发送", "⌘V+↵", true),
    ]
    .into_iter()
    .map(|(canonical, display, shortcut, high_risk)| CueCommandRule {
        canonical_name: canonical.into(),
        display_name: display.into(),
        shortcut: shortcut.into(),
        enabled: true,
        confidence_threshold: 0.88,
        high_risk_guard: high_risk,
    })
    .collect();

    let packs = vec![
        CueVoicePack {
            id: "editing".into(),
            display_name: "编辑与文本".into(),
            summary: "粘贴、复制、撤销、清空、查找、全选复制等".into(),
            command_count: 17,
            enabled: true,
        },
        CueVoicePack {
            id: "window".into(),
            display_name: "浏览与窗口".into(),
            summary: "开关标签、刷新、前进后退、切应用、最小化".into(),
            command_count: 10,
            enabled: true,
        },
        CueVoicePack {
            id: "system".into(),
            display_name: "系统与截图".into(),
            summary: "截图、贴图、聚焦搜索、新窗口、页面缩放".into(),
            command_count: 7,
            enabled: true,
        },
        CueVoicePack {
            id: "optics".into(),
            display_name: "阅读视窗".into(),
            summary: "开关放大镜、画幅预设、倍率、钉住与形态".into(),
            command_count: 13,
            enabled: true,
        },
    ];

    CueSnapshot {
        generation: 1,
        seq: 1,
        running: false,
        no_tap_mode: true,
        copilot_enabled: true,
        execution_mode: "live".into(),
        enable_right_path_asr: false,
        enable_context_command_router: false,
        total_voice_capabilities: 47,
        is_listening: false,
        pulse_banner: None,
        is_pulse_amber: true,
        orb_mode: "smartAuto".into(),
        m575_online: true,
        devices_count: 1,
        permissions: CuePermissions {
            accessibility: true,
            screen_recording: true,
            event_tap_active: false,
            microphone: true,
            speech_recognition: true,
        },
        we_type: CueWeTypeStatus {
            installed: true,
            running: true,
            overlay_visible: false,
        },
        model: CueModelInfo {
            ready: true,
            format: "VCM1-INT8".into(),
            resource_name: "embedded://voice_command_model.bin".into(),
            size_bytes: model_size_bytes,
            vocab_size: 263,
            d_model: 64,
            num_commands: 13,
            crc_verified: true,
            error_message: None,
        },
        magnifier: CueMagnifierState {
            feature_enabled: true,
            enabled: false,
            pinned: false,
            lens_width: 960.0,
            lens_height: 600.0,
            zoom_factor: 1.25,
            formatted_size: "960×600".into(),
            formatted_zoom: "1.25×".into(),
            shape: "roundedRect".into(),
            placement: "centered".into(),
            tracking_mode: "deadzonePush".into(),
            deadzone_ratio: 0.78,
            crosshair: "auto".into(),
            crisp_pixel_mode: false,
            active_preset: Some("balanced".into()),
            area_scale_progress: 0.49,
            permission_granted: true,
            permission_state: "granted".into(),
            refresh_tier: "休眠 0Hz".into(),
            target_fps: 0,
            lens_visible: false,
            excluded_window_count: 1,
        },
        mouse: CueMouseConfig {
            up_hold_fn_ms: 190,
            down_hold_delete_ms: 240,
            delete_repeat_ms: 45,
            chord_hold_esc_ms: 240,
            swap_buttons: false,
            middle_button_passthrough: true,
        },
        voice_packs: packs,
        command_rules: rules,
        recent_sessions: vec![],
    }
}
