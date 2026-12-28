import Cocoa
import Foundation

/// Pure, unit-testable mapping from requested permission kind to macOS native request semantics
/// and System Settings deep-link URL.
public enum CuePermissionKind: String, Equatable, Sendable {
    case accessibility
    case screen
    case microphone
    case speech
}

public struct CuePermissionRequestPlan: Equatable, Sendable {
    public let kind: CuePermissionKind
    public let callsNativePreFillAPI: Bool
    public let supportsAppDragToList: Bool
    public let settingsURLString: String

    public static func resolve(for rawKind: String) -> CuePermissionRequestPlan {
        switch rawKind.lowercased() {
        case "screen", "screenrecording", "screen_recording":
            return CuePermissionRequestPlan(
                kind: .screen,
                callsNativePreFillAPI: true,
                supportsAppDragToList: true,
                settingsURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            )
        case "microphone", "mic":
            return CuePermissionRequestPlan(
                kind: .microphone,
                callsNativePreFillAPI: true,
                supportsAppDragToList: false,
                settingsURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
            )
        case "speech", "speechrecognition", "speech_recognition":
            return CuePermissionRequestPlan(
                kind: .speech,
                callsNativePreFillAPI: true,
                supportsAppDragToList: false,
                settingsURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition"
            )
        default:
            return CuePermissionRequestPlan(
                kind: .accessibility,
                callsNativePreFillAPI: true,
                supportsAppDragToList: true,
                settingsURLString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            )
        }
    }
}

/// Pure, testable helper for resolving Cue's `.app` bundle URL and building native
/// macOS `NSDraggingItem` / `NSPasteboard` payloads accepted by System Settings -> Privacy & Security.
public enum CueAppBundleDragProvider {
    /// Resolves the draggable `.app` bundle URL for macOS TCC drop targets.
    /// Prefers `Bundle.main.bundleURL` when running as an `.app`, otherwise walks up
    /// from `executableURL` to locate an enclosing `.app` bundle, then falls back cleanly.
    public static func resolveAppBundleURL(
        bundleURL: URL = Bundle.main.bundleURL,
        executableURL: URL? = Bundle.main.executableURL,
        fallbackAppPath: String = "/Applications/Cue.app",
        fileManager: FileManager = .default
    ) -> URL {
        let normalizedBundle = bundleURL.standardizedFileURL
        if normalizedBundle.pathExtension.lowercased() == "app" {
            return normalizedBundle
        }

        if let exec = executableURL?.standardizedFileURL {
            var cur = exec.deletingLastPathComponent()
            for _ in 0..<6 {
                if cur.pathExtension.lowercased() == "app" {
                    return cur
                }
                let parent = cur.deletingLastPathComponent()
                if parent == cur { break }
                cur = parent
            }
        }

        if !fallbackAppPath.isEmpty, fileManager.fileExists(atPath: fallbackAppPath) {
            return URL(fileURLWithPath: fallbackAppPath).standardizedFileURL
        }

        return normalizedBundle
    }

    /// Resolves the app icon image for dragging preview (sized cleanly for macOS drag feedback).
    public static func resolveDragIcon(for appURL: URL, pointSize: CGFloat = 44) -> NSImage {
        let icon: NSImage
        if FileManager.default.fileExists(atPath: appURL.path) {
            icon = NSWorkspace.shared.icon(forFile: appURL.path)
        } else if let appIcon = NSApp?.applicationIconImage {
            icon = appIcon
        } else {
            icon = NSImage(size: NSSize(width: pointSize, height: pointSize))
        }
        let copy = (icon.copy() as? NSImage) ?? icon
        copy.size = NSSize(width: pointSize, height: pointSize)
        return copy
    }

    /// Constructs the real `NSDraggingItem` carrying `appURL as NSURL` (`public.file-url`)
    /// so macOS System Settings -> Privacy & Security lists accept it on drop.
    public static func makeDraggingItem(
        for appURL: URL,
        frame: NSRect,
        icon: NSImage? = nil
    ) -> NSDraggingItem {
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        let dragImage = icon ?? resolveDragIcon(for: appURL, pointSize: min(max(frame.width, 36), 52))
        item.setDraggingFrame(frame, contents: dragImage)
        return item
    }

    /// Writes `appURL` to `pasteboard` using the same `NSURL` `NSPasteboardWriting` contract
    /// used by `NSDraggingItem`, enabling deterministic unit-test verification.
    @discardableResult
    public static func writeBundleURL(_ appURL: URL, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        return pasteboard.writeObjects([appURL as NSURL])
    }

