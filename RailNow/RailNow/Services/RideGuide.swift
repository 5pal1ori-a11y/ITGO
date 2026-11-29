import ActivityKit
import CoreLocation
import CoreMotion
import SwiftUI
import UserNotifications

/// 탑승 안내에서 지나가는 역 하나.
struct RideStop: Identifiable {
    enum Kind {
        case board      // 타는 역
        case pass       // 지나가는 역
        case transfer   // 내려서 갈아타는 역
        case arrive     // 도착역
    }

    let id: Int
    let name: String
    /// 이 역에 올 때 타고 있는 노선
    let line: SubwayLine
    /// 환승역이면 갈아탈 노선
    let nextLine: SubwayLine?
    let kind: Kind
    let coordinate: CLLocationCoordinate2D?
    /// 출발부터 걸리는 시간(분, 추정)
    let minute: Double
}

/// 경로의 한 구간(한 노선을 타고 가는 부분)을 노선 자료 위에 놓은 것.
struct RideLeg {
    let line: SubwayLine
    /// 구간 전체가 들어 있는 노선 자료 구간. 지선을 넘나들면 nil(열차 추적 불가)
    let segment: Int?
    let firstStop: Int
    let lastStop: Int
    /// 각 역의 노선 자료 상 순서
    let segIndex: [Int]
    let towardStart: Bool
}

