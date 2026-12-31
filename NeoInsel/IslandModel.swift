import SwiftUI
import AppKit

/// Kurze Meldung, die von selbst wieder verschwindet (Laden, Kopfhörer, Stumm ...).
struct IslandAlert: Equatable {
    var icon: String
    var title: String
    var detail: String
    var tint: Color
    /// 0...1: zeigt statt des Textes einen Balken (Lautstärke, Helligkeit).
    var level: Double? = nil
}

struct BrowserTab: Equatable {
    var windowID: Int
    var index: Int
}

struct AudioOutput: Identifiable, Equatable {
    var id: UInt32
    var name: String
}

struct NextEvent: Equatable {
    var title: String
    var start: Date
    var color: Color
}

struct WeatherInfo: Equatable {
    var temperature: Int
    var symbol: String
}

struct TrackInfo: Equatable {
    var player: MediaPlayer
    var title: String
    var artist: String
    var duration: Double
    var position: Double
    var measuredAt: Date
    var isPlaying: Bool
    /// Nur bei Videos im Browser gesetzt.
    var tab: BrowserTab? = nil
    var canControl = true

    func position(at date: Date) -> Double {
        let current = isPlaying ? position + date.timeIntervalSince(measuredAt) : position
        return min(max(current, 0), max(duration, 0))
    }
}

struct MatchInfo: Equatable {
    var home: String
    var away: String
    var homeScore: Int
    var awayScore: Int
    var kickoff: Date
    var isLive: Bool
    var isFinished: Bool

    var score: String { "\(homeScore):\(awayScore)" }
}

enum IslandMode: Equatable {
    case hidden, idle, compact, alert, expanded
}

/// Der gemeinsame Zustand der App. Wird nur auf dem Hauptthread verändert.
final class IslandModel: ObservableObject {
    static let shared = IslandModel()

    // Einstellungen
    @Published var isVisible: Bool {
        didSet { UserDefaults.standard.set(isVisible, forKey: "isVisible") }
    }
    @Published var onlyWhenActive: Bool {
        didSet { UserDefaults.standard.set(onlyWhenActive, forKey: "onlyWhenActive") }
    }

    @Published var showWeather: Bool {
        didSet { UserDefaults.standard.set(showWeather, forKey: "showWeather") }
    }

    @Published var league: String {
        didSet { UserDefaults.standard.set(league, forKey: "league") }
    }
    @Published var favoriteTeam: String {
        didSet { UserDefaults.standard.set(favoriteTeam, forKey: "favoriteTeam") }
    }

    // Anzeige
    @Published var isExpanded = false
    @Published var alert: IslandAlert?
    @Published var pillHeight: CGFloat = 26

    // Musik
    @Published var track: TrackInfo?
    @Published var artwork: NSImage?
    weak var mediaControl: MediaMonitor?

    // Tonausgabe
    @Published var outputs: [AudioOutput] = []
    @Published var currentOutput: UInt32 = 0
    weak var audioControl: AudioMonitor?

    // Timer
    @Published private(set) var timerEnd: Date?
    @Published private(set) var timerPausedRemaining: Double?
    @Published private(set) var timerTotal: Double = 0
    private var finishTimer: Timer?

    // System
    @Published var batteryLevel: Int?
    @Published var isPluggedIn = false
    @Published var micInUse = false

    @Published var nextEvent: NextEvent?
    @Published var weather: WeatherInfo?
    @Published var match: MatchInfo?
    @Published var teams: [String] = []

    // Ablage: merkt sich nur, wo die Dateien liegen. Kopiert oder verschoben wird nichts.
    @Published var shelf: [URL] = []
    @Published var isDropTarget = false
    static let shelfLimit = 5

    private var alertTimer: Timer?

    private init() {
        UserDefaults.standard.register(defaults: ["isVisible": true, "onlyWhenActive": false, "showWeather": true, "league": "bl1"])
        isVisible = UserDefaults.standard.bool(forKey: "isVisible")
        onlyWhenActive = UserDefaults.standard.bool(forKey: "onlyWhenActive")
        showWeather = UserDefaults.standard.bool(forKey: "showWeather")
        league = UserDefaults.standard.string(forKey: "league") ?? "bl1"
        favoriteTeam = UserDefaults.standard.string(forKey: "favoriteTeam") ?? ""
    }

