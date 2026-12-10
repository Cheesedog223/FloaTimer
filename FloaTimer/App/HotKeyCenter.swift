import AppKit
import Carbon.HIToolbox

/// Global hotkeys via Carbon's `RegisterEventHotKey`. Unlike
/// `NSEvent.addGlobalMonitorForEvents`, this needs no Accessibility permission
/// and works inside the App Sandbox, so do not "modernise" it.
@MainActor
final class HotKeyCenter {
    private static let signature: OSType = 0x464C_544D  // 'FLTM'
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: HotKeyAction] = [:]
    private var handlerRef: EventHandlerRef?
    private let perform: (HotKeyAction) -> Void

    init(perform: @escaping (HotKeyAction) -> Void) {
        self.perform = perform
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                let id = hotKeyID.id
                // Carbon delivers application-target events on the main thread.
                MainActor.assumeIsolated {
                    Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue().handle(id)
                }
                return noErr
            },
            1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerRef
        )
    }

    /// Replaces all registrations. Returns the actions whose combo was refused
    /// (typically because another app already owns it).
    @discardableResult
    func register(_ bindings: [HotKeyAction: HotKeyBinding]) -> Set<HotKeyAction> {
        unregisterAll()
        var failures: Set<HotKeyAction> = []
        for (index, action) in HotKeyAction.allCases.enumerated() {
            guard let binding = bindings[action] else { continue }
            let id = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                binding.keyCode, binding.carbonModifiers,
                EventHotKeyID(signature: Self.signature, id: id),
                GetApplicationEventTarget(), 0, &ref
            )
            if status == noErr, let ref {
                refs.append(ref)
                actions[id] = action
            } else {
                failures.insert(action)
            }
        }
        return failures
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
    }

    private func handle(_ id: UInt32) {
        if let action = actions[id] { perform(action) }
    }
}

extension HotKeyBinding {
    /// Builds a binding from a key press captured in Settings. Requires ⌘, ⌃ or ⌥
    /// so a bare key or Shift+key can't hijack normal typing system-wide.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        var carbon: UInt32 = 0
        var symbols = ""
        if flags.contains(.control) { carbon |= Self.control; symbols += "⌃" }
        if flags.contains(.option) { carbon |= Self.option; symbols += "⌥" }
        if flags.contains(.shift) { carbon |= Self.shift; symbols += "⇧" }
        if flags.contains(.command) { carbon |= Self.cmd; symbols += "⌘" }
        let code = UInt32(event.keyCode)
        self.init(keyCode: code, carbonModifiers: carbon, display: symbols + Self.keyName(code: code, event: event))
    }

    private static func keyName(code: UInt32, event: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let name = special[Int(code)] { return name }
        let characters = event.charactersIgnoringModifiers?.uppercased() ?? ""
        return characters.isEmpty ? "Key \(code)" : characters
    }
}
