import Foundation
import CoreGraphics

/// Zeigt Änderungen der Bildschirmhelligkeit.
/// Apple bietet dafür keine öffentliche Schnittstelle. Fehlt die interne, bleibt die Anzeige einfach aus.
final class BrightnessMonitor {
    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32

    private let model: IslandModel
    private var read: GetBrightness?
    private var last: Float?
    private var timer: Timer?

    init(model: IslandModel) {
        self.model = model
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let library = dlopen(path, RTLD_LAZY),
              let symbol = dlsym(library, "DisplayServicesGetBrightness") else { return }
        read = unsafeBitCast(symbol, to: GetBrightness.self)
        last = current()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.check() }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        guard let value = current() else { return }
        let old = last ?? value
        last = value
        // Die automatische Helligkeit ändert sich langsam und soll nichts auslösen.
        let isShowing = model.alert?.title == "Helligkeit"
        guard abs(value - old) > (isShowing ? 0.002 : 0.025) else { return }
        model.show(IslandAlert(icon: "sun.max.fill", title: "Helligkeit", detail: "", tint: .yellow,
                               level: Double(value)), seconds: 1.5)
    }

    private func current() -> Float? {
        guard let read = read, let display = builtInDisplay() else { return nil }
        var value: Float = 0
        return read(display, &value) == 0 ? value : nil
    }

    private func builtInDisplay() -> CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(8, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}
