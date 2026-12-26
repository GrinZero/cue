import Darwin
import Foundation

/// C callback signature invoked by Swift when pushing an event JSON payload to Rust.
/// The borrowed byte slice is valid ONLY for the duration of the callback; Rust copies synchronously.
public typealias CueEventCallback = @convention(c) (
    UnsafePointer<UInt8>?,
    Int,
    UnsafeMutableRawPointer?
) -> Void

private let bridgeLock = NSLock()
private var registeredEventCallback: CueEventCallback? = nil
private var registeredEventContext: UnsafeMutableRawPointer? = nil

private func allocCString(_ data: Data) -> UnsafeMutablePointer<CChar>? {
    let count = data.count
    guard let raw = malloc(count + 1)?.assumingMemoryBound(to: CChar.self) else {
        return nil
    }
    data.withUnsafeBytes { bytes in
        if let base = bytes.baseAddress, count > 0 {
            memcpy(raw, base, count)
        }
    }
    raw[count] = 0
    return raw
}

private func allocErrorJSON(_ code: String, _ message: String) -> UnsafeMutablePointer<CChar>? {
    struct ErrPayload: Codable {
        let code: String
        let message: String
    }
    let data = (try? JSONEncoder().encode(ErrPayload(code: code, message: message)))
        ?? Data("{\"code\":\"E_INTERNAL\",\"message\":\"encoding failed\"}".utf8)
    return allocCString(data)
}

@_cdecl("cue_set_event_callback")
public func cue_set_event_callback(
    _ callback: CueEventCallback?,
    _ context: UnsafeMutableRawPointer?
) {
    bridgeLock.lock()
    registeredEventCallback = callback
    registeredEventContext = context
    bridgeLock.unlock()

    if callback != nil {
        CueRuntime.shared.onEventJSON = { data in
            bridgeLock.lock()
            let cb = registeredEventCallback
            let ctx = registeredEventContext
            bridgeLock.unlock()
            guard let cb = cb else { return }
            data.withUnsafeBytes { rawBuf in
                let ptr = rawBuf.bindMemory(to: UInt8.self).baseAddress
                cb(ptr, data.count, ctx)
            }
        }
    } else {
        CueRuntime.shared.onEventJSON = nil
    }
}

@_cdecl("cue_start")
public func cue_start(
    _ optionsPtr: UnsafePointer<UInt8>?,
    _ optionsLen: Int,
    _ modelPtr: UnsafePointer<UInt8>?,
    _ modelLen: Int,
    _ outJSON: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
) -> Int32 {
    let options: CueStartOptions
    if let ptr = optionsPtr, optionsLen > 0 {
        let data = Data(bytes: ptr, count: optionsLen)
        options = (try? JSONDecoder().decode(CueStartOptions.self, from: data)) ?? CueStartOptions()
    } else {
        options = CueStartOptions()
    }

    let modelData: Data?
    if let mPtr = modelPtr, modelLen > 0 {
        modelData = Data(bytes: mPtr, count: modelLen)
    } else {
        modelData = nil
    }

    do {
        let snapshot = try CueRuntime.shared.start(options: options, modelData: modelData)
        let data = try JSONEncoder().encode(snapshot)
        outJSON?.pointee = allocCString(data)
        return 0
    } catch let startErr as CueRuntimeStartError {
        outJSON?.pointee = allocErrorJSON("E_ALREADY_RUNNING", startErr.localizedDescription)
        return -409
    } catch {
        outJSON?.pointee = allocErrorJSON("E_START", error.localizedDescription)
        return -1
    }
}

@_cdecl("cue_request")
public func cue_request(
    _ opPtr: UnsafePointer<UInt8>?,
    _ opLen: Int,
    _ payloadPtr: UnsafePointer<UInt8>?,
    _ payloadLen: Int,
    _ outJSON: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
) -> Int32 {
    guard let opPtr = opPtr, opLen > 0, opLen <= 128 else {
        outJSON?.pointee = allocErrorJSON("E_BAD_OP", "Invalid operation name")
        return -1
    }
    let opData = Data(bytes: opPtr, count: opLen)
    guard let op = String(data: opData, encoding: .utf8) else {
        outJSON?.pointee = allocErrorJSON("E_BAD_OP", "Non-UTF8 operation name")
        return -1
    }

    if payloadLen < 0 || payloadLen > 1_048_576 {
        outJSON?.pointee = allocErrorJSON("E_PAYLOAD_TOO_LARGE", "Payload exceeds limit")
        return -1
    }
    let payload: Data
    if let pPtr = payloadPtr, payloadLen > 0 {
        payload = Data(bytes: pPtr, count: payloadLen)
    } else {
        payload = Data("{}".utf8)
    }

    do {
        let response = try CueRuntime.shared.handleRequest(op: op, payload: payload)
        outJSON?.pointee = allocCString(response)
        return 0
    } catch {
        outJSON?.pointee = allocErrorJSON("E_REQUEST", error.localizedDescription)
        return -1
    }
}

@_cdecl("cue_set_hub_window")
public func cue_set_hub_window(_ windowId: UInt32, _ visible: Bool) {
    CueRuntime.shared.registerHubWindow(windowNumber: windowId, visible: visible)
}

@_cdecl("cue_shutdown")
public func cue_shutdown() {
    bridgeLock.lock()
    registeredEventCallback = nil
    registeredEventContext = nil
    bridgeLock.unlock()
    CueRuntime.shared.onEventJSON = nil
    CueRuntime.shared.shutdown()
}

@_cdecl("cue_string_free")
public func cue_string_free(_ ptr: UnsafeMutablePointer<CChar>?) {
    if let ptr = ptr {
        free(ptr)
    }
}
