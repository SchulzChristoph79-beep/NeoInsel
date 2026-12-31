import AppKit

enum MediaPlayer: String {
    case music = "Music"
    case spotify = "Spotify"
    case safari = "Safari"
    case chrome = "Google Chrome"

    var isBrowser: Bool { self == .safari || self == .chrome }

    var bundleID: String {
        switch self {
        case .music: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        case .safari: return "com.apple.Safari"
        case .chrome: return "com.google.Chrome"
        }
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

enum MediaCommand: String {
    case playPause = "playpause"
    case next = "next track"
    case previous = "previous track"
}

/// Liest Apple Music und Spotify aus und steuert sie über AppleScript.
final class MediaMonitor: NSObject {
    private let model: IslandModel
    private let queue = DispatchQueue(label: "NeoInsel.media")
    private var artworkKey = ""
    private lazy var browser = BrowserMonitor(model: model, media: self)

    init(model: IslandModel) {
        self.model = model
        super.init()
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(musicChanged(_:)),
                           name: Notification.Name("com.apple.Music.playerInfo"), object: nil,
                           suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(spotifyChanged(_:)),
                           name: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil,
                           suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appQuit(_:)),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        refresh(.music)
        refresh(.spotify)
        browser.start()
    }

    func send(_ command: MediaCommand) {
        guard let player = model.track?.player, player.isRunning else { return }
        if player.isBrowser {
            browser.send(command)
            return
        }
        queue.async {
            _ = Self.runScript("tell application \"\(player.rawValue)\" to \(command.rawValue)")
        }
    }

    // MARK: Ereignisse

    @objc private func musicChanged(_ note: Notification) { handle(note, from: .music) }
    @objc private func spotifyChanged(_ note: Notification) { handle(note, from: .spotify) }

    @objc private func appQuit(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if let player = model.track?.player, app?.bundleIdentifier == player.bundleID { clear() }
    }

    private func handle(_ note: Notification, from player: MediaPlayer) {
        guard let info = note.userInfo else { return }
        let state = (info["Player State"] as? String ?? "").lowercased()
        if state == "stopped" {
            if model.track?.player == player { clear() }
            return
        }
        let playing = state == "playing"
        // Ein pausierter Player verdrängt keinen, der gerade spielt.
        if !playing, let current = model.track, current.player != player, current.isPlaying { return }

        let title = info["Name"] as? String ?? "Unbekannter Titel"
        let artist = info["Artist"] as? String ?? ""
        let milliseconds = (info["Total Time"] as? NSNumber) ?? (info["Duration"] as? NSNumber)
        var position = (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0
        if info["Playback Position"] == nil, let old = model.track, old.player == player, old.title == title {
            position = old.position(at: Date())
        }
        apply(TrackInfo(player: player, title: title, artist: artist,
                        duration: (milliseconds?.doubleValue ?? 0) / 1000,
                        position: position, measuredAt: Date(), isPlaying: playing))
        refresh(player)
    }

    // MARK: Browser

    /// Läuft Apple Music oder Spotify, hat das Vorrang vor dem Browser.
    func showBrowser(_ track: TrackInfo, artwork url: URL?) {
        if let current = model.track, !current.player.isBrowser, current.isPlaying || !track.isPlaying { return }
        if model.track != track { model.track = track }
        let key = "\(track.player.rawValue)|\(track.title)|\(url?.absoluteString ?? "")"
        guard key != artworkKey else { return }
        artworkKey = key
        model.artwork = nil
        guard let url = url else { return }
        queue.async { [weak self] in
            guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { return }
            DispatchQueue.main.async {
                guard let self = self, self.artworkKey == key else { return }
                self.model.artwork = image
            }
        }
    }

    func clearBrowser() {
        if model.track?.player.isBrowser == true { clear() }
    }

    func showBrowserTab() { browser.revealTab() }

    private func clear() {
        model.track = nil
        model.artwork = nil
        artworkKey = ""
    }

    private func apply(_ track: TrackInfo) {
        model.track = track
        let key = "\(track.player.rawValue)|\(track.title)|\(track.artist)"
        guard key != artworkKey else { return }
        artworkKey = key
        model.artwork = nil
        loadArtwork(for: track.player, key: key)
    }

    // MARK: AppleScript

    /// Holt Titel und genaue Position direkt aus dem Player.
    private func refresh(_ player: MediaPlayer) {
        guard player.isRunning else { return }
        let script = """
        tell application "\(player.rawValue)"
            if player state is stopped then return ""
            set t to current track
            return ((player state is playing) as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & ((duration of t) as text) & linefeed & ((player position) as text)
        end tell
        """
        queue.async { [weak self] in
            guard let output = Self.runScript(script) else { return }
            let measured = Date()
            let lines = output.components(separatedBy: "\n")
            guard lines.count >= 5 else { return }
            let playing = lines[0] == "true"
            var duration = Self.number(lines[3])
            if player == .spotify { duration /= 1000 }
            let track = TrackInfo(player: player, title: lines[1], artist: lines[2], duration: duration,
                                  position: Self.number(lines[4]), measuredAt: measured, isPlaying: playing)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !playing, let current = self.model.track, current.player != player, current.isPlaying { return }
                self.apply(track)
            }
        }
    }

    private func loadArtwork(for player: MediaPlayer, key: String) {
        queue.async { [weak self] in
            var data: Data?
            switch player {
            case .music:
                let output = Self.runScript("tell application \"Music\" to get raw data of artwork 1 of current track")
                data = output.flatMap(Self.dataFromAppleScript)
            case .spotify:
                let output = Self.runScript("tell application \"Spotify\" to get artwork url of current track")
                if let text = output, let url = URL(string: text), url.scheme == "https" {
                    data = try? Data(contentsOf: url)
                }
            case .safari, .chrome:
                break
            }
            guard let bytes = data, let image = NSImage(data: bytes) else { return }
            DispatchQueue.main.async {
                guard let self = self, self.artworkKey == key else { return }
                self.model.artwork = image
            }
        }
    }

    static func runScript(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .newlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Deutsche Systeme liefern Kommazahlen wie "123,4".
    static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    /// AppleScript gibt Bilder als «data tdta89504E47...» aus.
    static func dataFromAppleScript(_ text: String) -> Data? {
        guard text.hasPrefix("«data "), text.hasSuffix("»") else { return nil }
        let hex = Array(text.utf8.dropFirst("«data ".utf8.count + 4).dropLast("»".utf8.count))
        guard hex.count >= 2, hex.count % 2 == 0 else { return nil }
        func nibble(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: return byte - 48
            case 65...70: return byte - 55
            case 97...102: return byte - 87
            default: return nil
            }
        }
        var result = Data(capacity: hex.count / 2)
        for index in stride(from: 0, to: hex.count, by: 2) {
            guard let high = nibble(hex[index]), let low = nibble(hex[index + 1]) else { return nil }
            result.append(high << 4 | low)
        }
        return result
    }
}
