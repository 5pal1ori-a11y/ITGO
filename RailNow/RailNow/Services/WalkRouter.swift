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

        Task { @MainActor in
            defer { self.running.remove(name) }
            guard let response = try? await MKDirections(request: request).calculate(),
                  let route = response.routes.first else { return }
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
