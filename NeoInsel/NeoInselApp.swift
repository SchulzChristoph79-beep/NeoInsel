import SwiftUI
import AppKit

@main
struct NeoInselApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Kein Symbol in der Menüleiste: Das Menü steckt im Zahnrad der aufgeklappten Insel.
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: IslandWindowController?
    private var media: MediaMonitor?
    private var power: PowerMonitor?
    private var audio: AudioMonitor?
    private var brightness: BrightnessMonitor?
    private var events: CalendarMonitor?
    private var weather: WeatherMonitor?
    private var football: FootballMonitor?

    /// Ein Klick auf das Dock-Symbol holt eine ausgeblendete Insel zurück.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        IslandModel.shared.isVisible = true
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = IslandModel.shared
        window = IslandWindowController(model: model)
        media = MediaMonitor(model: model)
        model.mediaControl = media
        power = PowerMonitor(model: model)
        audio = AudioMonitor(model: model)
        model.audioControl = audio
        brightness = BrightnessMonitor(model: model)
        events = CalendarMonitor(model: model)
        weather = WeatherMonitor(model: model)
        football = FootballMonitor(model: model)
    }
}
