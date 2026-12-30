import SwiftUI
import EventKit

/// Sucht den nächsten Termin und erinnert zehn Minuten vorher.
final class CalendarMonitor {
    private let model: IslandModel
    private let store = EKEventStore()
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var announced = Set<String>()

    init(model: IslandModel) {
        self.model = model
        store.requestFullAccessToEvents { [weak self] granted, _ in
            guard granted else { return }
            DispatchQueue.main.async { self?.start() }
        }
    }

    private func start() {
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.update() }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.update() }
        update()
    }

    private func update() {
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(24 * 3600), calendars: nil)
        // Bis fünf Minuten nach Beginn bleibt ein Termin als "Jetzt" stehen.
        let upcoming = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled && $0.startDate > now.addingTimeInterval(-300) }
            .sorted { $0.startDate < $1.startDate }

        guard let event = upcoming.first, let start = event.startDate else {
            if model.nextEvent != nil { model.nextEvent = nil }
            return
        }
        let title = event.title ?? "Termin"
        let color = event.calendar.map { Color(nsColor: $0.color) } ?? Color.red
        let next = NextEvent(title: title, start: start, color: color)
        if model.nextEvent != next { model.nextEvent = next }

        let rest = start.timeIntervalSince(now)
        let key = "\(title)|\(start.timeIntervalSince1970)"
        if rest > 0 && rest <= 600 && !announced.contains(key) {
            announced.insert(key)
            let minutes = Int((rest / 60).rounded(.up))
            model.show(IslandAlert(icon: "calendar", title: title, detail: "in \(minutes) Min.", tint: .red), seconds: 6)
        }
    }
}
