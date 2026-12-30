import SwiftUI
import AppKit
import Combine

/// Randloses Fenster, das über der Menüleiste liegen darf und keinen Fokus stiehlt.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // macOS schiebt Fenster sonst unter die Menüleiste.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class IslandHostingView: NSHostingView<IslandView> {
    // Der erste Klick soll sofort einen Knopf auslösen.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandWindowController {
    static let topGap: CGFloat = 2
    private let canvas = CGSize(width: 460, height: 410)

    private let model: IslandModel
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var hoverTimer: Timer?
    private var insideSince: Date?
    private var isMenuOpen = false
    private var outsideSince: Date?
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var subscriptions = Set<AnyCancellable>()

    init(model: IslandModel) {
        self.model = model
        panel = IslandPanel(contentRect: NSRect(origin: .zero, size: canvas),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true

        let host = IslandHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: canvas)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        place()
        panel.orderFrontRegardless()

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.place() }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak self] _ in self?.isMenuOpen = true }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .sink { [weak self] _ in self?.isMenuOpen = false }
            .store(in: &subscriptions)

        if let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged], handler: { [weak self] event in
            self?.globalEvent(event)
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            self?.checkMouse()
            return event
        }) { monitors.append(monitor) }
    }

    /// Bildschirm mit der Menüleiste.
    private var screen: NSScreen? { NSScreen.screens.first }

    private func place() {
        guard let screen = screen else { return }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        model.pillHeight = menuBar > 10 ? min(max(menuBar - 4, 22), 34) : 26
        let origin = NSPoint(x: screen.frame.midX - canvas.width / 2,
                             y: screen.frame.maxY - canvas.height)
        panel.setFrame(NSRect(origin: origin, size: canvas), display: true)
    }

    private var islandRect: NSRect {
        guard let screen = screen else { return .zero }
        let size = model.size
        return NSRect(x: screen.frame.midX - size.width / 2,
                      y: screen.frame.maxY - Self.topGap - size.height,
                      width: size.width,
                      // Bis an den oberen Bildschirmrand reichen.
                      height: size.height + Self.topGap + 1)
    }

    private func globalEvent(_ event: NSEvent) {
        let count = NSPasteboard(name: .drag).changeCount
        switch event.type {
        case .leftMouseDown:
            dragCount = count
        case .leftMouseDragged:
            // Nur reagieren, wenn wirklich etwas gezogen wird, nicht beim Verschieben von Fenstern.
            if count != dragCount { checkMouse() }
        default:
            checkMouse()
        }
    }

    /// Außerhalb der Insel gehen alle Klicks an die Programme darunter.
    private func checkMouse() {
        let inside = model.isVisible && islandRect.contains(NSEvent.mouseLocation)
        if inside {
            outsideSince = nil
            if insideSince == nil { insideSince = Date() }
            panel.ignoresMouseEvents = model.mode == .hidden
            startHoverTimer()
        } else {
            insideSince = nil
            if outsideSince == nil { outsideSince = Date() }
            panel.ignoresMouseEvents = true
        }
    }

    /// Läuft nur, solange die Maus auf der Insel ist oder die Insel offen ist.
    private func startHoverTimer() {
        guard hoverTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.hoverTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func hoverTick() {
        checkMouse()
        let now = Date()
        if let since = insideSince, !model.isExpanded, now.timeIntervalSince(since) > 0.2 {
            model.isExpanded = true
        }
        // Solange das Menü offen ist, bleibt auch die Insel offen.
        if isMenuOpen { return }
        // Beim Herausziehen einer Datei offen bleiben, bis die Maustaste losgelassen wird.
        if NSEvent.pressedMouseButtons & 1 == 1 && model.isExpanded { return }
        if let since = outsideSince, now.timeIntervalSince(since) > 0.3 {
            if model.isExpanded { model.isExpanded = false }
            hoverTimer?.invalidate()
            hoverTimer = nil
        }
    }
}
