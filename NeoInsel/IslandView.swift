import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct IslandView: View {
    @ObservedObject var model: IslandModel

    private let spring = Animation.spring(response: 0.4, dampingFraction: 0.74)

    var body: some View {
        let mode = model.mode
        let size = model.size

        ZStack(alignment: .top) {
            content(for: mode)
                .frame(width: size.width, height: size.height)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius(for: mode, height: size.height),
                                            style: .continuous))
                .opacity(mode == .hidden ? 0 : 1)
                .onDrop(of: [UTType.fileURL], isTargeted: $model.isDropTarget) { providers in
                    receive(providers)
                }

            if model.showsBubble {
                TimerRing(model: model)
                    .padding(5)
                    .frame(width: model.pillHeight, height: model.pillHeight)
                    .background(Circle().fill(Color.black))
                    .offset(x: size.width / 2 + model.pillHeight / 2 + 6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.top, IslandWindowController.topGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: mode)
        .animation(spring, value: size)
        .animation(spring, value: model.showsBubble)
        .environment(\.colorScheme, .dark)
    }

    private func receive(_ providers: [NSItemProvider]) -> Bool {
        let files = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        for provider in files {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url = url else { return }
                DispatchQueue.main.async { IslandModel.shared.addToShelf(url) }
            }
        }
        return !files.isEmpty
    }

    private func cornerRadius(for mode: IslandMode, height: CGFloat) -> CGFloat {
        mode == .expanded ? 30 : height / 2
    }

    @ViewBuilder
    private func content(for mode: IslandMode) -> some View {
        switch mode {
        case .hidden:
            Color.clear
        case .idle:
            HStack {
                Spacer()
                if model.micInUse { MicDot() }
            }
            .padding(.horizontal, 10)
        case .compact:
            CompactView(model: model).transition(.opacity)
        case .alert:
            if let alert = model.alert { AlertView(alert: alert).transition(.opacity) }
        case .expanded:
            ExpandedView(model: model).transition(.opacity)
        }
    }
}

private struct MicDot: View {
    var body: some View {
        Circle().fill(Color.orange).frame(width: 7, height: 7)
    }
}

private struct CompactView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(spacing: 6) {
            if model.isPlaying {
                Artwork(image: model.artwork, side: model.pillHeight - 8, radius: 5)
                Spacer()
                if model.micInUse { MicDot() }
                Equalizer()
            } else if model.hasTimer {
                Image(systemName: "timer").foregroundColor(.orange)
                Spacer()
                if model.micInUse { MicDot() }
                TimerText(model: model, size: 13)
            } else if let match = model.match {
                Image(systemName: "soccerball").foregroundColor(.white)
                Text("\(match.home) \(match.score) \(match.away)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                if model.micInUse { MicDot() }
            }
        }
        .padding(.horizontal, 9)
    }
}

private struct AlertView: View {
    let alert: IslandAlert

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: alert.icon).foregroundColor(alert.tint)
            Text(alert.title).foregroundColor(.white).lineLimit(1)
            Spacer()
            if let level = alert.level {
                ProgressBar(value: level).frame(width: 120)
            } else {
                Text(alert.detail).foregroundColor(alert.tint).lineLimit(1).layoutPriority(1)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 16)
    }
}

private struct ExpandedView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        VStack(spacing: 12) {
            if let track = model.track {
                MediaSection(model: model, track: track)
            }
            if let event = model.nextEvent {
                EventRow(event: event)
            }
            if let match = model.match {
                MatchRow(match: match)
            }
            TimerSection(model: model)
            if model.showsShelf {
                ShelfRow(model: model)
            }
            StatusRow(model: model)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

private struct MediaSection: View {
    @ObservedObject var model: IslandModel
    let track: TrackInfo

    private var isBrowser: Bool { track.player.isBrowser }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Artwork(image: model.artwork, side: 44, radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text(track.artist).font(.system(size: 12)).foregroundColor(.gray)
                }
                .lineLimit(1)
                Spacer()
                if track.isPlaying { Equalizer() }
            }
            if track.duration > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let position = track.position(at: context.date)
                HStack(spacing: 8) {
                    Text(clockText(position))
                    ProgressBar(value: track.duration > 0 ? position / track.duration : 0)
                    Text(clockText(track.duration))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundColor(.gray)
            }
            }
            if track.canControl {
            HStack(spacing: 34) {
                IconButton(icon: isBrowser ? "gobackward.10" : "backward.fill", size: 16,
                           label: isBrowser ? "10 Sekunden zurück" : "Zurück") { model.mediaControl?.send(.previous) }
                IconButton(icon: track.isPlaying ? "pause.fill" : "play.fill", size: 22,
                           label: track.isPlaying ? "Pause" : "Wiedergabe") { model.mediaControl?.send(.playPause) }
                IconButton(icon: isBrowser ? "goforward.10" : "forward.fill", size: 16,
                           label: isBrowser ? "10 Sekunden vor" : "Weiter") { model.mediaControl?.send(.next) }
            }
            .frame(height: 26)
            } else {
                PillButton(text: "Tab anzeigen", tint: .gray) { model.mediaControl?.showBrowserTab() }
            }
        }
    }
}

