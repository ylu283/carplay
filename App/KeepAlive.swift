import CoreLocation

/// Keeps the app running while the phone is locked by holding a background location session.
/// Locations are never read, stored or sent anywhere.
@MainActor
final class KeepAlive: NSObject, ObservableObject, CLLocationManagerDelegate {
    /// True when location access has been refused, so the app will not survive the phone locking.
    @Published private(set) var isRefused = false
    /// Told about permission changes and failures, for the 行程 log. Never carries a location.
    var onEvent: ((String) -> Void)?

    /// The location permission in words, for the 行程 log.
    var permission: String { Self.name(of: manager.authorizationStatus) }

    private let manager = CLLocationManager()
    private var session: CLBackgroundActivitySession?

    override init() {
        super.init()
        manager.delegate = self
        isRefused = Self.isRefusal(manager.authorizationStatus)
    }

    func start() {
        manager.requestAlwaysAuthorization()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        session = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        session?.invalidate()
        session = nil
    }

    private nonisolated static func isRefusal(_ status: CLAuthorizationStatus) -> Bool {
        status == .denied || status == .restricted
    }

    private nonisolated static func name(of status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways: return "always"
        case .authorizedWhenInUse: return "when in use"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "not asked yet"
        @unknown default: return "unknown"
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.isRefused = Self.isRefusal(status)
            self.onEvent?("location permission: \(Self.name(of: status))")
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let failure = error as NSError
        Task { @MainActor in self.onEvent?("location failed: \(failure.domain) \(failure.code)") }
    }
}
