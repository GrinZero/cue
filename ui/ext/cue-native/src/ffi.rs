//! C ABI bridge between Rust `cue-native` and static Swift `libCueCore.a`.

use std::ffi::{CStr, c_char, c_void};

#[cfg(target_os = "macos")]
unsafe extern "C" {
    fn cue_set_event_callback(
        callback: Option<unsafe extern "C" fn(*const u8, usize, *mut c_void)>,
        context: *mut c_void,
    );
    fn cue_start(
        options_ptr: *const u8,
        options_len: usize,
        model_ptr: *const u8,
        model_len: usize,
        out_json: *mut *mut c_char,
    ) -> i32;
    fn cue_request(
        op_ptr: *const u8,
        op_len: usize,
        payload_ptr: *const u8,
        payload_len: usize,
        out_json: *mut *mut c_char,
    ) -> i32;
    fn cue_set_hub_window(window_id: u32, visible: bool);
    fn cue_create_app_drag_view(
        callback: Option<unsafe extern "C" fn(*const u8, usize, *mut c_void)>,
        context: *mut c_void,
    ) -> *mut c_void;
    fn cue_app_drag_view_clear_callback(view_ptr: *mut c_void);
    fn cue_shutdown();
    fn cue_string_free(ptr: *mut c_char);
}

#[cfg(target_os = "macos")]
unsafe fn take_swift_string(ptr: *mut c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    let text = unsafe { CStr::from_ptr(ptr) }.to_string_lossy().into_owned();
    unsafe { cue_string_free(ptr) };
    text
}

#[cfg(target_os = "macos")]
pub(crate) fn set_event_callback(
    callback: Option<unsafe extern "C" fn(*const u8, usize, *mut c_void)>,
) {
    unsafe {
        cue_set_event_callback(callback, std::ptr::null_mut());
    }
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn set_event_callback(
    _callback: Option<unsafe extern "C" fn(*const u8, usize, *mut c_void)>,
) {
}

#[cfg(target_os = "macos")]
pub(crate) fn start(options_json: &[u8], model_bytes: &[u8]) -> Result<String, String> {
    let mut out_ptr: *mut c_char = std::ptr::null_mut();
    let code = unsafe {
        cue_start(
            options_json.as_ptr(),
            options_json.len(),
            model_bytes.as_ptr(),
            model_bytes.len(),
            &mut out_ptr,
        )
    };
    let text = unsafe { take_swift_string(out_ptr) };
    if code == 0 {
        Ok(text)
    } else {
        Err(if text.is_empty() {
            format!("cue_start failed with code {code}")
        } else {
            text
        })
    }
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn start(_options_json: &[u8], _model_bytes: &[u8]) -> Result<String, String> {
    Err("cue-native Swift backend is macOS-only".to_string())
}

#[cfg(target_os = "macos")]
pub(crate) fn request(op: &str, payload_json: &[u8]) -> Result<String, String> {
    let mut out_ptr: *mut c_char = std::ptr::null_mut();
    let code = unsafe {
        cue_request(
            op.as_bytes().as_ptr(),
            op.len(),
            payload_json.as_ptr(),
            payload_json.len(),
            &mut out_ptr,
        )
    };
    let text = unsafe { take_swift_string(out_ptr) };
    if code == 0 {
        Ok(text)
    } else {
        Err(if text.is_empty() {
            format!("cue_request({op}) failed with code {code}")
        } else {
            text
        })
    }
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn request(_op: &str, _payload_json: &[u8]) -> Result<String, String> {
    Err("cue-native Swift backend is macOS-only".to_string())
}

#[cfg(target_os = "macos")]
pub(crate) fn set_hub_window(window_id: u32, visible: bool) {
    unsafe {
        cue_set_hub_window(window_id, visible);
    }
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn set_hub_window(_window_id: u32, _visible: bool) {}

#[cfg(target_os = "macos")]
pub(crate) fn create_app_drag_view(
    callback: Option<unsafe extern "C" fn(*const u8, usize, *mut c_void)>,
    context: *mut c_void,
) -> *mut c_void {
    unsafe { cue_create_app_drag_view(callback, context) }
}

#[cfg(target_os = "macos")]
pub(crate) fn clear_app_drag_view_callback(view_ptr: *mut c_void) {
    unsafe {
        cue_app_drag_view_clear_callback(view_ptr);
    }
}

#[cfg(target_os = "macos")]
pub(crate) fn shutdown() {
    unsafe {
        cue_shutdown();
    }
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn shutdown() {}