private struct TimerSection: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(spacing: 8) {
            if model.hasTimer {
                TimerRing(model: model).frame(width: 26, height: 26)
                TimerText(model: model, size: 22)
                Spacer()
                PillButton(text: "+1 Min.", tint: .gray) { model.addMinute() }
                IconButton(icon: model.timerPausedRemaining == nil ? "pause.circle.fill" : "play.circle.fill",
                           size: 24, tint: .orange,
                           label: model.timerPausedRemaining == nil ? "Timer anhalten" : "Timer fortsetzen") {
                    model.toggleTimerPause()
                }
                IconButton(icon: "xmark.circle.fill", size: 24, tint: .gray, label: "Timer beenden") {
                    model.stopTimer()
                }
            } else {
                Image(systemName: "timer").foregroundColor(.orange)
                Spacer()
                ForEach([5, 10, 15, 25], id: \.self) { minutes in
                    PillButton(text: "\(minutes) Min.", tint: .orange) { model.startTimer(minutes: minutes) }
                }
            }
        }
        .frame(height: 34)
    }
}

private struct MatchRow: View {
    let match: MatchInfo

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "soccerball").foregroundColor(.white)
            Text(line).foregroundColor(.white)
            Spacer()
            Text(status).foregroundColor(match.isLive ? .red : .gray).layoutPriority(1)
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .lineLimit(1)
        .frame(height: 20)
    }

    private var line: String {
        let middle = match.isLive || match.isFinished ? match.score : "–"
        return "\(match.home) \(middle) \(match.away)"
    }

    private var status: String {
        if match.isLive { return "Live" }
        if match.isFinished { return "Beendet" }
        return match.kickoff.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).hour().minute())
    }
}

private struct EventRow: View {
    let event: NextEvent

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 4, height: 18)
            Text(event.title).foregroundColor(.white)
            Spacer()
            TimelineView(.periodic(from: .now, by: 10)) { context in
                Text(timeText(now: context.date)).foregroundColor(.gray)
            }
            .layoutPriority(1)
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
        .frame(height: 20)
    }

    private func timeText(now: Date) -> String {
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "Jetzt" }
        if minutes < 60 { return "in \(minutes) Min." }
        let clock = event.start.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(event.start, inSameDayAs: now) ? clock : "Morgen, \(clock)"
    }
}

private struct ShelfRow: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(spacing: 6) {
            if model.shelf.isEmpty {
                Label("Hier ablegen", systemImage: "tray.and.arrow.down.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.cyan)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(model.shelf, id: \.self) { url in
                    ShelfItem(url: url) { model.removeFromShelf(url) }
                }
                Spacer(minLength: 0)
                IconButton(icon: "trash", size: 13, tint: .gray, label: "Ablage leeren") {
                    model.shelf.removeAll()
                }
                .help("Ablage leeren (die Dateien bleiben erhalten)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 62)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(model.isDropTarget ? 0.2 : 0.08))
        )
    }
}

private struct ShelfItem: View {
    let url: URL
    let remove: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 32, height: 32)
            Text(url.lastPathComponent)
                .font(.system(size: 9))
                .foregroundColor(.gray)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: 50)
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Aus der Ablage entfernen", action: remove)
        }
        .help(url.lastPathComponent)
    }
}

private struct StatusRow: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 5)) { context in
                Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            }
            Spacer()
            if model.micInUse {
                MicDot()
            }
            if model.showWeather, let weather = model.weather {
                Image(systemName: weather.symbol)
                Text("\(weather.temperature)°")
            }
            if let level = model.batteryLevel {
                Image(systemName: model.isPluggedIn ? "bolt.fill" : "battery.75percent")
                    .foregroundColor(batteryColor(level))
                Text("\(level) %")
            }
            OutputMenu(model: model)
            IslandMenu(model: model)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundColor(.gray)
        .lineLimit(1)
    }

    private func batteryColor(_ level: Int) -> Color {
        if model.isPluggedIn { return .green }
        return level <= 20 ? .red : .gray
    }
}

// MARK: Bausteine

private struct Artwork: View {
    let image: NSImage?
    let side: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let image = image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom)
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.5))
                    .foregroundColor(.white)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

private struct Equalizer: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(Color.pink)
                        .frame(width: 2.5, height: barHeight(index, time))
                }
            }
            .frame(width: 18, height: 14)
            .animation(.easeInOut(duration: 0.2), value: time)
        }
    }

    private func barHeight(_ index: Int, _ time: Double) -> CGFloat {
        let wave = sin(time * (4.0 + Double(index) * 1.3) + Double(index) * 2.0)
        return CGFloat(8.0 + wave * 5.0)
    }
}

private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule().fill(Color.white)
                    .frame(width: geometry.size.width * CGFloat(min(max(value, 0), 1)))
            }
        }
        .frame(height: 4)
    }
}

private struct TimerText: View {
    @ObservedObject var model: IslandModel
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Text(clockText(model.timerRemaining(at: context.date)))
                .font(.system(size: size, weight: .semibold).monospacedDigit())
                .foregroundColor(Color.orange)
        }
    }
}

private struct TimerRing: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let rest = model.timerRemaining(at: context.date)
            let total = model.timerTotal
            let part = total > 0 ? rest / total : 0
            ZStack {
                Circle().stroke(Color.orange.opacity(0.3), lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(part))
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

private struct IconButton: View {
    let icon: String
    let size: CGFloat
    var tint: Color = .white
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .foregroundColor(tint)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct PillButton: View {
    let text: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint == .gray ? .white : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(tint.opacity(0.25)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
