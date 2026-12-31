import SwiftUI
import AppKit
import ServiceManagement

/// Einstellungen und Befehle hinter dem Zahnrad.
struct IslandMenu: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        Menu {
            Menu("Timer starten") {
                ForEach([1, 5, 10, 15, 25, 45], id: \.self) { minutes in
                    Button("\(minutes) Min.") { model.startTimer(minutes: minutes) }
                }
            }
            Menu("Fußball") {
                Picker("Liga", selection: $model.league) {
                    Text("Bundesliga").tag("bl1")
                    Text("2. Bundesliga").tag("bl2")
                    Text("3. Liga").tag("bl3")
                    Text("DFB-Pokal").tag("dfb")
                }
                Picker("Team", selection: $model.favoriteTeam) {
                    Text("Keins").tag("")
                    ForEach(teamChoices, id: \.self) { team in
                        Text(team).tag(team)
                    }
                }
            }
            Button("Testanzeige") {
                model.show(IslandAlert(icon: "sparkles", title: "Hallo!", detail: "Insel läuft", tint: .cyan))
            }
            Divider()
            Button("Insel ausblenden (Dock-Symbol holt sie zurück)") { model.isVisible = false }
            Toggle("Nur bei Aktivität anzeigen", isOn: $model.onlyWhenActive)
            Toggle("Wetter anzeigen", isOn: $model.showWeather)
            Toggle("Beim Anmelden starten", isOn: Binding(
                get: { SMAppService.mainApp.status == .enabled },
                set: { setLoginItem($0) }
            ))
            Divider()
            Button("NeoInsel beenden") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape.fill")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Einstellungen")
    }

    private var teamChoices: [String] {
        let saved = model.favoriteTeam
        return saved.isEmpty || model.teams.contains(saved) ? model.teams : [saved] + model.teams
    }

    private func setLoginItem(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            model.show(IslandAlert(icon: "exclamationmark.triangle.fill", title: "Autostart",
                                   detail: "Nicht möglich", tint: .orange))
        }
    }
}

/// Wechselt zwischen Lautsprechern, Kopfhörern und anderen Ausgabegeräten.
struct OutputMenu: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        Menu {
            Picker("Tonausgabe", selection: Binding(
                get: { model.currentOutput },
                set: { model.audioControl?.selectOutput($0) }
            )) {
                ForEach(model.outputs) { output in
                    Text(output.name).tag(output.id)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "hifispeaker.fill")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Tonausgabe wählen")
    }
}
