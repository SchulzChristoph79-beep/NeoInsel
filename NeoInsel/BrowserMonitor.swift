import AppKit
import CoreAudio

/// Zeigt Videos und Musik aus Safari und Chrome.
/// Gefragt wird der Browser nur, wenn er gerade Ton abspielt oder sein Titel schon in der Insel steht.
/// Es werden nur Tabs der unten genannten Seiten gelesen, und alles bleibt auf dem Mac.
final class BrowserMonitor {
    private struct Candidate {
        var tab: BrowserTab
        var isFront: Bool
        var url: String
        var title: String
    }

    private struct PageState {
        var isPlaying: Bool
        var position: Double
        var duration: Double
        var artist: String
    }

    private static let sites: [(host: String, name: String)] = [
        ("youtube.com/watch", "YouTube"), ("youtube.com/shorts", "YouTube"), ("youtube.com/live", "YouTube"),
        ("music.youtube.com", "YouTube Music"), ("open.spotify.com", "Spotify"), ("soundcloud.com", "SoundCloud"),
        ("twitch.tv", "Twitch"), ("vimeo.com", "Vimeo"), ("netflix.com/watch", "Netflix"),
        ("ardmediathek.de", "ARD Mediathek"), ("ardaudiothek.de", "ARD Audiothek"), ("zdf.de", "ZDF"),
        ("arte.tv", "ARTE"), ("rtl.lu", "RTL")
    ]

    // Ohne doppelte Anführungszeichen, damit der Text in AppleScript passt.
    private static let findPlayer = "var a=Array.from(document.querySelectorAll('video,audio'));"
        + "var v=a.find(function(x){return !x.paused})||a[0];"

    private let model: IslandModel
    private weak var media: MediaMonitor?
    private let queue = DispatchQueue(label: "NeoInsel.browser")
    private var timer: Timer?
    private var isBusy = false
    private var pauseUntil = Date.distantPast

