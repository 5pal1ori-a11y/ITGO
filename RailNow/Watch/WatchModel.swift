import CoreLocation
import SwiftUI
import WatchConnectivity
import WatchKit

/// 아이폰에서 온 상태(즐겨찾는 역, 탑승 안내, 기차 하차 알림)와 역마다 받아 둔 다음 열차.
@MainActor
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    private static let storeKey = "watchState.v1"

    @Published private(set) var state: WatchState
    /// 아이폰에서 한 번이라도 받았는지
    @Published private(set) var synced: Bool
    /// 역("노선ID|역") → 받아 둔 다음 열차
    @Published private(set) var boards: [String: StationBoard] = [:]

    private var loading = false

    /// 시뮬레이터 스크린샷용 보기 상태: -watchDemo home | plain | board | guide
    static var demo: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "watchDemo")
        #else
        return nil
        #endif
    }

    #if DEBUG
    private static let demoState = WatchState(
        favorites: ["2|강남", "1|서울", "shinbundang|판교"],
        guide: WatchState.Guide(
            label: "이번 역", station: "동작", next: "총신대입구", lineShort: "4", colorHex: "#00A5DE",
            remaining: 2, target: "사당", action: "환승", arrival: Date().addingTimeInterval(26 * 60), finished: false
        ),
        rail: WatchState.Rail(title: "KTX 105", stop: "동대구", colorHex: "#1D4E9E", eta: Date().addingTimeInterval(41 * 60), lead: 10)
    )
    #endif

    override init() {
        #if DEBUG
        if let demo = Self.demo {
            var sample = Self.demoState
            if demo == "plain" {
                sample.guide = nil
                sample.rail = nil
            }
            state = sample
            synced = true
            boards = ["2|강남": NextTrains.sample, "1|서울": NextTrains.sample2, "shinbundang|판교": NextTrains.sample3]
            super.init()
            return
        }
        #endif
        if let data = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode(WatchState.self, from: data) {
            state = saved
            synced = true
        } else {
            // 아이폰과 처음 이어지기 전에 보여 줄 역
            state = WatchState(favorites: ["2|강남", "1|서울", "shinbundang|판교"])
            synced = false
        }
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    /// 역들의 다음 열차를 새로 받는다. 받지 못한 역은 앞서 받은 것을 그대로 둔다.
    func refresh(_ keys: [String], limit: Int = 2) async {
        guard Self.demo == nil, !loading, !keys.isEmpty else { return }
        loading = true
        let result = await NextTrains.boards(keys: keys, limit: limit)
        for board in result where board.state != .failed || boards[board.key] == nil {
            boards[board.key] = board
        }
        loading = false
    }

    private func apply(_ context: [String: Any]) {
        guard var next = WatchState.decode(context) else { return }
        let now = Date()
        // 지난 정보는 버린다.
        if let rail = next.rail, rail.eta.addingTimeInterval(15 * 60) < now { next.rail = nil }
        let before = state
        state = next
        synced = true
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: Self.storeKey) }

        // 내릴 역이 가까워지면 손목을 두드린다(워치 앱이 떠 있을 때만. 꺼져 있을 때는 아이폰 알림이 워치로 온다).
        guard let guide = next.guide, let old = before.guide else { return }
        if guide.finished && !old.finished {
            WKInterfaceDevice.current().play(.success)
        } else if guide.remaining == 1 && old.remaining > 1 {
            WKInterfaceDevice.current().play(.notification)
        } else if guide.remaining == 0 && old.remaining > 0 {
            WKInterfaceDevice.current().play(.notification)
        } else if guide.station != old.station {
            WKInterfaceDevice.current().play(.click)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        guard !context.isEmpty, let data = context[WatchState.contextKey] as? Data else { return }
        Task { @MainActor in self.apply([WatchState.contextKey: data]) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WatchState.contextKey] as? Data else { return }
        Task { @MainActor in self.apply([WatchState.contextKey: data]) }
    }
}

/// 워치의 위치로 가까운 역을 찾는다. 위치는 워치 안에서만 쓰고 저장하거나 밖으로 보내지 않는다.
@MainActor
final class WatchLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var nearby: [NextTrains.Near] = []
    @Published private(set) var denied = false

    private let manager = CLLocationManager()

    override init() {
        super.init()
        #if DEBUG
        if WatchModel.demo != nil {
            nearby = [NextTrains.Near(key: "2|강남", meters: 240)]
            return
        }
        #endif
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func refresh() {
        guard WatchModel.demo == nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            denied = false
            manager.requestLocation()
        default:
            denied = true
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = self.manager.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.denied = false
                self.manager.requestLocation()
            } else if status != .notDetermined {
                self.denied = true
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let latitude = last.coordinate.latitude
        let longitude = last.coordinate.longitude
        Task { @MainActor in
            self.nearby = NextTrains.nearest(latitude: latitude, longitude: longitude, limit: 2)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
