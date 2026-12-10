import AppKit
import UniformTypeIdentifiers

/// Plays the countdown-finished sound once, N times, or until stopped.
@MainActor
final class AlertPlayer: NSObject, ObservableObject, NSSoundDelegate {
    @Published private(set) var isPlaying = false
    private var sound: NSSound?
    private var remaining = 0
    private var loops = false

    static let bundledSounds = ["Chime", "Bell"]

    static var systemSounds: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? []
        return files.map { ($0 as NSString).deletingPathExtension }.sorted()
    }

    func play(_ choice: AlertSound, repeat count: SoundRepeat) {
        stop()
        guard let sound = Self.load(choice) else {
            NSSound.beep()
            return
        }
        sound.delegate = self
        self.sound = sound
        loops = count == .untilDismissed
        remaining = count.rawValue - 1
        isPlaying = true
        sound.play()
    }

    func stop() {
        sound?.delegate = nil
        sound?.stop()
        sound = nil
        isPlaying = false
    }

    nonisolated func sound(_ sound: NSSound, didFinishPlaying finished: Bool) {
        Task { @MainActor in self.playNext(finished: finished) }
    }

    private func playNext(finished: Bool) {
        guard finished, let sound else { return }
        if loops || remaining > 0 {
            remaining -= 1
            sound.play()
        } else {
            stop()
        }
    }

    static func load(_ choice: AlertSound) -> NSSound? {
        switch choice {
        case .bundled(let name):
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
            return NSSound(contentsOf: url, byReference: false)
        case .system(let name):
            return NSSound(named: NSSound.Name(name))
        case .file(let bookmark, _):
            guard let url = resolve(bookmark) else { return nil }
            // Scoped access is only needed while reading the file into memory.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return NSSound(contentsOf: url, byReference: false)
        }
    }

    private static func resolve(_ bookmark: Data) -> URL? {
        var stale = false
        if let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                              relativeTo: nil, bookmarkDataIsStale: &stale) {
            return url
        }
        // Unsandboxed dev builds may have stored a plain bookmark.
        return try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    /// Lets the user pick an audio file and returns it as a persisted choice.
    static func chooseFile() -> AlertSound? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        // Security-scoped so the sandboxed app can reopen it after relaunch.
        let bookmark = (try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData())
        guard let bookmark else { return nil }
        return .file(bookmark: bookmark, name: url.lastPathComponent)
    }
}
