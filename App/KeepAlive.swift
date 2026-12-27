import CoreLocation

/// Keeps the app running while the phone is locked by holding a background location session.
/// Locations are never read, stored or sent anywhere.
@MainActor
final class KeepAlive: NSObject, ObservableObject, CLLocationManagerDelegate {
    /// True when location access has been refused, so the app will not survive the phone locking.
    @Published private(set) var isRefused = false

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

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let isRefused = Self.isRefusal(manager.authorizationStatus)
        Task { @MainActor in self.isRefused = isRefused }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