    /// Reads back file URLs from `pasteboard` for verification.
    public static func readFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
        ]
        let objs = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        return objs ?? []
    }
}

/// Event callback invoked from `CueAppDragView` into Rust `ComponentContext::emit`.
public typealias CueDragViewEventCallback = @convention(c) (
    UnsafePointer<UInt8>?,
    Int,
    UnsafeMutableRawPointer?
) -> Void

/// Transparent native macOS `NSView` implementing `NSDraggingSource`.
/// Sits directly over the TSX `Cue.app` drag capsule so:
/// 1. First-mouse drag (`acceptsFirstMouse = true`) works in a single gesture even when System Settings is active.
/// 2. Hover shows `.openHand`, drag shows `.closedHand` + native `Cue.app` icon carrying `Bundle.main.bundleURL`.
/// 3. Simple click without drag emits `"tap"` so clicking the capsule also smoothly opens System Settings.
public final class CueAppDragView: NSView, NSDraggingSource {
    private let callbackLock = NSLock()
    private var eventCallback: CueDragViewEventCallback?
    private var eventContext: UnsafeMutableRawPointer?

    private var trackingArea: NSTrackingArea?
    private var mouseDownPoint: NSPoint?
    private var didBeginDrag: Bool = false
    private var isPointerInside: Bool = false
    private var isDragging: Bool = false

    /// Real AppKit in-process verification hooks (read by CueTests & live verification probe).
    public private(set) var lastDraggingSession: NSDraggingSession?
    public private(set) var dragSessionStartCount: Int = 0
    public private(set) var dragWillBeginCount: Int = 0
    public private(set) var lastDragFileURLs: [URL] = []

    public var appBundleURLProvider: () -> URL = {
        CueAppBundleDragProvider.resolveAppBundleURL()
    }

    public init(
        frame frameRect: NSRect = .zero,
        eventCallback: CueDragViewEventCallback? = nil,
        eventContext: UnsafeMutableRawPointer? = nil
    ) {
        self.eventCallback = eventCallback
        self.eventContext = eventContext
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override var isOpaque: Bool { false }
    public override var mouseDownCanMoveWindow: Bool { false }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let env = ProcessInfo.processInfo.environment
        guard window != nil, env["CUE_NO_TAP"] == "1", env["CUE_VERIFY_LIVE_DRAG"] == "1" else {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.runIsolatedLiveDragVerificationOnMain()
        }
    }

    /// Strictly isolated QA hook (`CUE_NO_TAP=1 CUE_VERIFY_LIVE_DRAG=1` only):
    /// proves inside the real packaged NSH `Cue.app` window that `window.contentView.hitTest`
    /// reaches `CueAppDragView` directly and that first-frame `mouseDragged` starts a live AppKit
    /// `NSDraggingSession` carrying `Bundle.main.bundleURL` (`public.file-url`, `.copy | .generic`).
    private func runIsolatedLiveDragVerificationOnMain() {
        guard let win = self.window, let rootView = win.contentView, bounds.width > 4, bounds.height > 4 else {
            SidecarLogger.shared.logSync("ERROR", "LIVE_DRAG_VERIFY failed: missing window or zero bounds (\(bounds))")
            return
        }
        let localCenter = NSPoint(x: bounds.midX, y: bounds.midY)
        let winPt = convert(localCenter, to: nil)
        let rootPt = rootView.convert(winPt, from: nil)
        let hitView = rootView.hitTest(rootPt)
        let hitOK = (hitView === self)

        let now = ProcessInfo.processInfo.systemUptime
        guard let downEv = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: winPt,
            modifierFlags: [],
            timestamp: now,
            windowNumber: win.windowNumber,
            context: nil,
            eventNumber: 901,
            clickCount: 1,
            pressure: 1.0
        ), let dragEv = NSEvent.mouseEvent(
            with: .leftMouseDragged,
            location: NSPoint(x: winPt.x + 2, y: winPt.y + 1),
            modifierFlags: [],
            timestamp: now + 0.016,
            windowNumber: win.windowNumber,
            context: nil,
            eventNumber: 902,
            clickCount: 1,
            pressure: 1.0
        ) else {
            SidecarLogger.shared.logSync("ERROR", "LIVE_DRAG_VERIFY failed: could not synthesize NSEvent")
            return
        }

        if let target = hitView {
            target.mouseDown(with: downEv)
            target.mouseDragged(with: dragEv)
        }

