import SwiftUI
import WatchConnectivity
import WatchKit

/// 아이폰에서 온 상태(즐겨찾는 역, 탑승 안내, 기차 하차 알림)를 받아 둔다.
@MainActor
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    private static let storeKey = "watchState.v1"

    @Published private(set) var state: WatchState
    /// 아이폰에서 한 번이라도 받았는지
    @Published private(set) var synced: Bool

    #if DEBUG
    /// 시뮬레이터 스크린샷용 보기 상태: -watchDemo 1
    static var demo: Bool { UserDefaults.standard.bool(forKey: "watchDemo") }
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
        if Self.demo {
            state = Self.demoState
            synced = true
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