/// "안내 시작" 이후의 진행 상태.
///
/// 탑승은 묻지 않고 스스로 알아챈다.
/// 1) 타야 할 방향의 실시간 열차가 승강장에 섰다가 떠나면, 그 열차에 탔다고 보고 열차 번호를 따라간다.
///    (GPS가 신선하고 역에서 멀리 있으면 아직 역에 오는 중이라 보고 탑승으로 치지 않는다)
/// 2) GPS가 잡히면서 빠르게 다음 역 쪽으로 움직이면 탄 것으로 본다.
/// 3) 따라가던 열차가 사라지면 역 사이 평균 시간으로 이어서 추정한다.
/// 위치는 기기 안에서 가까운 역을 찾는 데만 쓰고 저장하거나 밖으로 보내지 않는다.
@MainActor
final class RideGuide: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Phase {
        case idle, waiting, riding, finished
    }

    enum Source {
        case train, gps, time, manual, motion
    }

    struct Incoming: Equatable {
        let destination: String
        let stops: Double
        let minutes: Int
    }

    @Published private(set) var stops: [RideStop] = []
    @Published private(set) var legs: [RideLeg] = []
    @Published private(set) var index = 0
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var source: Source = .time
    @Published private(set) var locationDenied = false
    /// 타고 있다고 판단한 열차 번호
    @Published private(set) var trainNumber: String?
    /// 기다리는 중일 때 가장 먼저 들어올 열차
    @Published private(set) var incoming: Incoming?
    /// GPS로 보니 아직 타는 역에서 멀다
    @Published private(set) var farFromStation = false
    /// 타는 역까지 남은 걸음 거리(m). 기다리는 중에만 쓴다.
    @Published private(set) var walkMeters: Double?

    /// 역까지 걸어서 남은 분. 역에 거의 다 왔으면 nil.
    var walkMinutesLeft: Int? {
        guard phase == .waiting, let m = walkMeters, m > 150 else { return nil }
        return max(1, Int((m * 1.25 / 70).rounded(.up)))
    }

    weak var store: TrainStore?

    private let manager = CLLocationManager()
    private var timer: Timer?
    private var lastFix: CLLocation?
    private var lastSeen: [String: Double] = [:]
    private var trainLostSince: Date?
    private var ridingSince = Date()
    private var boardedAt = Date()
    private var ridingFromMinute = 0.0
    private var lastFetch = Date.distantPast
    private var quiet = false
    private var activity: Activity<RideActivityAttributes>?

    var isActive: Bool { phase != .idle }
    var current: RideStop? { stops.indices.contains(index) ? stops[index] : nil }
    var next: RideStop? { stops.indices.contains(index + 1) ? stops[index + 1] : nil }
    var origin: String { stops.first?.name ?? "" }
    var destination: String { stops.last?.name ?? "" }

    /// 다음에 내리거나 갈아탈 역
    var target: RideStop? {
        stops.first { $0.id > index && ($0.kind == .transfer || $0.kind == .arrive) } ?? stops.last
    }

    var stopsToTarget: Int { max((target?.id ?? index) - index, 0) }

    /// 출발부터 지난 시간(분, 추정). 다음 역을 확인하기 전에는 다음 역 시각을 넘지 않는다.
    private var elapsedMinute: Double {
        guard phase == .riding, stops.indices.contains(index) else { return stops.indices.contains(index) ? stops[index].minute : 0 }
        let raw = ridingFromMinute + Date().timeIntervalSince(ridingSince) / 60
        let cap = stops.indices.contains(index + 1) ? stops[index + 1].minute : stops[index].minute
        return min(raw, cap)
    }

    var minutesLeft: Int {
        guard let last = stops.last, phase != .finished else { return 0 }
        let wait = phase == .waiting ? Double(walkMinutesLeft ?? incoming?.minutes ?? 0) : 0
        return max(0, Int((last.minute - elapsedMinute + wait).rounded(.up)))
    }

    var arrivalTime: Date { Date().addingTimeInterval(Double(minutesLeft) * 60) }

    var progress: Double {
        guard let total = stops.last?.minute, total > 0 else { return 0 }
        if phase == .finished { return 1 }
        return min(max(elapsedMinute / total, 0), 1)
    }

    /// 기다리는 중이면 이 역에서 출발하는 구간, 타고 있으면 지금 지나는 구간
    private var legNumber: Int {
        for (k, leg) in legs.enumerated() {
            if phase == .waiting {
                if leg.firstStop == index { return k }
            } else if index >= leg.firstStop && index < leg.lastStop {
                return k
            }
        }
        return max(legs.count - 1, 0)
    }

    var currentLeg: RideLeg? { legs.indices.contains(legNumber) ? legs[legNumber] : nil }

    /// 휴대폰 움직임 센서로 본 지금 상태. 지하에서 GPS가 끊겨도 쓸 수 있다.
    enum Motion {
        case unknown, still, walking, vehicle
    }

    @Published private(set) var motion: Motion = .unknown
    private var motionSince = Date()
    private let motionManager = CMMotionActivityManager()
    private var motionRunning = false
    private var backgroundSession: AnyObject?

    override init() {
        super.init()
        manager.delegate = self
        // 안내 중에는 내비게이션 수준으로 받는다(배터리를 더 쓰지만 역 판단이 정확해진다).
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 10
        manager.activityType = .otherNavigation
    }

    /// 움직임 센서: 걷기·차량·멈춤을 받아 둔다. 권한이 없거나 기기가 지원하지 않으면 unknown으로 남는다.
    private func startMotion() {
        guard CMMotionActivityManager.isActivityAvailable(), !motionRunning else { return }
        motionRunning = true
        motionManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let self, let activity, activity.confidence != .low else { return }
            let next: Motion
            if activity.automotive { next = .vehicle }
            else if activity.walking || activity.running { next = .walking }
            else if activity.stationary { next = .still }
            else { return }
            Task { @MainActor in
                if next != self.motion {
                    self.motion = next
                    self.motionSince = Date()
                }
            }
        }
    }

    /// 같은 움직임 상태가 몇 초째인지
    private var motionSeconds: TimeInterval { Date().timeIntervalSince(motionSince) }

    // MARK: 정차 감지(가속도·자기장·기압을 합쳐 역 세기)
    // 지하에서 GPS도 실시간 열차도 없을 때 쓰는 방법. 연구·상용 앱들이 쓰는 세 신호를 합친다.
    //  · 가속도: 달리는 열차의 잔잔한 흔들림(Transit 앱 방식)
    //  · 자기장: 열차 모터가 가속·제동할 때 생기는 자기장 변화(서울 지하철 연구, M-Loc)
    //  · 기압: 터널을 달릴 때 생기는 압력 변화, 역에 서 있으면 안정
    // 하나라도 "움직임"이면 주행, 셋 다 조용하면 정차로 본다. 걷거나 휴대폰을 만지는 큰 흔들림은 무시한다.
    // 시간표의 도착 예정 시각으로 걸러 신호 대기로 잠깐 서는 것을 막는다.

    private enum Shake { case quiet, ride, busy }

    private let accel = CMMotionManager()
    private let altimeter = CMAltimeter()
    private var accelRunning = false
    private var accelWindow: [Double] = []
    private var magWindow: [Double] = []
    private var pressures: [(Date, Double)] = []
    private var pressureActiveUntil = Date.distantPast
    /// 열차가 달리는 신호가 이어진 시간(초)
    private(set) var rideSeconds: Double = 0
    /// 조용함이 이어진 시간(초)
    private var quietSeconds: Double = 0
    private var dwellCounted = false
    private var lastStopEvent = Date.distantPast
    /// 기다리는 중 승강장에서 조용히 있다가 출발을 느꼈는지
    private var platformQuiet: Double = 0
    private var departureSeen = false
    /// 가속도만으로 본 주행 시간(초). 승강장에서 옆 선로 열차의 자기장·기압 변화로 탑승을 오판하지 않게, 탑승 판단은 이것만 쓴다.
    private var accelRideSeconds: Double = 0

    private func startStopDetector() {
        guard accel.isDeviceMotionAvailable, !accelRunning else { return }
        accelRunning = true
        accel.deviceMotionUpdateInterval = 0.1
        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        let handler: CMDeviceMotionHandler = { [weak self] data, _ in
            guard let self, let data else { return }
            let a = data.userAcceleration
            let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            // 보정된 자기장만 쓴다(보정 전이면 nil)
            var mag: Double?
            if data.magneticField.accuracy != .uncalibrated {
                let m = data.magneticField.field
                mag = (m.x * m.x + m.y * m.y + m.z * m.z).squareRoot()
            }
            Task { @MainActor in self.sample(g, mag: mag) }
        }
        if frames.contains(.xArbitraryCorrectedZVertical) {
            accel.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: .main, withHandler: handler)
        } else {
            accel.startDeviceMotionUpdates(to: .main, withHandler: handler)
        }
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, let kPa = data?.pressure.doubleValue else { return }
                Task { @MainActor in self.pressureSample(kPa) }
            }
        }
    }

    private func stopStopDetector() {
        guard accelRunning else { return }
        accel.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
        accelRunning = false
        accelWindow = []
        accelRideSeconds = 0
        magWindow = []
        pressures = []
        rideSeconds = 0
        quietSeconds = 0
        platformQuiet = 0
        departureSeen = false
    }

    /// 기압: 3초 사이 0.004kPa(약 0.3m 높이) 넘게 바뀌면 달리는 중으로 본다.
    private func pressureSample(_ kPa: Double) {
        let now = Date()
        pressures.append((now, kPa))
        pressures.removeAll { now.timeIntervalSince($0.0) > 4 }
        if let first = pressures.first, now.timeIntervalSince(first.0) >= 2.5, abs(kPa - first.1) > 0.004 {
            pressureActiveUntil = now.addingTimeInterval(3)
        }
    }

    /// 0.1초마다: 최근 3초 흔들림, 최근 2초 자기장 변화, 기압 변화를 합쳐 조용/주행/큰 움직임을 나눈다.
    private func sample(_ g: Double, mag: Double?) {
        accelWindow.append(g)
        if accelWindow.count > 30 { accelWindow.removeFirst(accelWindow.count - 30) }
        if let mag {
            magWindow.append(mag)
            if magWindow.count > 20 { magWindow.removeFirst(magWindow.count - 20) }
        }
        guard accelWindow.count >= 20 else { return }
        let rms = (accelWindow.reduce(0) { $0 + $1 * $1 } / Double(accelWindow.count)).squareRoot()
        var magActive = false
        if magWindow.count >= 15 {
            let mean = magWindow.reduce(0, +) / Double(magWindow.count)
            let sd = (magWindow.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(magWindow.count)).squareRoot()
            magActive = sd > 2.0   // µT: 모터 가속·제동 때 크게 흔들린다
        }
        let pressureActive = Date() < pressureActiveUntil

        let shake: Shake
        if rms >= 0.09 {
            shake = .busy
        } else if rms >= 0.011 || magActive || pressureActive {
            shake = .ride
        } else {
            shake = .quiet
        }

        if rms >= 0.011 && rms < 0.09 { accelRideSeconds += 0.1 } else { accelRideSeconds = max(0, accelRideSeconds - 0.2) }

        switch shake {
        case .ride:
            rideSeconds += 0.1
            if quietSeconds >= 8, phase == .waiting { platformQuiet = quietSeconds }
            quietSeconds = 0
            if rideSeconds > 8 { dwellCounted = false }
            // 승강장에서 8초 넘게 조용하다가 12초 넘게 달리기 시작: 열차가 떠났다(탔다)
            if phase == .waiting, platformQuiet >= 8, accelRideSeconds >= 12 { departureSeen = true }
        case .quiet:
            quietSeconds += 0.1
            // 15초 넘게 달린 뒤 5초 넘게 조용하면 정차 한 번
            if quietSeconds >= 5, rideSeconds >= 15, !dwellCounted {
                dwellCounted = true
                stationStopDetected()
                rideSeconds = 0
            }
            if quietSeconds > 120 { rideSeconds = 0 }
        case .busy:
            // 걷거나 휴대폰을 만지는 중: 주행 누적을 천천히 깎고, 승강장 대기 기록도 지운다
            rideSeconds = max(0, rideSeconds - 0.3)
            quietSeconds = 0
            platformQuiet = 0
        }
    }

    /// 열차가 역에 섰다고 볼 때: 시간표상 다음 역에 닿을 때가 되었으면 한 역 넘긴다.
    private func stationStopDetected() {
        guard phase == .riding, source != .manual, trainNumber == nil else { return }
        // GPS가 살아 있으면(지상) GPS 판단을 우선한다
        if let fix = lastFix, Date().timeIntervalSince(fix.timestamp) < 20, fix.horizontalAccuracy <= 65 { return }
        let nextId = index + 1
        guard stops.indices.contains(nextId), Date().timeIntervalSince(lastStopEvent) > 35 else { return }
        let raw = ridingFromMinute + Date().timeIntervalSince(ridingSince) / 60
        let expected = stops[nextId].minute
        let hop = max(expected - stops[index].minute, 1)
        // 다음 역 도착 예정보다 너무 이르면(역 사이 시간의 45% 전) 신호 대기로 본다
        guard raw >= stops[index].minute + hop * 0.45 else { return }
        lastStopEvent = Date()
        source = .motion
        move(to: nextId, confirmed: true)
    }

    // MARK: 시작과 끝

    /// `quiet`는 스크린샷용: 권한 요청·위치·잠금화면 표시 없이 화면 상태만 만든다.
    func start(_ plan: RoutePlan, walk: NearStation? = nil, quiet: Bool = false) {
        stop()
        var list: [RideStop] = []
        var legList: [RideLeg] = []
        var minute = 0.0
        for (li, leg) in plan.legs.enumerated() {
            let hop = RouteFinder.hopMinutes(leg.line.id)
            let lastLeg = li == plan.legs.count - 1
            let first = max(list.count - 1, 0)
            for (si, name) in leg.stations.enumerated() {
                if si == 0 {
                    if li > 0 { continue }   // 환승역은 앞 구간의 마지막 역으로 이미 넣었다
                } else {
                    minute += hop
                }
                let kind: RideStop.Kind
                if si == 0 {
                    kind = .board
                } else if si == leg.stations.count - 1 {
                    kind = lastLeg ? .arrive : .transfer
                } else {
                    kind = .pass
                }
                var coordinate: CLLocationCoordinate2D?
                if let c = leg.line.coords[name], c.count == 2 {
                    coordinate = CLLocationCoordinate2D(latitude: c[0], longitude: c[1])
                }
                list.append(RideStop(
                    id: list.count, name: name, line: leg.line,
                    nextLine: kind == .transfer ? plan.legs[li + 1].line : nil,
                    kind: kind, coordinate: coordinate, minute: minute
                ))
                if kind == .transfer { minute += RouteFinder.transferMinutes }
            }
            let spot = RideGuide.locate(leg)
            legList.append(RideLeg(
                line: leg.line, segment: spot?.segment, firstStop: first,
                lastStop: list.count - 1, segIndex: spot?.indices ?? [], towardStart: spot?.towardStart ?? false
            ))
        }
        guard list.count >= 2 else { return }

        stops = list
        legs = legList
        index = 0
        phase = .waiting
        source = .time
        trainNumber = nil
        incoming = nil
        lastSeen = [:]
        lastFetch = .distantPast
        walkMeters = walk?.meters
        farFromStation = (walk?.meters ?? 0) > 500
        self.quiet = quiet

        if !quiet {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            manager.requestWhenInUseAuthorization()
            startLocation()
            startMotion()
            startStopDetector()
            startActivity()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        manager.stopUpdatingLocation()
        // 켠 적이 없으면 건드리지 않는다(끄기만 해도 권한 창이 뜰 수 있다).
        if motionRunning {
            motionManager.stopActivityUpdates()
            motionRunning = false
        }
        backgroundSession = nil
        stopStopDetector()
        motion = .unknown
        if let activity {
            let last = activityState()
            Task { await activity.end(ActivityContent(state: last, staleDate: nil), dismissalPolicy: .immediate) }
        }
        activity = nil
        stops = []
        legs = []
        index = 0
        phase = .idle
        trainNumber = nil
        incoming = nil
    }

    /// 자동 판단이 틀렸을 때 목록에서 "지금 여기"를 직접 고른다.
    func setCurrent(_ id: Int) {
        guard stops.indices.contains(id), phase != .finished else { return }
        source = .manual
        trainNumber = nil
        let stop = stops[id]
        if stop.kind == .board || stop.kind == .transfer {
            index = id
            phase = .waiting
            lastSeen = [:]
            pushActivity()
            return
        }
        move(to: id, confirmed: true)
    }

    /// 노선 자료에서 구간 역들이 모두 들어 있는 구간과 진행 방향을 찾는다.
    private static func locate(_ leg: RouteLeg) -> (segment: Int, indices: [Int], towardStart: Bool)? {
        for (si, names) in leg.line.segments.enumerated() {
            var indices: [Int] = []
            for name in leg.stations {
                guard let i = names.firstIndex(of: name) else { break }
                indices.append(i)
            }
            guard indices.count == leg.stations.count, indices.count >= 2 else { continue }
            let n = names.count
            let forward: Bool
            if leg.line.loop && si == 0 {
                forward = (indices[1] - indices[0] + n) % n == 1
            } else {
                forward = indices[1] > indices[0]
            }
            return (si, indices, !forward)
        }
        return nil
    }

    // MARK: 주기 판단

    private func tick() {
        guard phase == .waiting || phase == .riding else { return }
        if let leg = currentLeg, let store, Date().timeIntervalSince(lastFetch) >= 20 {
            lastFetch = Date()
            Task {
                await store.refreshSubway(leg.line, minInterval: 15)
                self.follow()
            }
        }
        follow()
        if phase == .riding && trainNumber == nil { timeStep() }
        sensorStep()
        objectWillChange.send()   // 남은 시간 갱신
    }

    /// 열차가 이 구간에서 역 `i`까지 얼마나 남았는지(정거장). 음수면 이미 지났다.
    private func distance(_ p: PlacedTrain, to i: Int, leg: RideLeg) -> Double {
        var d = leg.towardStart ? p.row - Double(i) : Double(i) - p.row
        if leg.line.loop && leg.segment == 0 {
            let n = Double(leg.line.segments[0].count)
            if d < -n / 2 { d += n } else if d > n / 2 { d -= n }
        }
        return d
    }

    private func follow() {
        guard let leg = currentLeg, let store, let seg = leg.segment, let i0 = leg.segIndex.first else {
            incoming = nil
            return
        }
        let trains = store.placed(leg.line).filter { $0.segment == seg && $0.towardStart == leg.towardStart }
        if phase == .waiting {
            watchPlatform(leg: leg, trains: trains, boardIndex: i0)
        } else if phase == .riding {
            if trainNumber == nil { adoptTrain(leg: leg, trains: trains) }
            trackTrain(leg: leg, trains: trains)
        }
    }

    /// 기다리는 동안: 들어오는 열차를 보여 주고, 승강장에 섰던 열차가 떠나면 탑승으로 본다.
    private func watchPlatform(leg: RideLeg, trains: [PlacedTrain], boardIndex i0: Int) {
        let hop = RouteFinder.hopMinutes(leg.line.id)
        var best: (train: PlacedTrain, d: Double)?
        var departed: PlacedTrain?
        var seen: [String: Double] = [:]
        for p in trains {
            let d = distance(p, to: i0, leg: leg)
            seen[p.id] = d
            if d >= -0.05 && d < (best?.d ?? .infinity) { best = (p, d) }
            if let before = lastSeen[p.id], before >= -0.1, before <= 0.65, d <= -0.25, d >= -1.5 {
                departed = p
            }
        }
        lastSeen = seen
        if let best {
            let stops = max(best.d, 0)
            let dest = Arrival(train: best.train.train, stops: stops, minutes: 0).destinationText
            incoming = Incoming(destination: dest, stops: stops, minutes: Int((stops * hop).rounded()))
        } else {
            incoming = nil
        }
        // 실제 수신한 열차 위치일 때만 "떠난 열차에 탔다"고 본다. 미리보기 열차는 실제 열차가 아니다.
        let live = store?.subwaySource[leg.line.id]?.isLive == true
        if let departed, live, !departed.train.estimated, boardingPlausible() {
            board(departed.train)
        }
    }

    /// 열차가 떠난 순간 "탔다"고 볼 수 있는지.
    /// GPS가 없거나 45초 넘게 끊겼으면(지하 승강장에 들어감) 탔다고 본다.
    /// GPS가 살아 있으면 역에서 400m 안이면서 실제로 움직이고 있을 때만 탔다고 본다.
    /// (역 근처 길 위에 서 있는데 열차가 떠났다고 탄 것으로 치면 안 된다)
    private func boardingPlausible() -> Bool {
        // 움직임 센서가 걷는 중이거나 오래 멈춰 있다고 하면 아직 안 탔다.
        if motion == .walking || (motion == .still && motionSeconds > 40) { return false }
        guard let fix = lastFix, Date().timeIntervalSince(fix.timestamp) < 45,
              let c = current?.coordinate else { return true }
        let meters = fix.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
        return meters < 400 && (fix.speed > 3 || motion == .vehicle)
    }

    private func board(_ train: SubwayTrain) {
        boardedAt = Date()
        trainNumber = train.id
        phase = .riding
        source = .train
        trainLostSince = nil
        ridingSince = Date()
        ridingFromMinute = stops[index].minute
        incoming = nil
        lastSeen = [:]
        pushActivity()
    }

    /// 센서나 시간으로 따라가던 중 실시간 열차가 잡히면, 지금 역 바로 근처에 있는 같은 방향 열차를 내 열차로 삼는다.
    private func adoptTrain(leg: RideLeg, trains: [PlacedTrain]) {
        guard store?.subwaySource[leg.line.id]?.isLive == true, source != .manual,
              Date().timeIntervalSince(boardedAt) > 20 else { return }
        let k = index - leg.firstStop
        guard leg.segIndex.indices.contains(k) else { return }
        let here = leg.segIndex[k]
        // 지금 역에서 앞뒤 반 정거장 안에 있는 실제 열차 중 가장 가까운 것
        let candidates = trains.filter { !$0.train.estimated }
            .map { ($0, distance($0, to: here, leg: leg)) }
            .filter { abs($0.1) <= 0.6 }
        guard let best = candidates.min(by: { abs($0.1) < abs($1.1) }) else { return }
        // 후보가 둘 이상 비슷하게 가까우면 고르지 않는다(잘못 따라가는 것보다 시간으로 가는 게 낫다)
        if candidates.filter({ abs(abs($0.1) - abs(best.1)) < 0.2 }).count > 1 { return }
        trainNumber = best.0.id
        source = .train
        trainLostSince = nil
    }

    /// 타고 있는 동안: 탄 열차의 위치로 지금 역을 정한다.
    private func trackTrain(leg: RideLeg, trains: [PlacedTrain]) {
        guard let number = trainNumber else { return }
        guard let p = trains.first(where: { $0.id == number }) else {
            let since = trainLostSince ?? Date()
            trainLostSince = since
            if Date().timeIntervalSince(since) > 90 {
                // 열차 정보가 끊겼다: 지금 역부터 시간으로 이어 간다.
                trainNumber = nil
                source = .time
                ridingSince = Date()
                ridingFromMinute = stops[index].minute
            }
            return
        }
        trainLostSince = nil
        var at = leg.firstStop
        for (k, si) in leg.segIndex.enumerated() where distance(p, to: si, leg: leg) <= 0.05 {
            at = leg.firstStop + k
        }
        at = min(at, leg.lastStop)
        if at > index {
            source = .train
            move(to: at, confirmed: true)
        }
    }

    /// 열차를 따라가지 못할 때: 역 사이 평균 시간으로 앞으로 나아간다.
    /// GPS가 잡히는 곳(지상)에서는 GPS를 믿고 시간으로 움직이지 않는다. 그래야 가만히 있는데 역이 넘어가지 않는다.
    /// 시간만으로는 환승역과 도착역에 닿았다고 하지 않는다(열차·GPS·직접 고르기로만 확인).
    private func timeStep() {
        guard let leg = currentLeg else { return }
        if let fix = lastFix, Date().timeIntervalSince(fix.timestamp) < 90 { return }
        // 움직임 센서가 오래 멈춰 있거나 걷는 중이라고 하면 시간이 흘러도 역을 넘기지 않는다.
        if (motion == .still && motionSeconds > 60) || motion == .walking {
            ridingSince = Date()
            ridingFromMinute = stops[index].minute
            return
        }
        // 정차 감지가 돌고 있으면 시간만으로는 더 늦게(1.5배) 넘긴다. 정차 감지가 먼저 맞춘다.
        let slow = accelRunning ? 1.5 : 1.0
        let raw = ridingFromMinute + Date().timeIntervalSince(ridingSince) / 60 / slow
        var byTime = index
        for stop in stops where stop.id > index && stop.id < leg.lastStop && stop.minute <= raw {
            byTime = stop.id
        }
        if byTime > index {
            source = .time
            move(to: byTime, confirmed: false)
        }
    }

    /// 실시간 열차 정보가 없거나 늦을 때도 움직임 센서·GPS·시간표로 탑승과 하차를 알아챈다.
    /// - 탑승: 타는 역 가까이에서(또는 지하라 GPS가 끊긴 채) 차량 이동이 20초 넘게 이어지거나, GPS 속도가 초속 8m를 넘는다.
    /// - 하차·환승: 내릴 역에 닿을 시각이 거의 되었고, 차량 이동이 끝나 10초 넘게 걷거나 내릴 역 옆에 멈춰 있다.
    private func sensorStep() {
        let fixFresh = lastFix.map { Date().timeIntervalSince($0.timestamp) < 30 } ?? false

        if phase == .waiting, walkMinutesLeft == nil, let c = current?.coordinate {
            let station = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let near = lastFix.map { $0.distance(from: station) < 300 } ?? true
            let underground = !fixFresh
            let riding = (motion == .vehicle && motionSeconds >= 20) || accelRideSeconds >= 25 || departureSeen
            let fast = fixFresh && (lastFix?.speed ?? 0) > 8 && (lastFix.map { $0.distance(from: station) < 1500 } ?? false)
            if (riding && (near || underground)) || fast {
                boardBySensor()
            }
            return
        }

        guard phase == .riding, let target, target.id > index else { return }
        // 내릴 역 바로 앞까지 왔을 때만 본다(중간 역에서 걷는다고 내린 것으로 치지 않게)
        guard target.id - index <= 1 else { return }
        let raw = ridingFromMinute + Date().timeIntervalSince(ridingSince) / 60
        guard raw >= target.minute - 0.7, Date().timeIntervalSince(boardedAt) > 60 else { return }
        let walkedOff = motion == .walking && motionSeconds >= 10
        var stoppedThere = false
        if fixFresh, let fix = lastFix, let c = target.coordinate {
            stoppedThere = fix.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) < 250 && fix.speed >= 0 && fix.speed < 2
        }
        if walkedOff || stoppedThere {
            source = stoppedThere ? .gps : .time
            move(to: target.id, confirmed: true)
        }
    }

    /// 센서로 탑승을 확인했을 때: 열차 번호 없이 시간표로 따라가다가, 실시간 열차가 잡히면 그쪽으로 넘어간다.
    private func boardBySensor() {
        departureSeen = false
        platformQuiet = 0
        boardedAt = Date()
        trainNumber = nil
        phase = .riding
        source = .time
        trainLostSince = nil
        ridingSince = Date()
        ridingFromMinute = stops[index].minute
        incoming = nil
        lastSeen = [:]
        pushActivity()
    }

    private func move(to id: Int, confirmed: Bool) {
        let previous = index
        index = id
        if confirmed {
            ridingSince = Date()
            ridingFromMinute = stops[id].minute
        }
        let stop = stops[id]
        switch stop.kind {
        case .arrive:
            phase = .finished
            timer?.invalidate()
            timer = nil
            manager.stopUpdatingLocation()
            notify(title: "\(stop.name) 도착", body: "목적지에 도착했어요. 안내를 마칠게요.")
            pushActivity()
            if let activity {
                let last = activityState()
                Task { await activity.end(ActivityContent(state: last, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(300))) }
            }
            self.activity = nil
            return
        case .transfer:
            // 갈아타는 역: 다음 노선 승강장에서 다시 열차를 기다린다.
            phase = .waiting
            trainNumber = nil
            lastSeen = [:]
            incoming = nil
            lastFetch = .distantPast
            if let nextLine = stop.nextLine {
                notify(title: "\(stop.name) · 환승", body: "내려서 \(nextLine.name)으로 갈아타세요.")
            }
        default:
            if phase == .waiting { phase = .riding }
            if id > previous, let upcoming = next, upcoming.kind == .transfer || upcoming.kind == .arrive {
                let word = upcoming.kind == .arrive ? "도착역" : "환승역"
                notify(title: "다음 역은 \(upcoming.name)", body: "\(word)이에요. 내릴 준비를 하세요.")
            }
        }
        pushActivity()
    }

    private func notify(title: String, body: String) {
        guard !quiet else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: 위치

    private func handle(_ location: CLLocation) {
        // 순간적으로 튀는 값(앞 위치에서 초속 60m 넘게 움직인 것처럼 보이는 값)은 버린다.
        if let previous = lastFix {
            let seconds = max(location.timestamp.timeIntervalSince(previous.timestamp), 1)
            if location.distance(from: previous) / seconds > 60 && location.horizontalAccuracy > 30 { return }
        }
        lastFix = location
        guard phase == .waiting || phase == .riding else { return }
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 200 else { return }

        if phase == .waiting, let c = current?.coordinate {
            let meters = location.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            walkMeters = meters
            farFromStation = meters > 500
        } else {
            farFromStation = false
            walkMeters = nil
        }

        // 탄 것으로 판단한 뒤에도 GPS로 보니 지나온 역 옆에 멈춰 있으면 판단을 되돌린다.
        if phase == .riding, source != .manual, let leg = currentLeg, location.speed >= 0, location.speed < 2,
           Date().timeIntervalSince(boardedAt) > 45 {
            for id in stride(from: index - 1, through: leg.firstStop, by: -1) {
                guard let c = stops[id].coordinate else { continue }
                if location.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) < 150 {
                    source = .gps
                    if id == leg.firstStop {
                        index = id
                        phase = .waiting
                        trainNumber = nil
                        lastSeen = [:]
                    } else {
                        index = id
                        ridingSince = Date()
                        ridingFromMinute = stops[id].minute
                    }
                    pushActivity()
                    return
                }
            }
        }

        // 지금 역의 한 정거장 앞부터 네 정거장 뒤까지만 본다. 엉뚱한 역으로 튀지 않게 하기 위해서다.
        let low = max(0, index - 1)
        let high = min(stops.count - 1, index + 4)
        var best: Int?
        var bestDistance = 350.0
        for i in low...high {
            guard let c = stops[i].coordinate else { continue }
            let d = location.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            if d < bestDistance {
                bestDistance = d
                best = i
            }
        }
        guard let found = best else { return }

        if found > index {
            // 기다리던 중에는 걷는 속도로 다음 역 근처를 지나가는 것만으로는 탑승으로 치지 않는다.
            if phase == .waiting && location.speed < 7 && found < index + 2 { return }
            if phase == .waiting {
                phase = .riding
                boardedAt = Date()
            }
            source = .gps
            move(to: found, confirmed: true)
        }
    }

    private func startLocation() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            locationDenied = false
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.startUpdatingLocation()
            // 화면을 꺼도 위치를 계속 받도록 백그라운드 세션을 잡아 둔다(iOS 17+).
            if backgroundSession == nil { backgroundSession = CLBackgroundActivitySession() }
        case .denied, .restricted:
            locationDenied = true
        default:
            break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.isActive && self.phase != .finished && !self.quiet { self.startLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.handle(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: 잠금화면·다이내믹 아일랜드

    var statusLabel: String {
        switch phase {
        case .waiting:
            if walkMinutesLeft != nil { return "역으로 걸어가는 중" }
            return current?.kind == .transfer ? "환승 열차 기다리는 중" : "열차 기다리는 중"
        case .finished: return "도착"
        default: return "이번 역"
        }
    }

    private func activityState() -> RideActivityAttributes.ContentState {
        let stop = current
        let goal = target
        let line = phase == .waiting ? (currentLeg?.line ?? stop?.line) : stop?.line
        return RideActivityAttributes.ContentState(
            label: statusLabel,
            station: stop?.name ?? "",
            lineShort: line?.short ?? "",
            colorHex: line?.color ?? "#1A6DFF",
            remaining: stopsToTarget,
            target: goal?.name ?? "",
            action: goal?.kind == .transfer ? "환승" : "도착"
        )
    }

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = RideActivityAttributes(destination: destination)
        activity = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: activityState(), staleDate: nil),
            pushType: nil
        )
    }

    private func pushActivity() {
        guard let activity else { return }
        let state = activityState()
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }
}
