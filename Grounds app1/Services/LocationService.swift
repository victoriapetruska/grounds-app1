import Foundation
import CoreLocation
import Combine

class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {

    private let manager = CLLocationManager()

    @Published var location: CLLocation?
    @Published var authStatus: CLAuthorizationStatus = .notDetermined
    @Published var errorMessage: String?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        // Without a distanceFilter, CoreLocation publishes on every fix — often several
        // times a second, even for sub-meter jitter while standing still. Since
        // `location` is @Published and this service is a @StateObject owned by
        // MapTabView, every one of those publishes forced the whole map view (all
        // annotations included) to re-diff on the main thread, which is what was
        // causing periodic stalls during the nearby-panel drag despite the drag
        // gesture itself being cheap. 10m matches the desiredAccuracy we already ask for.
        manager.distanceFilter = 10
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    // CLLocationManagerDelegate
    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        location = locations.last
    }

    func locationManager(_ manager: CLLocationManager,
                         didChangeAuthorization status: CLAuthorizationStatus) {
        authStatus = status
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            start()
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        switch (error as? CLError)?.code {
        case .locationUnknown?:
            return   // transient: Core Location keeps trying on its own
        case .denied?:
            errorMessage = "Turn on Location for Grounds in Settings to see shops near you."
        default:
            print("[Grounds] Location error: \(error)")
            errorMessage = "Couldn't find your location. Please try again."
        }
    }

    // Distance from user to a shop
    func distance(to shop: CoffeeShop) -> String? {
        guard let loc = location else { return nil }
        let shopLoc = CLLocation(latitude: shop.latitude, longitude: shop.longitude)
        let meters = loc.distance(from: shopLoc)
        let miles  = meters / 1609.34
        return miles < 0.1 ? "Here now" :
               miles < 1   ? String(format: "%.0f ft", meters * 3.281) :
                              String(format: "%.1f mi", miles)
    }
}
