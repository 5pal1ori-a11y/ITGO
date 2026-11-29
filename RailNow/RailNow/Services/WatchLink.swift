import Combine
import Foundation
import WatchConnectivity

/// 애플워치로 상태를 보낸다: 즐겨찾는 역, 지하철 탑승 안내, 기차 하차 알림.
/// 가장 마지막 상태만 전달되면 되므로 applicationContext를 쓴다(워치 앱이 꺼져 있어도 다음에 켤 때 받는다).
@MainActor
final class WatchLink: NSObject, ObservableObject, WCSessionDelegate {
    private let settings: AppSettings
    private let guide: RideGuide
    private let alarm: RailAlarm
    private var bag = Set<AnyCancellable>()
    private var last: WatchState?

    init(settings: AppSettings, guide: RideGuide, alarm: RailAlarm) {
        self.settings = settings
        self.guide = guide
        self.alarm = alarm
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()

        // 바뀔 때마다 보내되, 잇달아 바뀌면 한 번으로 모은다.
        Publishers.Merge3(
            settings.objectWillChange.map { _ in () },
            guide.objectWillChange.map { _ in () },
            alarm.objectWillChange.map { _ in () }
        )
        .debounce(for: .seconds(0.6), scheduler: RunLoop.main)
        .sink { [weak self] in self?.push() }
        .store(in: &bag)
    }

    private func snapshot() -> WatchState {
        var state = WatchState(favorites: settings.favoriteStations)
        state.guide = guide.watchGuide
        if let plan = alarm.plan {
            state.rail = WatchState.Rail(title: plan.title, stop: plan.stop, colorHex: plan.colorHex, eta: plan.eta, lead: alarm.lead)
        }
        return state
    }

    func push() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let state = snapshot()
        guard state != last else { return }
        last = state
        try? session.updateApplicationContext(state.encoded())
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // 워치를 바꿔 낀 경우 새 워치와 다시 잇는다.
        WCSession.default.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.last = nil
            self.push()
        }
    }
}
