import ActivityKit
import CoreLocation
import SwiftUI
import UIKit
import UserNotifications

/// 기차 하차 알림.
///
/// 내릴 역 도착 시각에 맞춰 알림을 미리 예약해 둔다. 예약한 알림은 앱이 꺼져 있어도 울린다.
/// 달리는 동안 GPS가 잡히면 지금 위치로 도착 시각을 다시 어림해서 예약을 옮긴다(열차가 늦을 때).
/// 터널에서 GPS가 끊기면 마지막으로 예약한 시각이 그대로 남는다.
/// 위치는 기기 안에서만 계산하고 저장하거나 밖으로 보내지 않는다.
@MainActor
final class RailAlarm: NSObject, ObservableObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    struct Plan: Codable, Equatable {
        var trainID: String
        /// "KTX 105"
        var title: String
        var colorHex: String
        var routeID: String
        var reversed: Bool
        var depart: Date
        /// 종착역 도착 시각
        var terminal: Date
        /// 고속열차(KTX·SRT·이음)인지. 속도 어림에 쓴다.
        var fast: Bool
        var stop: String
        var lat: Double
        var lon: Double
        /// 시간표상 도착 시각
        var scheduled: Date
        /// 시간표에서 받은 시각이면 true, 구간 비율로 어림한 값이면 false
        var exact: Bool
        /// 지금 믿는 도착 시각. GPS로 고쳐질 수 있다.
        var eta: Date
        var firedLead = false
        var firedSoon = false
        /// 열차가 늦어져 알림을 다시 걸어 둔 횟수
        var rearmed = 0
    }

    enum Basis {
        case timetable, gps
    }

    static let leads = [5, 10, 15, 20]
    /// 마지막 알림: 도착 3분 전
    static let soonSeconds = 180.0

    private static let storeKey = "railAlarm.v1"
    private static let leadKey = "railAlarmLead.v1"
    private static let prefix = "railalarm."
    private static let leadID = "railalarm.lead"
    private static let soonID = "railalarm.soon"
    private static let activityMark = "rail:"

    @Published private(set) var plan: Plan?
    @Published private(set) var basis: Basis = .timetable
    /// 내릴 역까지 직선 거리(GPS가 잡힐 때만)
    @Published private(set) var meters: Double?
    @Published private(set) var notificationsOff = false
    @Published private(set) var locationOff = false

    /// 도착 몇 분 전에 먼저 알릴지
    @Published var lead: Int = UserDefaults.standard.object(forKey: RailAlarm.leadKey) as? Int ?? 10 {
        didSet {
            UserDefaults.standard.set(lead, forKey: Self.leadKey)
            guard oldValue != lead, var p = plan else { return }
            // 이미 지난 시점이면 바로 울리지 않고 넘어간다.
            p.firedLead = Date() >= leadTime(p)
            plan = p
            save()
            schedule()
            pushActivity()
        }
    }

    private let manager = CLLocationManager()
    private var session: CLBackgroundActivitySession?
    private var timer: Timer?
    private var activity: Activity<RideActivityAttributes>?
    private var profile: [(coordinate: CLLocationCoordinate2D, time: Date)] = []
    private var riding = false
    private var fastFixes = 0
    private var lastFix: CLLocation?
    private var preview = false

    override init() {
        super.init()
        manager.delegate = self
        UNUserNotificationCenter.current().delegate = self
        restore()
    }

    var isActive: Bool { plan != nil }

    func isOn(_ train: RailTrain, stop: String) -> Bool {
        plan?.trainID == train.id && plan?.stop == stop
    }

    // MARK: 켜고 끄기

    func start(train: RailTrain, stop: RailStopTime, scheduled: Date, exact: Bool) {
        self.stop()
        var p = Plan(
            trainID: train.id,
            title: train.title,
            colorHex: train.kind.hex,
            routeID: train.routeID,
            reversed: train.reversed,
            depart: train.depart,
            terminal: train.arrive,
            fast: train.kind == .ktx || train.kind == .srt || train.kind == .eum,
            stop: stop.name,
            lat: stop.coordinate.latitude,
            lon: stop.coordinate.longitude,
            scheduled: scheduled,
            exact: exact,
            eta: scheduled
        )
        let now = Date()
        p.firedLead = now >= leadTime(p)
        p.firedSoon = now >= soonTime(p)
        plan = p
        basis = .timetable
        profile = Self.makeProfile(p)
        save()

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            Task { @MainActor in
                self?.notificationsOff = !granted
                self?.schedule()
            }
        }
        manager.requestWhenInUseAuthorization()
        startLocation()
        startTimer()
        startActivity()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        manager.stopUpdatingLocation()
        session = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.leadID, Self.soonID])
        if let activity {
            let last = activity.content.state
            Task { await activity.end(ActivityContent(state: last, staleDate: nil), dismissalPolicy: .immediate) }
        }
        activity = nil
        plan = nil
        meters = nil
        profile = []
        riding = false
        fastFixes = 0
        lastFix = nil
        preview = false
        basis = .timetable
        save()
    }

    /// 설정에서 알림 권한을 바꾸고 돌아왔을 때 상태를 다시 읽는다.
    func refreshPermissions() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let off = settings.authorizationStatus == .denied
            Task { @MainActor in
                guard let self else { return }
                let changed = self.notificationsOff != off
                self.notificationsOff = off
                if changed && !off { self.schedule() }
            }
        }
        let status = manager.authorizationStatus
        locationOff = status == .denied || status == .restricted
    }

    #if DEBUG
    /// 시뮬레이터 스크린샷용: 권한을 묻지 않고 켜진 모습만 보여 준다.
    func showPreview(train: RailTrain, stop: RailStopTime) {
        preview = true
        plan = Plan(
            trainID: train.id, title: train.title, colorHex: train.kind.hex,
            routeID: train.routeID, reversed: train.reversed, depart: train.depart, terminal: train.arrive,
            fast: true, stop: stop.name, lat: stop.coordinate.latitude, lon: stop.coordinate.longitude,
            scheduled: stop.time, exact: true, eta: stop.time
        )
    }
    #endif

    // MARK: 저장

    private func save() {
        guard !preview else { return }
        if let plan, let data = try? JSONEncoder().encode(plan) {
            UserDefaults.standard.set(data, forKey: Self.storeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.storeKey)
        }
    }

    /// 앱을 다시 켰을 때 걸어 둔 알림을 이어 간다. 예약한 알림은 그동안에도 그대로 살아 있다.
    private func restore() {
        let mine = Activity<RideActivityAttributes>.activities.filter { $0.attributes.destination.hasPrefix(Self.activityMark) }
        guard let data = UserDefaults.standard.data(forKey: Self.storeKey),
              let saved = try? JSONDecoder().decode(Plan.self, from: data),
              Date() < saved.eta.addingTimeInterval(15 * 60)
        else {
            UserDefaults.standard.removeObject(forKey: Self.storeKey)
            for old in mine {
                let last = old.content.state
                Task { await old.end(ActivityContent(state: last, staleDate: nil), dismissalPolicy: .immediate) }
            }
            return
        }
        plan = saved
        profile = Self.makeProfile(saved)
        activity = mine.first
        startLocation()
        startTimer()
        if activity == nil { startActivity() }
        refreshPermissions()
    }

    // MARK: 알림 예약

    private func leadTime(_ p: Plan) -> Date { p.eta.addingTimeInterval(-Double(lead) * 60) }
    private func soonTime(_ p: Plan) -> Date { p.eta.addingTimeInterval(-Self.soonSeconds) }

    private func leadText(_ p: Plan) -> (String, String) {
        ("\(p.stop)역 도착 \(lead)분 전", "\(p.title) · \(KST.hm(p.eta)) 도착 예정이에요. 내릴 준비를 하세요.")
    }

    private func soonText(_ p: Plan) -> (String, String) {
        ("곧 \(p.stop)역이에요", "\(p.title) · 3분쯤 뒤 도착해요. 짐을 챙겨 문 쪽으로 가세요.")
    }

    private func add(_ id: String, _ text: (String, String), at date: Date?) {
        guard !preview else { return }
        let content = UNMutableNotificationContent()
        content.title = text.0
        content.body = text.1
        content.sound = .default
        var trigger: UNNotificationTrigger?
        if let date {
            let wait = date.timeIntervalSinceNow
            if wait > 1 { trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) }
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// 아직 울리지 않은 단계를 지금 믿는 도착 시각에 맞춰 다시 예약한다.
    private func schedule() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.leadID, Self.soonID])
        guard let p = plan else { return }
        if !p.firedLead { add(Self.leadID, leadText(p), at: leadTime(p)) }
        if !p.firedSoon { add(Self.soonID, soonText(p), at: soonTime(p)) }
    }

    private func buzz() {
        guard UIApplication.shared.applicationState == .active else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard var p = plan else { return }
        let now = Date()
        if now > p.eta.addingTimeInterval(15 * 60) {
            stop()
            return
        }
        var changed = false
        if !p.firedLead, now >= leadTime(p) {
            p.firedLead = true
            changed = true
        }
        if !p.firedSoon, now >= soonTime(p) {
            p.firedSoon = true
            changed = true
        }
        if changed {
            plan = p
            save()
            buzz()
            pushActivity()
        }
        // 도착이 가까워지면 위치를 더 촘촘히 받는다.
        let close = p.eta.timeIntervalSince(now) < 20 * 60
        manager.desiredAccuracy = close ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyHundredMeters
        manager.distanceFilter = close ? 50 : 200
    }

    // MARK: 위치

    private func startLocation() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            locationOff = false
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 200
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.startUpdatingLocation()
            // 화면을 꺼도 위치를 계속 받도록 백그라운드 세션을 잡아 둔다(iOS 17+).
            if session == nil { session = CLBackgroundActivitySession() }
        case .denied, .restricted:
            locationOff = true
        default:
            break
        }
    }

    private func handle(_ location: CLLocation) {
        guard var p = plan, !preview else { return }
        let now = Date()
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 200,
              now.timeIntervalSince(location.timestamp) < 30 else { return }

        // 속도: 기기가 주는 값이 없으면 앞 위치와의 거리로 구한다.
        var speed = location.speed
        if speed < 0, let previous = lastFix {
            let seconds = location.timestamp.timeIntervalSince(previous.timestamp)
            if seconds > 2 { speed = location.distance(from: previous) / seconds }
        }
        lastFix = location

        let distance = location.distance(from: CLLocation(latitude: p.lat, longitude: p.lon))
        meters = distance

        // 탔는지: 출발 시각 무렵부터 시속 80km 넘게 달리는 것이 두 번 이어지면 탄 것으로 본다.
        if !riding {
            if speed >= 22, now >= p.depart.addingTimeInterval(-180) {
                fastFixes += 1
                if fastFixes >= 2 { riding = true }
            } else if speed >= 0 {
                fastFixes = 0
            }
        }
        guard riding else { return }

        // 역에 닿았다.
        if distance < 800, speed >= 0, speed < 8 {
            if !p.firedSoon {
                add(Self.prefix + "now.arrive", ("\(p.stop)역에 도착했어요", "\(p.title) · 지금 내리세요."), at: nil)
                buzz()
            }
            stop()
            return
        }

        // 역이 코앞이면 시각 계산과 상관없이 마지막 알림을 바로 보낸다.
        let near = p.fast ? 5000.0 : 3000.0
        if !p.firedSoon, distance <= near {
            p.firedSoon = true
            p.firedLead = true
            plan = p
            save()
            add(Self.prefix + "now.soon", soonText(p), at: nil)
            schedule()
            buzz()
            pushActivity()
            return
        }

        // 지금 위치를 시간표 위에 얹어 남은 시간을 어림한다.
        guard let onSchedule = remaining(from: location, plan: p) else { return }
        let top = p.fast ? 85.0 : 45.0                   // 가장 빨리 달려도 이보다 일찍 닿지는 못한다
        let left = max(onSchedule, distance / top)
        let candidate = now.addingTimeInterval(left)
        let gap = abs(candidate.timeIntervalSince(p.eta))
        // 어림값이 흔들리는 폭(남은 시간의 20%)보다 크게 다를 때만 도착 시각을 고친다.
        let band = max(90, left * 0.2)
        guard gap > band else { return }

        p.eta = candidate
        // 열차가 늦어 너무 일찍 울렸으면 제때 다시 울리도록 걸어 둔다(두 번까지).
        if p.rearmed < 2 {
            var again = false
            if p.firedSoon, soonTime(p) > now.addingTimeInterval(60) {
                p.firedSoon = false
                again = true
            }
            if p.firedLead, leadTime(p) > now.addingTimeInterval(120) {
                p.firedLead = false
                again = true
            }
            if again { p.rearmed += 1 }
        }
        // 도착 시각이 앞당겨져 이미 알릴 때가 지났으면 바로 알린다.
        if !p.firedLead, now >= leadTime(p) {
            p.firedLead = true
            if now < soonTime(p) {
                let minutes = max(1, Int((left / 60).rounded()))
                add(Self.prefix + "now.lead", ("\(p.stop)역 도착 \(minutes)분 전", "\(p.title) · \(KST.hm(p.eta)) 도착 예정이에요. 내릴 준비를 하세요."), at: nil)
                buzz()
            }
        }
        if !p.firedSoon, now >= soonTime(p) {
            p.firedSoon = true
            add(Self.prefix + "now.soon", soonText(p), at: nil)
            buzz()
        }
        plan = p
        basis = .gps
        save()
        schedule()
        pushActivity()
    }

    /// 출발역부터 내릴 역까지의 (좌표, 시각). 내릴 역 시각이 시간표 값과 맞도록 구간 시각을 늘이거나 줄인다.
    private static func makeProfile(_ p: Plan) -> [(coordinate: CLLocationCoordinate2D, time: Date)] {
        let train = RailTrain(
            id: p.trainID, routeID: p.routeID, reversed: p.reversed, number: "", kindName: "",
            depart: p.depart, arrive: p.terminal, scheduled: true
        )
        let stops = train.stopTimes
        guard let k = stops.firstIndex(where: { $0.name == p.stop }), k >= 1 else { return [] }
        let raw = stops[k].time.timeIntervalSince(p.depart)
        let want = p.scheduled.timeIntervalSince(p.depart)
        let scale = raw > 0 && want > 0 ? want / raw : 1
        return stops[0...k].map { stop in
            (stop.coordinate, p.depart.addingTimeInterval(stop.time.timeIntervalSince(p.depart) * scale))
        }
    }

    /// 지금 위치에서 내릴 역까지 시간표로 남은 시간. 노선에서 멀리 떨어져 있으면 nil.
    private func remaining(from location: CLLocation, plan p: Plan) -> TimeInterval? {
        guard profile.count >= 2 else { return nil }
        var bestDistance = Double.greatestFiniteMagnitude
        var bestTime = p.depart
        for i in 1..<profile.count {
            let a = profile[i - 1]
            let b = profile[i]
            let hit = Self.project(location.coordinate, a.coordinate, b.coordinate)
            if hit.distance < bestDistance {
                bestDistance = hit.distance
                bestTime = a.time.addingTimeInterval(b.time.timeIntervalSince(a.time) * hit.fraction)
            }
        }
        guard bestDistance < 25_000 else { return nil }
        return max(p.scheduled.timeIntervalSince(bestTime), 0)
    }

    /// 점을 선분 a–b에 내린 수선의 발: 선분까지 거리(m)와 a에서 b 쪽으로 간 비율(0~1).
    private static func project(
        _ p: CLLocationCoordinate2D, _ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D
    ) -> (distance: Double, fraction: Double) {
        let meter = 111_320.0
        let k = cos(a.latitude * .pi / 180)
        let bx = (b.longitude - a.longitude) * k * meter
        let by = (b.latitude - a.latitude) * meter
        let px = (p.longitude - a.longitude) * k * meter
        let py = (p.latitude - a.latitude) * meter
        let length2 = bx * bx + by * by
        var f = 0.0
        if length2 > 0 { f = min(max((px * bx + py * by) / length2, 0), 1) }
        let dx = px - bx * f
        let dy = py - by * f
        return ((dx * dx + dy * dy).squareRoot(), f)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.plan != nil && !self.preview { self.startLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.handle(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: 앱을 보고 있을 때도 하차 알림은 띠로 보여 준다

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.identifier.hasPrefix("railalarm.") {
            completionHandler([.banner, .sound, .list])
        } else {
            completionHandler([])
        }
    }

    // MARK: 잠금화면·다이내믹 아일랜드

    private func activityState(_ p: Plan) -> RideActivityAttributes.ContentState {
        let note: String
        if p.firedSoon {
            note = "곧 도착해요. 내릴 준비를 하세요"
        } else if p.firedLead {
            note = "도착이 가까워요. 짐을 챙기세요"
        } else {
            note = "도착 \(lead)분 전에 알려 드려요"
        }
        return RideActivityAttributes.ContentState(
            label: "하차 알림",
            station: p.stop,
            lineShort: p.title,
            colorHex: p.colorHex,
            remaining: -1,
            target: p.stop,
            action: "도착",
            next: nil,
            arrival: p.eta,
            note: note
        )
    }

    private func startActivity() {
        guard let p = plan, !preview, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(
            attributes: RideActivityAttributes(destination: Self.activityMark + p.stop),
            content: ActivityContent(state: activityState(p), staleDate: nil),
            pushType: nil
        )
    }

    private func pushActivity() {
        guard let activity, let p = plan else { return }
        let state = activityState(p)
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }
}
