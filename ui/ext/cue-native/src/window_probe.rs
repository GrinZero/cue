//! Zero-interaction macOS NSView probe embedded inside the NSH Hub popup window.
//! 1. Captures the host `NSPanel`'s true `CGWindowID` (`NSWindow.windowNumber`) and live visibility
//!    and reports it directly to Swift `CueRuntime` so `ScreenCaptureKit` excludes the Hub window
//!    (zero mirror recursion) and `CGEventTap` ESC dismiss knows synchronously when the Hub is visible.
//! 2. Elevates the host `NSWindow`/`NSPanel` to `NSPopUpMenuWindowLevel` with
//!    `[.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]` and calls `orderFrontRegardless()`
//!    so the menu-bar Hub panel always floats strictly above all regular app windows (including Orca).

#[cfg(target_os = "macos")]
pub(crate) fn register(components: &nsh_platform_macos::Components) {
    use std::{cell::Cell, rc::Rc};

    use nsh_core::JsonValue;
    use nsh_platform_macos::{
        ComponentContext, NativeComponent,
        objc2::{
            DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send,
            rc::Retained, runtime::AnyObject, sel,
        },
        objc2_app_kit::{
            NSPanel, NSScreenSaverWindowLevel, NSView, NSWindowCollectionBehavior,
        },
        objc2_foundation::{NSObjectProtocol, NSPoint},
    };

    const NAME: &str = "cue-native.window-probe";

    struct Ivars {
        last_window_id: Cell<u32>,
        active: Cell<bool>,
    }

    define_class!(
        #[unsafe(super(NSView))]
        #[thread_kind = MainThreadOnly]
        #[ivars = Ivars]
        #[name = "CueHubWindowProbeView"]
        struct ProbeView;

        unsafe impl NSObjectProtocol for ProbeView {}

        impl ProbeView {
            #[unsafe(method(viewDidMoveToWindow))]
            fn view_did_move_to_window(&self) {
                self.sync_window_id();
                self.schedule_elevate();
            }

            #[unsafe(method(viewDidHide))]
            fn view_did_hide(&self) {
                self.report_hidden();
            }

            #[unsafe(method(viewDidUnhide))]
            fn view_did_unhide(&self) {
                self.sync_window_id();
                self.schedule_elevate();
            }

            #[unsafe(method(cueElevateWindow))]
            fn cue_elevate_window(&self) {
                if self.ivars().active.get() {
                    self.elevate_window(true);
                }
            }

            #[unsafe(method(hitTest:))]
            fn hit_test(&self, _point: NSPoint) -> *mut NSView {
                std::ptr::null_mut()
            }
        }
    );

    impl ProbeView {
        fn new(mtm: MainThreadMarker) -> Retained<Self> {
            let this = Self::alloc(mtm).set_ivars(Ivars {
                last_window_id: Cell::new(0),
                active: Cell::new(true),
            });
            // SAFETY: Standard NSView designated initializer on main thread.
            unsafe { msg_send![super(this), init] }
        }

        fn elevate_window(&self, bring_front: bool) {
            if let Some(win) = self.window() {
                // Elevate strictly above regular windows (0), Dock (20), menu bar (24),
                // popups (101), AND Cue's own GPU magnifier overlay (screenSaver = 1000)
                // so opening the Hub while the magnifier is pinned is never occluded.
                win.setLevel(NSScreenSaverWindowLevel + 1);
                win.setCollectionBehavior(
                    NSWindowCollectionBehavior::CanJoinAllSpaces
                        | NSWindowCollectionBehavior::FullScreenAuxiliary
                        | NSWindowCollectionBehavior::IgnoresCycle,
                );
                if let Some(panel) = win.downcast_ref::<NSPanel>() {
                    panel.setHidesOnDeactivate(false);
                }
                if bring_front && win.isVisible() {
                    win.invalidateShadow();
                    win.orderFrontRegardless();
                }
            }
        }

        fn schedule_elevate(&self) {
            if self.window().is_none() || !self.ivars().active.get() {
                return;
            }
            // Re-apply level & orderFrontRegardless right after NSH finishes its
            // open_window/apply and first-frame show transaction.
            let nil: Option<&AnyObject> = None;
            unsafe {
                let _: () = msg_send![
                    self,
                    performSelector: sel!(cueElevateWindow),
                    withObject: nil,
                    afterDelay: 0.0_f64
                ];
                let _: () = msg_send![
                    self,
                    performSelector: sel!(cueElevateWindow),
                    withObject: nil,
                    afterDelay: 0.08_f64
                ];
            }
        }

        fn sync_window_id(&self) {
            if let Some(win) = self.window() {
                self.elevate_window(self.ivars().active.get());
                let raw_num: isize = win.windowNumber();
                let id = if raw_num > 0 { raw_num as u32 } else { 0 };
                self.ivars().last_window_id.set(id);
                if id > 0 {
                    crate::ffi::set_hub_window(id, true);
                }
            } else {
                self.report_hidden();
            }
        }

        fn report_hidden(&self) {
            let prev = self.ivars().last_window_id.replace(0);
            crate::ffi::set_hub_window(prev, false);
        }
    }

    struct HubWindowProbe(Retained<ProbeView>);

    impl Drop for HubWindowProbe {
        fn drop(&mut self) {
            self.0.ivars().active.set(false);
            self.0.report_hidden();
        }
    }

    impl NativeComponent for HubWindowProbe {
        fn view(&self) -> Retained<NSView> {
            Retained::into_super(self.0.clone())
        }

        fn set_prop(&mut self, name: &str, value: Option<&JsonValue>) {
            if name == "active" {
                let active = value.and_then(JsonValue::as_bool).unwrap_or(true);
                self.0.ivars().active.set(active);
                if active {
                    self.0.sync_window_id();
                    self.0.schedule_elevate();
                } else {
                    self.0.report_hidden();
                }
            }
        }
    }

    components.register(
        NAME,
        Rc::new(|_context: ComponentContext| -> Box<dyn NativeComponent> {
            let mtm = MainThreadMarker::new().expect("CueHubWindowProbeView must run on main thread");
            Box::new(HubWindowProbe(ProbeView::new(mtm)))
        }),
    );
}