    init(model: IslandModel, media: MediaMonitor) {
        self.model = model
        self.media = media
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    // MARK: Abfrage

    private func poll() {
        guard !isBusy, Date() > pauseUntil else { return }
        let shown = model.track.flatMap { $0.player.isBrowser ? $0 : nil }
        // Apple Music und Spotify haben Vorrang.
        if let track = model.track, !track.player.isBrowser, track.isPlaying { return }

        let sounding = Self.soundingBrowsers()
        guard let browser = sounding.first(where: { $0.isRunning }) ?? shown?.player else { return }
        guard browser.isRunning else {
            media?.clearBrowser()
            return
        }
        let hasSound = sounding.contains(browser)
        isBusy = true
        queue.async { [weak self] in
            let list = Self.candidates(in: browser)
            let track = list.flatMap { Self.bestTrack(from: $0, browser: browser, hasSound: hasSound, shown: shown?.tab) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isBusy = false
                guard list != nil else {
                    // Zugriff abgelehnt oder Browser antwortet nicht: eine Weile in Ruhe lassen.
                    self.pauseUntil = Date().addingTimeInterval(30)
                    self.media?.clearBrowser()
                    return
                }
                guard let (new, url) = track else {
                    self.media?.clearBrowser()
                    return
                }
                // Pausierte Videos nur weiter zeigen, wenn sie schon in der Insel stehen.
                if !new.isPlaying && shown == nil { return }
                self.media?.showBrowser(self.smoothed(new), artwork: Self.thumbnail(for: url))
            }
        }
    }

    /// Kleine Abweichungen der Position nicht jedes Mal neu melden.
    private func smoothed(_ new: TrackInfo) -> TrackInfo {
        guard let old = model.track, old.isPlaying == new.isPlaying,
              abs(old.position(at: Date()) - new.position(at: Date())) < 1.5 else { return new }
        var same = new
        same.position = old.position
        same.measuredAt = old.measuredAt
        return same
    }

    private static func bestTrack(from list: [Candidate], browser: MediaPlayer, hasSound: Bool,
                                  shown: BrowserTab?) -> (TrackInfo, String)? {
        // Zuerst der schon gezeigte Tab, dann der sichtbare.
        let sorted = list.sorted { rank($0, shown) > rank($1, shown) }
        var fallback: (Candidate, PageState?)?
        for candidate in sorted.prefix(5) {
            let state = pageState(of: candidate.tab, in: browser)
            if state?.isPlaying == true { return (track(candidate, state, browser, true), candidate.url) }
            if fallback == nil { fallback = (candidate, state) }
        }
        guard let (candidate, state) = fallback else { return nil }
        // Ohne Zugriff auf die Seite zählt, ob der Browser Ton ausgibt.
        return (track(candidate, state, browser, state == nil && hasSound), candidate.url)
    }

    private static func rank(_ candidate: Candidate, _ shown: BrowserTab?) -> Int {
        (candidate.tab == shown ? 2 : 0) + (candidate.isFront ? 1 : 0)
    }

    private static func track(_ candidate: Candidate, _ state: PageState?, _ browser: MediaPlayer,
                              _ isPlaying: Bool) -> TrackInfo {
        let site = sites.first { candidate.url.contains($0.host) }?.name ?? browser.rawValue
        let artist = state?.artist ?? ""
        return TrackInfo(player: browser, title: cleanTitle(candidate.title),
                         artist: artist.isEmpty ? site : "\(artist) · \(site)",
                         duration: state?.duration ?? 0, position: state?.position ?? 0,
                         measuredAt: Date(), isPlaying: isPlaying, tab: candidate.tab, canControl: state != nil)
    }

    private static func cleanTitle(_ title: String) -> String {
        var text = title.replacingOccurrences(of: "^\\([0-9]+\\+?\\) ", with: "", options: .regularExpression)
        for ending in [" - YouTube Music", " - YouTube"] where text.hasSuffix(ending) {
            text = String(text.dropLast(ending.count))
        }
        return text.isEmpty ? "Video" : text
    }

    private static func thumbnail(for address: String) -> URL? {
        guard let parts = URLComponents(string: address), parts.host?.hasSuffix("youtube.com") == true else { return nil }
        var id = parts.queryItems?.first { $0.name == "v" }?.value
        if id == nil, parts.path.hasPrefix("/shorts/") || parts.path.hasPrefix("/live/") {
            id = parts.path.split(separator: "/").last.map(String.init)
        }
        guard let video = id, video.range(of: "^[A-Za-z0-9_-]{6,20}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(video)/mqdefault.jpg")
    }

    // MARK: AppleScript

    private static func candidates(in browser: MediaPlayer) -> [Candidate]? {
        let isSafari = browser == .safari
        let title = isSafari ? "name" : "title"
        let front = isSafari ? "index of current tab of w" : "active tab index of w"
        let filter = sites.map { "u contains \"\($0.host)\"" }.joined(separator: " or ")
        let script = """
        set sep to character id 31
        set out to "ok"
        tell application "\(browser.rawValue)"
            repeat with w in windows
                try
                    set f to \(front)
                    repeat with i from 1 to (count of tabs of w)
                        try
                            set u to (URL of tab i of w) as text
                            if \(filter) then
                                set out to out & linefeed & ((id of w) as text) & sep & (i as text) & sep & ((i = f) as text) & sep & u & sep & (\(title) of tab i of w)
                            end if
                        end try
                    end repeat
                end try
            end repeat
        end tell
        return out
        """
        guard let output = MediaMonitor.runScript(script) else { return nil }
        return output.components(separatedBy: "\n").dropFirst().compactMap { line in
            let parts = line.components(separatedBy: "\u{1F}")
            guard parts.count >= 5, let window = Int(parts[0]), let index = Int(parts[1]) else { return nil }
            return Candidate(tab: BrowserTab(windowID: window, index: index), isFront: parts[2] == "true",
                             url: parts[3], title: parts[4])
        }
    }

    /// Klappt nur, wenn im Browser "JavaScript von Apple-Events erlauben" eingeschaltet ist.
    private static func runInPage(_ code: String, tab: BrowserTab, browser: MediaPlayer) -> String? {
        let target = "tab \(tab.index) of window id \(tab.windowID)"
        let command = browser == .safari
            ? "do JavaScript \"\(code)\" in \(target)"
            : "execute \(target) javascript \"\(code)\""
        return MediaMonitor.runScript("tell application \"\(browser.rawValue)\" to \(command)")
    }

    private static func pageState(of tab: BrowserTab, in browser: MediaPlayer) -> PageState? {
        let code = "(function(){" + findPlayer + "if(!v)return 'none';"
            + "var m=navigator.mediaSession&&navigator.mediaSession.metadata;"
            + "return [v.paused?0:1,v.currentTime,isFinite(v.duration)?v.duration:0,m?m.artist:''].join('|')})()"
        guard let output = runInPage(code, tab: tab, browser: browser) else { return nil }
        let parts = output.components(separatedBy: "|")
        guard parts.count >= 4 else { return nil }
        return PageState(isPlaying: parts[0] == "1", position: Double(parts[1]) ?? 0, duration: Double(parts[2]) ?? 0,
                         artist: parts[3...].joined(separator: "|"))
    }

    // MARK: Steuerung

    func send(_ command: MediaCommand) {
        guard let track = model.track, let tab = track.tab else { return }
        let action: String
        switch command {
        case .playPause: action = "v.paused?v.play():v.pause();"
        case .next: action = "v.currentTime+=10;"
        case .previous: action = "v.currentTime-=10;"
        }
        let code = "(function(){" + Self.findPlayer + "if(v){" + action + "}return 'ok'})()"
        queue.async { [weak self] in
            _ = Self.runInPage(code, tab: tab, browser: track.player)
            DispatchQueue.main.async { self?.poll() }
        }
    }

    func revealTab() {
        guard let track = model.track, let tab = track.tab else { return }
        let window = "window id \(tab.windowID)"
        let select = track.player == .safari
            ? "set current tab of \(window) to tab \(tab.index) of \(window)"
            : "set active tab index of \(window) to \(tab.index)"
        let script = """
        tell application "\(track.player.rawValue)"
            \(select)
            set index of \(window) to 1
            activate
        end tell
        """
        queue.async { _ = MediaMonitor.runScript(script) }
    }

    // MARK: Ton

    /// Browser, die gerade Ton ausgeben. Safari spielt über einen WebKit-Hilfsprozess ab.
    private static func soundingBrowsers() -> [MediaPlayer] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var result: [MediaPlayer] = []
        for process in AudioMonitor.objectList(system, AudioMonitor.address(kAudioHardwarePropertyProcessObjectList)) {
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var address = AudioMonitor.address(kAudioProcessPropertyIsRunningOutput)
            guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == noErr, running == 1 else { continue }

            var name: Unmanaged<CFString>?
            size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            address = AudioMonitor.address(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &name) == noErr,
                  let id = name?.takeRetainedValue() as String? else { continue }
            if id.hasPrefix("com.apple.WebKit") || id.hasPrefix("com.apple.Safari") { result.append(.safari) }
            if id.hasPrefix("com.google.Chrome") { result.append(.chrome) }
        }
        return result
    }
}
