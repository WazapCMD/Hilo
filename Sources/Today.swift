import AppKit
import Combine
import CoreLocation
import EventKit

// MARK: - Calendar

struct AgendaEvent: Equatable, Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let color: NSColor
    let location: String?
}

final class Agenda: ObservableObject {
    @Published private(set) var events: [AgendaEvent] = []
    @Published private(set) var access: Access = .unknown

    enum Access { case unknown, granted, denied }

    private let store = EKEventStore()
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        if enabled { updateAccess() }
    }

    var enabled: Bool {
        get { defaults.bool(forKey: "hiloCalendar") }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: "hiloCalendar")
            if newValue { updateAccess() } else { events = [] }
        }
    }

    /// The next event starting within ten minutes, or that started less than five minutes ago.
    func imminent(now: Date = Date()) -> AgendaEvent? {
        events.first { !$0.allDay && $0.start.timeIntervalSince(now) <= 600 && now.timeIntervalSince($0.start) < 300 }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.readAccess()
                self?.refresh()
            }
        }
    }

    /// Reads what macOS currently allows; asks only when it has never been asked.
    private func updateAccess() {
        readAccess()
        if access == .unknown { requestAccess() } else { refresh() }
    }

    private func readAccess() {
        let status = EKEventStore.authorizationStatus(for: .event)
        let next: Access = status == .fullAccess ? .granted : status == .notDetermined ? .unknown : .denied
        if access != next {
            access = next
            // The store only sees calendars granted after it was created.
            if next == .granted { store.reset() }
        }
    }

    func refresh(now: Date = Date()) {
        // Re-read every time: the user may have allowed Hilo in System Settings since the last check.
        if enabled { readAccess() }
        guard enabled, access == .granted else {
            if !events.isEmpty { events = [] }
            return
        }
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) ?? now
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-300), end: end, calendars: nil)
        let next = store.events(matching: predicate)
            .filter { $0.endDate > now && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 1 : 0, $0.startDate) < ($1.isAllDay ? 1 : 0, $1.startDate) }
            .prefix(4)
            .map { event in
                AgendaEvent(id: event.eventIdentifier ?? UUID().uuidString, title: event.title ?? "Événement",
                            start: event.startDate, end: event.endDate, allDay: event.isAllDay,
                            color: event.calendar?.color ?? .systemBlue,
                            location: event.location?.split(separator: "\n").first.map(String.init))
            }
        if events != next { events = next }
    }

    func openCalendar() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: - Weather (Open-Meteo, no account needed)

struct WeatherReport: Equatable {
    let place: String
    let temperature: Int
    let high: Int
    let low: Int
    let code: Int
    let isDay: Bool

    var symbol: String { Self.symbol(code: code, day: isDay) }
    var summary: String { Self.summary(code: code) }

    static func symbol(code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func summary(code: Int) -> String {
        switch code {
        case 0: return "Ciel dégagé"
        case 1, 2: return "Éclaircies"
        case 3: return "Couvert"
        case 45, 48: return "Brouillard"
        case 51...57: return "Bruine"
        case 61...67, 80...82: return "Pluie"
        case 71...77, 85, 86: return "Neige"
        case 95...99: return "Orage"
        default: return "Nuageux"
        }
    }
}

final class Weather: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var report: WeatherReport?
    @Published private(set) var problem: String?

    private let defaults: UserDefaults
    private lazy var locator: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        return manager
    }()
    private var lastFetch = Date.distantPast
    private var task: URLSessionDataTask?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }

    var enabled: Bool {
        get { defaults.bool(forKey: "hiloWeather") }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: "hiloWeather")
            if newValue { refresh(force: true) } else { report = nil; problem = nil }
        }
    }

    /// A city typed in Settings; when empty Hilo uses the Mac's location.
    var city: String {
        get { defaults.string(forKey: "hiloWeatherCity") ?? "" }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "hiloWeatherCity")
            refresh(force: true)
        }
    }

    func refresh(force: Bool = false) {
        // After a problem, try again every minute instead of every half hour.
        let interval: TimeInterval = problem == nil && report != nil ? 1800 : 60
        guard enabled, force || Date().timeIntervalSince(lastFetch) > interval else { return }
        lastFetch = Date()
        problem = nil
        if !city.isEmpty {
            geocode(city)
        } else {
            switch locator.authorizationStatus {
            case .notDetermined: locator.requestWhenInUseAuthorization()
            case .denied, .restricted: problem = "Localisation refusée. Indique une ville dans les réglages de Hilo."
            default: locator.requestLocation()
            }
        }
    }

    /// Asks for the Mac's position again (after the user allowed it in System Settings).
    func retry() { refresh(force: true) }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard enabled, city.isEmpty else { return }
        problem = nil
        switch manager.authorizationStatus {
        case .authorized, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: problem = "Localisation refusée. Indique une ville dans les réglages de Hilo."
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        CLGeocoder().reverseGeocodeLocation(location) { [weak self] places, _ in
            let name = places?.first?.locality ?? "Ici"
            self?.fetch(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, place: name)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.problem = "Position indisponible. Indique une ville dans les réglages." }
    }

    private func geocode(_ name: String) {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        parts.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1"), .init(name: "language", value: "fr")]
        guard let url = parts.url else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (root["results"] as? [[String: Any]])?.first,
                  let latitude = first["latitude"] as? Double, let longitude = first["longitude"] as? Double else {
                DispatchQueue.main.async { self?.problem = "Ville introuvable." }
                return
            }
            self?.fetch(latitude: latitude, longitude: longitude, place: first["name"] as? String ?? name)
        }.resume()
    }

    private func fetch(latitude: Double, longitude: Double, place: String) {
        // Two decimals (~1 km) is plenty for a forecast and keeps the position approximate.
        let lat = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), latitude)
        let lon = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), longitude)
        let address = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min&forecast_days=1&timezone=auto"
        guard let url = URL(string: address) else { return }
        task?.cancel()
        task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let report = data.flatMap({ Self.parse($0, place: place) }) else {
                DispatchQueue.main.async { self?.problem = "Météo indisponible pour le moment." }
                return
            }
            DispatchQueue.main.async {
                self?.problem = nil
                self?.report = report
            }
        }
        task?.resume()
    }

    static func parse(_ data: Data, place: String) -> WeatherReport? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = root["current"] as? [String: Any], let daily = root["daily"] as? [String: Any],
              let temperature = current["temperature_2m"] as? Double,
              let code = current["weather_code"] as? Int,
              let high = (daily["temperature_2m_max"] as? [Double])?.first,
              let low = (daily["temperature_2m_min"] as? [Double])?.first else { return nil }
        return WeatherReport(place: place, temperature: Int(temperature.rounded()), high: Int(high.rounded()),
                             low: Int(low.rounded()), code: code, isDay: (current["is_day"] as? Int ?? 1) == 1)
    }
}
