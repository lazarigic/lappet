import AppKit
import Combine
import CoreLocation

enum WeatherError: Error {
    case offline, badResponse
}

/// Turns a position into a forecast.
///
/// To use another weather service, write a type that conforms to this protocol and pass it to
/// `WeatherService(provider:)` in `Services.make`. `OpenMeteoProvider` is the reference implementation.
protocol WeatherProvider: Sendable {
    /// `latitude` and `longitude` arrive already rounded to 0.1° (about 10 km).
    /// `completion` may be called on any queue.
    func forecast(latitude: Double, longitude: Double, place: String,
                  completion: @escaping @Sendable (Result<WeatherService.Snapshot, WeatherError>) -> Void)
}

/// Finds a position (the Mac's location or a city typed in Settings), rounds it and asks the
/// provider for the forecast. Only the rounded position leaves the Mac.
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Hour: Identifiable, Equatable, Sendable {
        let id: Date
        let temp: Double
        let code: Int
        let isDay: Bool
        let rainChance: Int
    }

    struct Day: Identifiable, Equatable, Sendable {
        let id: Date
        let code: Int
        let high: Double
        let low: Double
        let rainChance: Int
    }

    /// Temperatures are in the unit the provider chose (see `WeatherUnits`); `code` is a WMO weather code.
    struct Snapshot: Equatable, Sendable {
        let temp: Double
        let feelsLike: Double
        let code: Int
        let isDay: Bool
        let wind: Double
        let windUnit: String
        let high: Double
        let low: Double
        let rainChance: Int
        let hours: [Hour]
        let days: [Day]
        let place: String
        let updated: Date
    }

    enum State: Equatable {
        case idle, locating, loading, ready
        case locationDenied, locationOff
        case failed(String)
    }

    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var state: State = .idle
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: Key.enabled)
            if enabled { refresh() } else { cancelPending() }
        }
    }
    /// Empty = the Mac's current location.
    @Published var city: String {
        didSet { defaults.set(city, forKey: Key.city) }
    }

    private enum Key {
        static let enabled = "weather.enabled"
        static let city = "weather.city"
        static let lat = "weather.lat"
        static let lon = "weather.lon"
        static let place = "weather.place"
    }

    private let provider: WeatherProvider
    private let demo: Bool
    private let defaults = AppDefaults.store
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var timer: Timer?
    private var fetching = false
    private var waitingForLocation = false

    init(provider: WeatherProvider, demo: Bool = false) {
        self.provider = provider
        self.demo = demo
        defaults.register(defaults: [Key.enabled: true])
        enabled = defaults.bool(forKey: Key.enabled)
        city = defaults.string(forKey: Key.city) ?? ""
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        let timer = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    /// Called when the notch opens: refresh only when the data is older than 15 minutes.
    func refreshIfStale() {
        guard enabled, !fetching else { return }
        if let snapshot, Date().timeIntervalSince(snapshot.updated) < 15 * 60 { return }
        refresh()
    }

    func refresh() {
        guard enabled else { return }
        if demo {
            // Sample forecast: no location lookup and no network request.
            snapshot = DemoData.weather()
            state = .ready
            return
        }
        let trimmed = city.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            geocode(trimmed)
        } else {
            locate()
        }
    }

    /// Turning weather off drops what is in flight too: no lookup that was already on its way
    /// may start a forecast request afterwards.
    private func cancelPending() {
        waitingForLocation = false
        manager.stopUpdatingLocation()
        geocoder.cancelGeocode()
        snapshot = nil
        state = .idle
    }

    func applyCity(_ value: String) {
        city = value.trimmingCharacters(in: .whitespacesAndNewlines)
        snapshot = nil
        refresh()
    }

    func openLocationPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Location

    private func locate() {
        guard CLLocationManager.locationServicesEnabled() else {
            state = .locationOff
            fetchCached()
            return
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            state = .locating
            waitingForLocation = true
            NSApp.activate()
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            state = .locationDenied
            fetchCached()
        default:
            if snapshot == nil { state = .locating }
            waitingForLocation = true
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard waitingForLocation else { return }
            switch manager.authorizationStatus {
            case .notDetermined: break
            case .denied, .restricted:
                waitingForLocation = false
                state = .locationDenied
                fetchCached()
            default:
                manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let lat = location.coordinate.latitude, lon = location.coordinate.longitude
        MainActor.assumeIsolated {
            guard waitingForLocation else { return }
            waitingForLocation = false
            use(lat: lat, lon: lon, place: nil)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            guard waitingForLocation else { return }
            waitingForLocation = false
            NSLog("Lappet: location failed: \(error.localizedDescription)")
            if !fetchCached() { state = .failed(L("Location unavailable")) }
        }
    }

    /// Looks a typed city up with Apple's geocoder.
    private func geocode(_ name: String) {
        if snapshot == nil { state = .locating }
        geocoder.cancelGeocode()
        geocoder.geocodeAddressString(name) { [weak self] placemarks, _ in
            let mark = placemarks?.first
            let coordinate = mark?.location?.coordinate
            let place = mark?.locality ?? mark?.name ?? name
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard let coordinate else {
                        self.state = .failed(L("Could not find the city %@", name))
                        return
                    }
                    self.use(lat: coordinate.latitude, lon: coordinate.longitude, place: place)
                }
            }
        }
    }

    /// 0.1° is about 10 km: enough for a forecast, too coarse to say where you are.
    nonisolated static func rounded(_ degrees: Double) -> Double {
        (degrees * 10).rounded() / 10
    }

    private func use(lat: Double, lon: Double, place: String?) {
        guard enabled else { return }
        let rLat = Self.rounded(lat)
        let rLon = Self.rounded(lon)
        defaults.set(rLat, forKey: Key.lat)
        defaults.set(rLon, forKey: Key.lon)
        if let place {
            defaults.set(place, forKey: Key.place)
            fetch(lat: rLat, lon: rLon, place: place)
            return
        }
        // Name the place from the rounded position, so the exact one is never sent anywhere.
        geocoder.reverseGeocodeLocation(CLLocation(latitude: rLat, longitude: rLon)) { [weak self] placemarks, _ in
            let name = placemarks?.first?.locality ?? placemarks?.first?.administrativeArea
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let resolved = name ?? self.defaults.string(forKey: Key.place) ?? ""
                    self.defaults.set(resolved, forKey: Key.place)
                    self.fetch(lat: rLat, lon: rLon, place: resolved)
                }
            }
        }
    }

    /// Falls back to the last known position. Returns false when there is none.
    @discardableResult
    private func fetchCached() -> Bool {
        guard defaults.object(forKey: Key.lat) != nil else { return false }
        fetch(lat: defaults.double(forKey: Key.lat), lon: defaults.double(forKey: Key.lon),
              place: defaults.string(forKey: Key.place) ?? "")
        return true
    }

    private func fetch(lat: Double, lon: Double, place: String) {
        guard enabled, !fetching else { return }
        fetching = true
        if snapshot == nil { state = .loading }
        provider.forecast(latitude: lat, longitude: lon, place: place) { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.fetching = false
                    guard self.enabled else { return } // turned off while the request was out
                    switch result {
                    case .success(let snapshot):
                        self.snapshot = snapshot
                        self.state = .ready
                    case .failure(let error):
                        guard self.snapshot == nil else { return }
                        self.state = .failed(error == .offline ? L("No internet connection") : L("Forecast unavailable"))
                    }
                }
            }
        }
    }
}

