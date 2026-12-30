import Foundation
import IOKit.ps

/// Meldet Netzteil an/ab und niedrigen Akkustand.
final class PowerMonitor {
    private let model: IslandModel
    private var source: CFRunLoopSource?

    init(model: IslandModel) {
        self.model = model
        update(announce: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context = context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().update(announce: true)
        }, context)?.takeRetainedValue()
        if let source = source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    deinit {
        if let source = source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    private func update(announce: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }

        for item in list {
            guard let info = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = info[kIOPSCurrentCapacityKey] as? Int else { continue }

            let plugged = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let oldLevel = model.batteryLevel ?? level
            let wasPlugged = model.isPluggedIn
            if model.batteryLevel != level { model.batteryLevel = level }
            if wasPlugged != plugged { model.isPluggedIn = plugged }

            guard announce else { return }
            if plugged && !wasPlugged {
                model.show(IslandAlert(icon: "bolt.fill", title: "Netzteil verbunden", detail: "\(level) %", tint: .green))
            } else if !plugged && wasPlugged {
                model.show(IslandAlert(icon: "powerplug", title: "Akkubetrieb", detail: "\(level) %", tint: .white))
            } else if !plugged, [20, 10, 5].contains(where: { oldLevel > $0 && level <= $0 }) {
                model.show(IslandAlert(icon: "battery.25percent", title: "Akku fast leer", detail: "\(level) %", tint: .red),
                           seconds: 5)
            }
            return
        }
    }
}
