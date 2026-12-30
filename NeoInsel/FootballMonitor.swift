import Foundation
import Combine

/// Spielstände des Lieblingsteams von OpenLigaDB (freie Daten, von Freiwilligen gepflegt).
final class FootballMonitor {
    private struct Match: Decodable {
        struct Team: Decodable {
            let teamName: String
            let shortName: String?
            var label: String {
                guard let short = shortName, !short.isEmpty else { return teamName }
                return short
            }
        }
        struct Result: Decodable {
            let pointsTeam1: Int?
            let pointsTeam2: Int?
            let resultTypeID: Int?
        }
        struct Goal: Decodable {
            let scoreTeam1: Int?
            let scoreTeam2: Int?
        }
        let matchDateTimeUTC: String?
        let team1: Team
        let team2: Team
        let matchIsFinished: Bool
        let matchResults: [Result]?
        let goals: [Goal]?
    }

    private let model: IslandModel
    private var matches: [Match] = []
    private var timer: Timer?
    private var lastRequest = Date.distantPast
    private var subscriptions = Set<AnyCancellable>()

    init(model: IslandModel) {
        self.model = model
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
        model.$league.dropFirst().removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.matches = []
            self?.model.match = nil
            self?.load()
        }.store(in: &subscriptions)
        model.$favoriteTeam.dropFirst().removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.model.match = nil
            self?.evaluate()
        }.store(in: &subscriptions)
        load()
    }

    /// Während des Spiels jede Minute abfragen, sonst nur jede halbe Stunde.
    private func tick() {
        evaluate()
        var interval: Double = 30 * 60
        if let match = model.match, !match.isFinished, match.kickoff.timeIntervalSinceNow < 60 { interval = 55 }
        if Date().timeIntervalSince(lastRequest) >= interval { load() }
    }

    private func load() {
        lastRequest = Date()
        let league = model.league
        guard let url = URL(string: "https://api.openligadb.de/getmatchdata/\(league)") else { return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data = data, let result = try? JSONDecoder().decode([Match].self, from: data) else { return }
            DispatchQueue.main.async {
                guard let self = self, self.model.league == league else { return }
                self.matches = result
                let names = Set(result.flatMap { [$0.team1.teamName, $0.team2.teamName] }).sorted()
                if self.model.teams != names { self.model.teams = names }
                self.evaluate()
            }
        }.resume()
    }

    private func evaluate() {
        let team = model.favoriteTeam
        let own = matches.filter { !team.isEmpty && ($0.team1.teamName == team || $0.team2.teamName == team) }
        let now = Date()
        // Beendete Spiele verschwinden einen Tag nach dem Anpfiff.
        let info = own.compactMap(Self.info)
            .filter { !$0.isFinished || now.timeIntervalSince($0.kickoff) < 24 * 3600 }
            .min { $0.kickoff < $1.kickoff }
        let old = model.match
        guard info != old else { return }
        model.match = info

        if let new = info, let old = old, old.kickoff == new.kickoff, old.home == new.home, old.score != new.score {
            let isGoal = new.homeScore + new.awayScore > old.homeScore + old.awayScore
            model.show(IslandAlert(icon: "soccerball", title: isGoal ? "Tor!" : "Neuer Stand",
                                   detail: "\(new.home) \(new.score) \(new.away)", tint: .green), seconds: 6)
        }
    }

    private static func info(_ match: Match) -> MatchInfo? {
        guard let text = match.matchDateTimeUTC, let kickoff = ISO8601DateFormatter().date(from: text) else { return nil }
        var home = 0
        var away = 0
        for goal in match.goals ?? [] {
            let first = goal.scoreTeam1 ?? 0
            let second = goal.scoreTeam2 ?? 0
            if first + second > home + away {
                home = first
                away = second
            }
        }
        if match.matchIsFinished, let final = match.matchResults?.first(where: { $0.resultTypeID == 2 }),
           let first = final.pointsTeam1, let second = final.pointsTeam2 {
            home = first
            away = second
        }
        let elapsed = Date().timeIntervalSince(kickoff)
        // Fehlt der Abpfiff in den Daten, gilt das Spiel nach drei Stunden nicht mehr als live.
        let live = !match.matchIsFinished && elapsed >= 0 && elapsed < 3 * 3600
        return MatchInfo(home: match.team1.label, away: match.team2.label, homeScore: home, awayScore: away,
                         kickoff: kickoff, isLive: live, isFinished: match.matchIsFinished || elapsed >= 3 * 3600)
    }
}
