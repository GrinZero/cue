//! Shared DTOs crossing between Swift `libCueCore.a` (JSON) and NSH TSX (`#[derive(JsObject)]`).

use nsh_core::prelude::*;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct StartOptions {
    pub config_dir: Option<String>,
    pub lock_path: Option<String>,
    pub no_tap: Option<bool>,
    pub no_prompt: Option<bool>,
    pub should_replace: Option<bool>,
    pub fake: Option<bool>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CuePermissions {
    pub accessibility: bool,
    pub screen_recording: bool,
    pub event_tap_active: bool,
    pub microphone: bool,
    pub speech_recognition: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueWeTypeStatus {
    pub installed: bool,
    pub running: bool,
    pub overlay_visible: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueModelInfo {
    pub ready: bool,
    pub format: String,
    pub resource_name: String,
    pub size_bytes: u32,
    pub vocab_size: u32,
    pub d_model: u32,
    pub num_commands: u32,
    pub crc_verified: bool,
    pub error_message: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueMagnifierState {
    pub feature_enabled: bool,
    pub enabled: bool,
    pub pinned: bool,
    pub lens_width: f64,
    pub lens_height: f64,
    pub zoom_factor: f64,
    pub formatted_size: String,
    pub formatted_zoom: String,
    pub shape: String,
    pub placement: String,
    pub tracking_mode: String,
    pub deadzone_ratio: f64,
    pub crosshair: String,
    pub crisp_pixel_mode: bool,
    pub active_preset: Option<String>,
    pub area_scale_progress: f64,
    pub permission_granted: bool,
    pub permission_state: String,
    pub refresh_tier: String,
    #[serde(alias = "targetFPS")]
    pub target_fps: i32,
    pub lens_visible: bool,
    pub excluded_window_count: i32,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueMouseConfig {
    pub up_hold_fn_ms: i32,
    pub down_hold_delete_ms: i32,
    pub delete_repeat_ms: i32,
    pub chord_hold_esc_ms: i32,
    pub swap_buttons: bool,
    pub middle_button_passthrough: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueCommandRule {
    pub canonical_name: String,
    pub display_name: String,
    pub shortcut: String,
    pub enabled: bool,
    pub confidence_threshold: f64,
    pub high_risk_guard: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueVoicePack {
    pub id: String,
    pub display_name: String,
    pub summary: String,
    pub command_count: u32,
    pub enabled: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueSessionSummary {
    pub id: u64,
    pub timestamp_ms: i64,
    pub trigger_source: String,
    pub hold_duration_ms: i32,
    pub app_name: String,
    pub in_text_field: bool,
    pub inserted_char_count: i32,
    pub commit_wait_ms: i32,
    pub commit_status: String,
    pub final_command: String,
    pub final_label: String,
    pub final_shortcut: String,
    pub decision_source: String,
    pub execution_mode: String,
    pub action_kind: String,
    pub action_result: String,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueSnapshot {
    pub generation: u64,
    pub seq: u64,
    pub running: bool,
    pub no_tap_mode: bool,
    pub copilot_enabled: bool,
    pub execution_mode: String,
    #[serde(rename = "enableRightPathASR")]
    pub enable_right_path_asr: bool,
    pub enable_context_command_router: bool,
    pub total_voice_capabilities: u32,
    pub is_listening: bool,
    pub pulse_banner: Option<String>,
    pub is_pulse_amber: bool,
    pub orb_mode: String,
    pub m575_online: bool,
    pub devices_count: i32,
    pub permissions: CuePermissions,
    pub we_type: CueWeTypeStatus,
    pub model: CueModelInfo,
    pub magnifier: CueMagnifierState,
    pub mouse: CueMouseConfig,
    pub voice_packs: Vec<CueVoicePack>,
    pub command_rules: Vec<CueCommandRule>,
    pub recent_sessions: Vec<CueSessionSummary>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct PredictInput {
    pub text: String,
    pub duration_ms: Option<f64>,
    pub had_selection: Option<bool>,
    pub in_text_field: Option<bool>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct PredictTopItem {
    pub canonical_name: String,
    pub display_name: String,
    pub shortcut: String,
    pub prob: f64,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct PredictResult {
    pub input_text: String,
    pub is_magnifier_intent: bool,
    pub canonical_name: String,
    pub display_name: String,
    pub shortcut: String,
    pub confidence: f64,
    pub pass_prob: f64,
    pub phonemes: Vec<String>,
    pub latency_ms: f64,
    pub guardrail_rejection: Option<String>,
    pub rule_disabled: bool,
    pub would_execute: bool,
    pub top3: Vec<PredictTopItem>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct MagnifierPatch {
    pub feature_enabled: Option<bool>,
    pub enabled: Option<bool>,
    pub lens_width: Option<f64>,
    pub lens_height: Option<f64>,
    pub zoom_factor: Option<f64>,
    pub shape: Option<String>,
    pub placement: Option<String>,
    pub tracking_mode: Option<String>,
    pub deadzone_ratio: Option<f64>,
    pub crosshair: Option<String>,
    pub pinned: Option<bool>,
    pub crisp_pixel_mode: Option<bool>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct ConfigPatch {
    pub copilot_enabled: Option<bool>,
    pub execution_mode: Option<String>,
    #[serde(rename = "enableRightPathASR")]
    pub enable_right_path_asr: Option<bool>,
    pub enable_context_command_router: Option<bool>,
    pub confidence_threshold: Option<f64>,
    pub swap_buttons: Option<bool>,
    pub up_hold_fn_ms: Option<i32>,
    pub down_hold_delete_ms: Option<i32>,
    pub delete_repeat_ms: Option<i32>,
    pub chord_hold_esc_ms: Option<i32>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct CueEvent {
    pub kind: String,
    pub generation: u64,
    pub seq: u64,
    pub snapshot: Option<CueSnapshot>,
    pub message: Option<String>,
    pub amber: Option<bool>,
}

/// Isolated visual QA overrides (active ONLY when `CUE_NO_TAP=1` or `CUE_TEST_MODE=1`).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, JsObject)]
#[serde(rename_all = "camelCase")]
pub struct PreviewOverrides {
    pub appearance: Option<String>,
    pub missing_permission: Option<String>,
    pub view: Option<String>,
}
