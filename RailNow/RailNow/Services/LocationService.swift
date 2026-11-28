import CoreLocation
import SwiftUI

/// 내 위치 근처의 역.
struct NearStation: Identifiable {
    let name: String
    let coordinate: CLLocationCoordinate2D
    let meters: Double
    let lines: [SubwayLine]

    var id: String { name }

    /// 걷는 길은 직선보다 25% 정도 길다고 보고, 1분에 70m 걷는다고 계산한다.
    var walkMinutes: Int { max(1, Int((meters * 1.25 / 70).rounded(.up))) }

    var distanceText: String {
        meters < 1000 ? "\(Int((meters / 10).rounded()) * 10)m" : String(format: "%.1fkm", meters / 1000)
    }
}

/// 앱을 쓰는 동안 내 위치를 알아 두고, 가까운 역과 걸어서 걸리는 시간을 계산한다.
/// 위치는 기기 안에서만 쓰고 저장하거나 밖으로 보내지 않는다.
@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var status: CLAuthorizationStatus

    private let manager = CLLocationManager()

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 30
    }

    var denied: Bool { status == .denied || status == .restricted }
    var available: Bool { location != nil }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    /// 가까운 역을 거리순으로. 너무 먼 역은 빼고 같은 이름은 한 번만.
    func nearestStations(limit: Int = 3, within maxMeters: Double = 3000) -> [NearStation] {
        guard let here = location else { return [] }
        var best: [String: (CLLocationCoordinate2D, Double)] = [:]
        for station in NetworkGeometry.shared.stations {
            let d = here.distance(from: CLLocation(latitude: station.coordinate.latitude, longitude: station.coordinate.longitude))
            guard d <= maxMeters else { continue }
            if let old = best[station.name], old.1 <= d { continue }
            best[station.name] = (station.coordinate, d)
        }
        return best
            .sorted { $0.value.1 < $1.value.1 }
            .prefix(limit)
            .map { NearStation(name: $0.key, coordinate: $0.value.0, meters: $0.value.1, lines: RouteFinder.shared.stationLines[$0.key] ?? []) }
    }

    func meters(to coordinate: CLLocationCoordinate2D) -> Double? {
        location?.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.status = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last, last.horizontalAccuracy >= 0, last.horizontalAccuracy <= 300 else { return }
        Task { @MainActor in self.location = last }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