        let session = lastDraggingSession
        let ops = session.map { draggingSession($0, sourceOperationMaskFor: .outsideApplication) } ?? []
        let pbHasFileURL = session?.draggingPasteboard.types?.contains(.fileURL) ?? false
        let urls = lastDragFileURLs.map(\.absoluteString).joined(separator: ",")
        SidecarLogger.shared.logSync(
            "INFO",
            "LIVE_DRAG_VERIFY hitTestOK=\(hitOK) hitClass=\(hitView.map { String(describing: type(of: $0)) } ?? "nil") dragSessionStarted=\(session != nil) startCount=\(dragSessionStartCount) opsCopy=\(ops.contains(.copy)) opsGeneric=\(ops.contains(.generic)) pbHasFileURL=\(pbHasFileURL) fileURLs=\(urls)"
        )
    }

    public func clearEventCallback() {
        callbackLock.lock()
        eventCallback = nil
        eventContext = nil
        callbackLock.unlock()
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    public override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        addCursorRect(bounds, cursor: isDragging ? .closedHand : .openHand)
    }

    public override func mouseEntered(with event: NSEvent) {
        isPointerInside = true
        NSCursor.openHand.set()
        emitEvent("hoverEnter")
    }

    public override func mouseExited(with event: NSEvent) {
        isPointerInside = false
        if !isDragging {
            NSCursor.arrow.set()
        }
        emitEvent("hoverExit")
    }

    public override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didBeginDrag = false
        NSCursor.closedHand.set()
        emitEvent("pressDown")
    }

    public override func mouseDragged(with event: NSEvent) {
        guard !didBeginDrag, mouseDownPoint != nil else { return }
        _ = startNativeDragSession(with: event)
    }

    /// Starts a genuine cross-application AppKit `NSDraggingSession` carrying `Cue.app`'s
    /// file URL (`NSURL` / `public.file-url`) on the very first `mouseDragged` frame.
    @discardableResult
    public func startNativeDragSession(with event: NSEvent) -> NSDraggingSession {
        didBeginDrag = true
        isDragging = true
        let current = convert(event.locationInWindow, from: nil)
        let appURL = appBundleURLProvider()
        let iconSize: CGFloat = 44
        let dragRect = NSRect(
            x: current.x - iconSize / 2,
            y: current.y - iconSize / 2,
            width: iconSize,
            height: iconSize
        )
        let item = CueAppBundleDragProvider.makeDraggingItem(for: appURL, frame: dragRect)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .none
        lastDraggingSession = session
        dragSessionStartCount += 1
        lastDragFileURLs = CueAppBundleDragProvider.readFileURLs(from: session.draggingPasteboard)
        return session
    }

    public override func mouseUp(with event: NSEvent) {
        let wasDrag = didBeginDrag
        mouseDownPoint = nil
        didBeginDrag = false
        if !wasDrag {
            if isPointerInside {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
            emitEvent("tap")
        }
    }

    // MARK: - NSDraggingSource

    public func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        [.copy, .generic]
    }

    public func ignoreModifierKeys(for session: NSDraggingSession) -> Bool {
        true
    }

    public func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        isDragging = true
        dragWillBeginCount += 1
        CueRuntime.shared.notePermissionInteractionStarted()
        emitEvent("dragStart")
    }

    public func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        isDragging = false
        if isPointerInside {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
        window?.invalidateCursorRects(for: self)
        CueRuntime.shared.notePermissionInteractionStarted()
        emitEvent("dragEnd")
    }

    private func emitEvent(_ name: String) {
        callbackLock.lock()
        let cb = eventCallback
        let ctx = eventContext
        callbackLock.unlock()
        guard let cb = cb else { return }
        let bytes = Array(name.utf8)
        bytes.withUnsafeBufferPointer { buf in
            cb(buf.baseAddress, buf.count, ctx)
        }
    }
}

// MARK: - C ABI for Rust `cue-native` (`drag_badge.rs`)

@_cdecl("cue_create_app_drag_view")
public func cue_create_app_drag_view(
    _ callback: CueDragViewEventCallback?,
    _ context: UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer? {
    let makeView = { () -> UnsafeMutableRawPointer in
        let view = CueAppDragView(frame: .zero, eventCallback: callback, eventContext: context)
        return Unmanaged.passRetained(view).toOpaque()
    }
    if Thread.isMainThread {
        return makeView()
    }
    return DispatchQueue.main.sync(execute: makeView)
}

@_cdecl("cue_app_drag_view_clear_callback")
public func cue_app_drag_view_clear_callback(_ viewPtr: UnsafeMutableRawPointer?) {
    guard let viewPtr = viewPtr else { return }
    let view = Unmanaged<CueAppDragView>.fromOpaque(viewPtr).takeUnretainedValue()
    view.clearEventCallback()
}
