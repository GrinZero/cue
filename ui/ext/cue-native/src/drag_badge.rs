//! Native macOS `NSDraggingSource` overlay component (`cue-native.app-drag-badge`).
//! Hosts Swift's `CueAppDragView` directly inside the NSH Hub popup so holding left mouse and
//! dragging on the `Cue.app` capsule starts a genuine cross-application AppKit `NSDraggingSession`
//! (`beginDraggingSession(with:event:source:)`) carrying `Bundle.main.bundleURL` (`public.file-url`)
//! on the very first `mouseDragged` frame.

#[cfg(target_os = "macos")]
pub(crate) fn register(components: &nsh_platform_macos::Components) {
    use std::{ffi::c_void, rc::Rc};

    use nsh_core::JsonValue;
    use nsh_platform_macos::{
        ComponentContext, NativeComponent,
        objc2::rc::Retained,
        objc2_app_kit::NSView,
    };

    const NAME: &str = "cue-native.app-drag-badge";

    unsafe extern "C" fn on_drag_view_event(ptr: *const u8, len: usize, ctx: *mut c_void) {
        if ptr.is_null() || len == 0 || len > 64 || ctx.is_null() {
            return;
        }
        let bytes = unsafe { std::slice::from_raw_parts(ptr, len) };
        let Ok(name) = std::str::from_utf8(bytes) else {
            return;
        };
        let context = unsafe { &*(ctx as *const ComponentContext) };
        context.emit(name, JsonValue::Object(Default::default()));
    }

    struct AppDragBadge {
        view: Retained<NSView>,
        ctx_ptr: *mut ComponentContext,
    }

    impl Drop for AppDragBadge {
        fn drop(&mut self) {
            crate::ffi::clear_app_drag_view_callback(
                Retained::as_ptr(&self.view) as *mut c_void,
            );
            if !self.ctx_ptr.is_null() {
                // SAFETY: `ctx_ptr` was allocated via `Box::into_raw` in the factory below,
                // and Swift's callback lock has already cleared its pointer above.
                unsafe {
                    drop(Box::from_raw(self.ctx_ptr));
                }
                self.ctx_ptr = std::ptr::null_mut();
            }
        }
    }

    impl NativeComponent for AppDragBadge {
        fn view(&self) -> Retained<NSView> {
            self.view.clone()
        }

        fn set_prop(&mut self, _name: &str, _value: Option<&JsonValue>) {}
    }

    components.register(
        NAME,
        Rc::new(|context: ComponentContext| -> Box<dyn NativeComponent> {
            let ctx_ptr = Box::into_raw(Box::new(context));
            let raw = crate::ffi::create_app_drag_view(
                Some(on_drag_view_event),
                ctx_ptr as *mut c_void,
            );
            let view = unsafe { Retained::from_raw(raw.cast::<NSView>()) }
                .expect("cue_create_app_drag_view must return a valid NSView");
            Box::new(AppDragBadge { view, ctx_ptr })
        }),
    );
}
