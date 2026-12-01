import CoreLocation
import Foundation

/// One-shot location lookups for scripts.
final class LocationService: NSObject, AsyncBridgeService, CLLocationManagerDelegate {
    private let environment: RuntimeEnvironment
    private let manager = CLLocationManager()
    private var completion: ((Result<Any?, Error>) -> Void)?
    private var timeout: DispatchWorkItem?
    private let lock = NSLock()

    init(environment: RuntimeEnvironment) {
        self.environment = environment
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func handle(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        if op == "reverse" {
            reverse(payload: payload, completion: completion)
            return
        }
        guard op == "current" || op == "getLocation" else {
            completion(.failure(
                ScriptError(name: "BridgeError", message: "Unknown Location operation “\(op)”.")
            ))
            return
        }
        DispatchQueue.main.async {
            if let accuracy = payload.double("accuracy") {
                self.manager.desiredAccuracy = accuracy
            }
            self.begin(completion: completion)
        }
    }

    private func reverse(
        payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        guard let latitude = payload.double("latitude"),
              let longitude = payload.double("longitude") else {
            completion(.failure(
                ScriptError(name: "TypeError", message: "reverse() needs latitude and longitude.")
            ))
            return
        }
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: latitude, longitude: longitude)
        geocoder.reverseGeocodeLocation(location) { placemarks, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard let placemark = placemarks?.first else {
                completion(.success(NSNull()))
                return
            }
            completion(.success([
                "name": placemark.name ?? "",
                "thoroughfare": placemark.thoroughfare ?? "",
                "locality": placemark.locality ?? "",
                "subLocality": placemark.subLocality ?? "",
                "administrativeArea": placemark.administrativeArea ?? "",
                "postalCode": placemark.postalCode ?? "",
                "country": placemark.country ?? "",
                "isoCountryCode": placemark.isoCountryCode ?? "",
                "timeZone": placemark.timeZone?.identifier ?? "",
            ]))
        }
    }

    private func begin(completion: @escaping (Result<Any?, Error>) -> Void) {
        guard CLLocationManager.locationServicesEnabled() else {
            completion(.failure(
                ScriptError(
                    name: "LocationError",
                    message: "Location Services are disabled in the system settings."
                )
            ))
            return
        }
        lock.lock()
        if self.completion != nil {
            lock.unlock()
            completion(.failure(
                ScriptError(
                    name: "LocationError",
                    message: "A location request is already in progress."
                )
            ))
            return
        }
        self.completion = completion
        lock.unlock()

        let status = manager.authorizationStatus
        switch status {
        case .notDetermined:
            guard environment.mode.allowsInteractiveUI else {
                finish(.failure(
                    ScriptError(
                        name: "AuthorizationError",
                        message: "Location permission must be granted in the app before a widget can use it."
                    )
                ))
                return
            }
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        case .denied, .restricted:
            finish(.failure(
                ScriptError(
                    name: "AuthorizationError",
                    message: "Location access was denied. Enable it in Settings."
                )
            ))
        @unknown default:
            finish(.failure(
                ScriptError(name: "LocationError", message: "Unknown location authorization status.")
            ))
        }

        let timeout = DispatchWorkItem { [weak self] in
            self?.finish(.failure(
                ScriptError(name: "LocationError", message: "Getting the location timed out.")
            ))
        }
        self.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timeout)
    }

    private func finish(_ result: Result<Any?, Error>) {
        lock.lock()
        let completion = self.completion
        self.completion = nil
        lock.unlock()
        timeout?.cancel()
        timeout = nil
        DispatchQueue.main.async {
            completion?(result)
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard completion != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        case .denied, .restricted:
            finish(.failure(
                ScriptError(
                    name: "AuthorizationError",
                    message: "Location access was denied. Enable it in Settings."
                )
            ))
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            finish(.failure(
                ScriptError(name: "LocationError", message: "No location was returned.")
            ))
            return
        }
        finish(.success(Self.payload(for: location)))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(error))
    }

    static func payload(for location: CLLocation) -> [String: Any] {
        [
            "latitude": location.coordinate.latitude,
            "longitude": location.coordinate.longitude,
            "altitude": location.altitude,
            "horizontalAccuracy": location.horizontalAccuracy,
            "verticalAccuracy": location.verticalAccuracy,
            "speed": location.speed,
            "course": location.course,
            "timestamp": ServiceSupport.iso(location.timestamp),
            "coordinate": [
                "latitude": location.coordinate.latitude,
                "longitude": location.coordinate.longitude,
            ],
        ]
    }
}
