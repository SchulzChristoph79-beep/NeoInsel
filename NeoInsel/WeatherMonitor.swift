import Foundation
import CoreLocation
import Combine

/// Holt das aktuelle Wetter von Open-Meteo. Gesendet wird nur ein auf etwa 10 km gerundeter Standort.
final class WeatherMonitor: NSObject, CLLocationManagerDelegate {
    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
        }
        let current: Current
    }

    private let model: IslandModel
    private let manager = CLLocationManager()
    private var timer: Timer?
    private var subscription: AnyCancellable?

    init(model: IslandModel) {
        self.model = model
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.delegate = self
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.update() }
        subscription = model.$showWeather.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.update()
        }
    }

    private func update() {
        guard model.showWeather else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: break
        default: manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { update() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return }
        load(latitude: place.latitude, longitude: place.longitude)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Beim nächsten Durchlauf wird es erneut versucht.
    }

    private func load(latitude: Double, longitude: Double) {
        let lat = (latitude * 10).rounded() / 10
        let lon = (longitude * 10).rounded() / 10
        let address = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&current=temperature_2m,weather_code,is_day"
        guard let url = URL(string: address) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let result = try? JSONDecoder().decode(Response.self, from: data) else { return }
            let info = WeatherInfo(temperature: Int(result.current.temperature_2m.rounded()),
                                   symbol: Self.symbol(result.current.weather_code, day: result.current.is_day == 1))
            DispatchQueue.main.async { self?.model.weather = info }
        }.resume()
    }

    private static func symbol(_ code: Int, day: Bool) -> String {
        switch code {
        case 0, 1: return day ? "sun.max.fill" : "moon.stars.fill"
        case 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}
