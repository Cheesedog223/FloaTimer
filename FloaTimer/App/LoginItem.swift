import ServiceManagement

/// Launch at login via `SMAppService` (macOS 13+). Not the deprecated
/// `SMLoginItemSetEnabled` or a helper bundle.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns the resulting state, which may differ from the request if the
    /// system refused (e.g. an unsigned dev build, or the user denied it in Settings).
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("FloaTimer: launch-at-login change failed: \(error.localizedDescription)")
        }
        return isEnabled
    }
}