    // MARK: Zustand und Größe

    var hasTimer: Bool { timerEnd != nil || timerPausedRemaining != nil }
    var isPlaying: Bool { track?.isPlaying == true }

    var mode: IslandMode {
        if !isVisible { return .hidden }
        if isExpanded { return .expanded }
        if alert != nil { return .alert }
        if isPlaying || hasTimer || match?.isLive == true { return .compact }
        if onlyWhenActive && !micInUse { return .hidden }
        return .idle
    }

    /// Musik und Timer gleichzeitig: Der Timer bekommt wie beim iPhone einen eigenen Kreis.
    var showsBubble: Bool { mode == .compact && isPlaying && hasTimer }

    var size: CGSize {
        switch mode {
        case .hidden: return CGSize(width: 40, height: 4)
        case .idle: return CGSize(width: 110, height: pillHeight)
        case .compact: return CGSize(width: 180, height: pillHeight)
        case .alert: return CGSize(width: 290, height: pillHeight + 10)
        case .expanded: return CGSize(width: 360, height: expandedHeight)
        }
    }

    var showsShelf: Bool { !shelf.isEmpty || isDropTarget }

    private var expandedHeight: CGFloat {
        var height: CGFloat = 104
        if track != nil { height += 114 }
        if nextEvent != nil { height += 32 }
        if match != nil { height += 32 }
        if showsShelf { height += 74 }
        return height
    }

    // MARK: Ablage

    func addToShelf(_ url: URL) {
        guard url.isFileURL, !shelf.contains(url) else { return }
        shelf.append(url)
        if shelf.count > Self.shelfLimit { shelf.removeFirst() }
    }

    func removeFromShelf(_ url: URL) {
        shelf.removeAll { $0 == url }
    }

    // MARK: Meldungen

    func show(_ newAlert: IslandAlert, seconds: Double = 3) {
        alertTimer?.invalidate()
        alert = newAlert
        alertTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.alert = nil
        }
    }

    // MARK: Timer

    func timerRemaining(at date: Date) -> Double {
        if let paused = timerPausedRemaining { return paused }
        guard let end = timerEnd else { return 0 }
        return max(end.timeIntervalSince(date), 0)
    }

    func startTimer(minutes: Int) {
        timerTotal = Double(minutes) * 60
        run(for: timerTotal)
    }

    func toggleTimerPause() {
        if let paused = timerPausedRemaining {
            run(for: paused)
        } else if timerEnd != nil {
            let rest = timerRemaining(at: Date())
            finishTimer?.invalidate()
            timerEnd = nil
            timerPausedRemaining = rest
        }
    }

    func addMinute() {
        guard hasTimer else { return }
        let rest = timerRemaining(at: Date()) + 60
        timerTotal = max(timerTotal, rest)
        if timerPausedRemaining != nil {
            timerPausedRemaining = rest
        } else {
            run(for: rest)
        }
    }

    func stopTimer() {
        finishTimer?.invalidate()
        finishTimer = nil
        timerEnd = nil
        timerPausedRemaining = nil
    }

    private func run(for seconds: Double) {
        finishTimer?.invalidate()
        timerPausedRemaining = nil
        let end = Date().addingTimeInterval(seconds)
        timerEnd = end
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            self?.timerFinished()
        }
        RunLoop.main.add(timer, forMode: .common)
        finishTimer = timer
    }

    private func timerFinished() {
        stopTimer()
        show(IslandAlert(icon: "bell.fill", title: "Timer", detail: "Fertig!", tint: .orange), seconds: 8)
        for index in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 1.2) {
                NSSound(named: "Glass")?.play()
            }
        }
    }
}

func clockText(_ seconds: Double) -> String {
    let total = Int(seconds.rounded(.up))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let rest = total % 60
    if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, rest) }
    return String(format: "%d:%02d", minutes, rest)
}