// MARK: - Units

/// Fahrenheit and mph where the system's region uses them, Celsius and km/h elsewhere.
struct WeatherUnits: Equatable, Sendable {
    var fahrenheit: Bool
    var milesPerHour: Bool

    var windLabel: String { milesPerHour ? "mph" : "km/h" }

    static var current: WeatherUnits {
        let system = Locale.current.measurementSystem
        return WeatherUnits(fahrenheit: system == .us, milesPerHour: system == .us || system == .uk)
    }
}

// MARK: - Open-Meteo

/// https://open-meteo.com: free, no account and no API key.
/// The request carries the rounded position, the units and nothing else.
struct OpenMeteoProvider: WeatherProvider {
    var units: WeatherUnits = .current

    func requestURL(latitude: Double, longitude: Double) -> URL? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        var items = [
            URLQueryItem(name: "latitude", value: String(format: "%.1f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.1f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "4"),
            URLQueryItem(name: "forecast_hours", value: "13"),
        ]
        if units.fahrenheit { items.append(URLQueryItem(name: "temperature_unit", value: "fahrenheit")) }
        if units.milesPerHour { items.append(URLQueryItem(name: "wind_speed_unit", value: "mph")) }
        components?.queryItems = items
        return components?.url
    }

    func forecast(latitude: Double, longitude: Double, place: String,
                  completion: @escaping @Sendable (Result<WeatherService.Snapshot, WeatherError>) -> Void) {
        guard let url = requestURL(latitude: latitude, longitude: longitude) else {
            completion(.failure(.badResponse))
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Lappet (macOS notch utility)", forHTTPHeaderField: "User-Agent")
        let units = units
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let data, let snapshot = Self.snapshot(from: data, place: place, units: units) {
                completion(.success(snapshot))
            } else {
                completion(.failure(error == nil ? .badResponse : .offline))
            }
        }.resume()
    }

    private struct Forecast: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let weather_code: Int
            let is_day: Int
            let wind_speed_10m: Double
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double?]
            let weather_code: [Int?]
            let precipitation_probability: [Int?]
            let is_day: [Int?]
        }
        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int?]
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
            let precipitation_probability_max: [Int?]
        }
        let utc_offset_seconds: Int
        let current: Current
        let hourly: Hourly
        let daily: Daily
    }

    /// Decodes an Open-Meteo response. `now` decides which hourly entries are still ahead.
    static func snapshot(from data: Data, place: String, units: WeatherUnits = .current,
                         now: Date = Date()) -> WeatherService.Snapshot? {
        guard let f = try? JSONDecoder().decode(Forecast.self, from: data) else { return nil }
        let zone = TimeZone(secondsFromGMT: f.utc_offset_seconds) ?? .current
        let hourFormat = DateFormatter()
        hourFormat.locale = Locale(identifier: "en_US_POSIX")
        hourFormat.timeZone = zone
        hourFormat.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let dayFormat = DateFormatter()
        dayFormat.locale = Locale(identifier: "en_US_POSIX")
        dayFormat.timeZone = zone
        dayFormat.dateFormat = "yyyy-MM-dd"

        var hours: [WeatherService.Hour] = []
        for (i, stamp) in f.hourly.time.enumerated() {
            guard let date = hourFormat.date(from: stamp), date > now.addingTimeInterval(-30 * 60),
                  let temp = f.hourly.temperature_2m[safe: i] ?? nil,
                  let code = f.hourly.weather_code[safe: i] ?? nil else { continue }
            hours.append(WeatherService.Hour(id: date, temp: temp, code: code,
                                             isDay: (f.hourly.is_day[safe: i] ?? nil) != 0,
                                             rainChance: (f.hourly.precipitation_probability[safe: i] ?? nil) ?? 0))
        }
        var days: [WeatherService.Day] = []
        for (i, stamp) in f.daily.time.enumerated() {
            guard let date = dayFormat.date(from: stamp),
                  let code = f.daily.weather_code[safe: i] ?? nil,
                  let high = f.daily.temperature_2m_max[safe: i] ?? nil,
                  let low = f.daily.temperature_2m_min[safe: i] ?? nil else { continue }
            days.append(WeatherService.Day(id: date, code: code, high: high, low: low,
                                           rainChance: (f.daily.precipitation_probability_max[safe: i] ?? nil) ?? 0))
        }
        guard let today = days.first else { return nil }
        return WeatherService.Snapshot(
            temp: f.current.temperature_2m, feelsLike: f.current.apparent_temperature,
            code: f.current.weather_code, isDay: f.current.is_day != 0,
            wind: f.current.wind_speed_10m, windUnit: units.windLabel,
            high: today.high, low: today.low, rainChance: today.rainChance,
            hours: Array(hours.prefix(12)), days: Array(days.dropFirst()), place: place, updated: now)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - WMO weather codes

enum WeatherCode {
    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1: return isDay ? "sun.max.fill" : "moon.fill"
        case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 56, 57, 66, 67: return "cloud.sleet.fill"
        case 61, 63: return "cloud.rain.fill"
        case 65: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 80, 81, 82: return isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func text(_ code: Int) -> String {
        switch code {
        case 0: return L("Clear")
        case 1: return L("Mostly clear")
        case 2: return L("Partly cloudy")
        case 3: return L("Overcast")
        case 45, 48: return L("Fog")
        case 51, 53, 55: return L("Drizzle")
        case 56, 57: return L("Freezing drizzle")
        case 61, 63: return L("Rain")
        case 65: return L("Heavy rain")
        case 66, 67: return L("Freezing rain")
        case 71, 73: return L("Snow")
        case 75: return L("Heavy snow")
        case 77: return L("Snow grains")
        case 80, 81: return L("Showers")
        case 82: return L("Heavy showers")
        case 85, 86: return L("Snow showers")
        case 95: return L("Thunderstorm")
        case 96, 99: return L("Thunderstorm with hail")
        default: return L("Unknown")
        }
    }

    static func degrees(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return "\(rounded == 0 ? 0 : rounded)°"
    }
}
