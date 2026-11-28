import CoreLocation
import MapKit
import SwiftUI

/// 내 위치에서 역까지 실제로 걷는 길. Apple 지도(MapKit)의 도보 길찾기를 쓴다.
/// 길을 못 받으면(그 지역에 도보 길 정보가 없거나 네트워크 오류) 호출한 쪽이 직선 거리로 대신한다.
/// 위치는 Apple 지도 길찾기 요청에만 쓰이고, 잇고 서버로는 보내지 않는다.
@MainActor
final class WalkRouter: ObservableObject {
    struct Walk {
        let points: [CLLocationCoordinate2D]
        let minutes: Int
        let meters: Double

        var distanceText: String {
            meters < 1000 ? "\(Int((meters / 10).rounded()) * 10)m" : String(format: "%.1fkm", meters / 1000)
        }
    }

    @Published private(set) var routes: [String: Walk] = [:]
    private var askedFrom: [String: CLLocation] = [:]
    private var running = Set<String>()

    func walk(to name: String) -> Walk? { routes[name] }

    /// 역까지 걷는 길을 구한다. 같은 역은 40m 넘게 움직였을 때만 다시 묻는다.
    func update(from here: CLLocation, to name: String, coordinate: CLLocationCoordinate2D) {
        if let last = askedFrom[name], last.distance(from: here) < 40 { return }
        guard !running.contains(name) else { return }
        running.insert(name)
        askedFrom[name] = here

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: here.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        request.transportType = .walking
        // 여러 길을 받아 가장 짧은 길을 고른다(한 길만 받으면 크게 돌아가는 길이 올 때가 있다).
        request.requestsAlternateRoutes = true

        Task { @MainActor in
            defer { self.running.remove(name) }
            guard let response = try? await MKDirections(request: request).calculate(),
                  let route = response.routes.min(by: { $0.distance < $1.distance }) else { return }
            // 말이 안 되는 길(직선거리의 3배 넘게 돌아가거나, 1km당 20분 넘게 걸린다는 값)은 버리고 직선 어림값을 쓴다.
            let straight = here.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
            let minutes = route.expectedTravelTime / 60
            if route.distance > max(straight * 3, straight + 600) || minutes > max(route.distance / 1000 * 20, 3) + 5 {
                self.routes[name] = nil
                return
            }
            self.routes[name] = Walk(
                points: route.polyline.allCoordinates,
                minutes: max(1, Int((route.expectedTravelTime / 60).rounded(.up))),
                meters: route.distance
            )
        }
    }
}

extension MKPolyline {
    var allCoordinates: [CLLocationCoordinate2D] {
        var list = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&list, range: NSRange(location: 0, length: pointCount))
        return list
    }
}
