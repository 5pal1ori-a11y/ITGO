import Foundation

/// 정차 감지: 가속도·자기장·기압 신호로 열차의 "주행"과 "정차"를 나눠, 정차 한 번과 승강장 출발을 알린다.
/// 화면·센서와 떨어진 순수 계산이라 시뮬레이션으로 검사할 수 있다(RailNow/Tests/StopDetectorSim).
///
/// - 가속도: 달리는 열차의 잔잔한 흔들림(제곱평균 0.011~0.09g). 0.09g 넘으면 걷기·휴대폰 만지기로 보고 무시한다.
/// - 자기장: 모터가 가속·제동할 때 2초 표준편차가 2µT를 넘는다.
/// - 기압: 터널 주행 중 압력 변화(바깥에서 판단해 pressureActive로 넘긴다).
struct StopDetector {
    /// stop(run:): 정차 한 번, run은 앞 정차를 떠난 뒤 실제로 달린 초
    enum Event: Equatable { case stop(run: Double), departure }
    enum Shake { case quiet, ride, busy }

    /// 기다리는 중(승강장)이면 true. 출발 감지는 이때만 한다.
    var waiting = false

    private(set) var rideSeconds: Double = 0
    /// 가속도만으로 본 주행 시간. 탑승 판단은 이것만 쓴다(옆 선로 열차의 자기장·기압으로 오판하지 않게).
    private(set) var accelRideSeconds: Double = 0
    private(set) var quietSeconds: Double = 0
    /// 앞 정차를 떠난 뒤 달린 시간(초). 역에 서 있던 시간은 넣지 않는다.
    private(set) var runSeconds: Double = 0
    private(set) var lastShake: Shake = .quiet
    private var dwellCounted = false
    private var platformQuiet: Double = 0
    private var departureSent = false
    private var accelWindow: [Double] = []
    private var magWindow: [Double] = []

    static let rideMin = 0.011
    static let busyMin = 0.09
    static let magActiveSD = 2.0
    static let stopRide = 15.0      // 이만큼 달린 뒤
    static let stopQuiet = 5.0      // 이만큼 조용하면 정차 한 번
    static let platformQuietMin = 8.0
    static let departureRide = 12.0

    mutating func reset() {
        self = StopDetector(waiting: waiting)
    }

    /// 0.1초마다 한 번. g: 사용자 가속도 크기(중력 제외), mag: 보정된 자기장 크기(µT, 없으면 nil)
    mutating func feed(accel g: Double, mag: Double?, pressureActive: Bool, dt: Double = 0.1) -> Event? {
        accelWindow.append(g)
        if accelWindow.count > 30 { accelWindow.removeFirst(accelWindow.count - 30) }
        if let mag {
            magWindow.append(mag)
            if magWindow.count > 20 { magWindow.removeFirst(magWindow.count - 20) }
        }
        guard accelWindow.count >= 20 else { return nil }
        let rms = (accelWindow.reduce(0) { $0 + $1 * $1 } / Double(accelWindow.count)).squareRoot()
        var magActive = false
        if magWindow.count >= 15 {
            let mean = magWindow.reduce(0, +) / Double(magWindow.count)
            let sd = (magWindow.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(magWindow.count)).squareRoot()
            magActive = sd > Self.magActiveSD
        }

        let shake: Shake
        if rms >= Self.busyMin {
            shake = .busy
        } else if rms >= Self.rideMin || magActive || pressureActive {
            shake = .ride
        } else {
            shake = .quiet
        }
        lastShake = shake

        if rms >= Self.rideMin && rms < Self.busyMin {
            accelRideSeconds += dt
        } else {
            accelRideSeconds = max(0, accelRideSeconds - dt * 2)
        }

        var event: Event?
        switch shake {
        case .ride:
            // 정차(5초 넘는 조용함)를 끝내고 다시 달리기 시작하면 달린 시간을 새로 잰다
            if quietSeconds >= Self.stopQuiet { runSeconds = 0 }
            runSeconds += dt
            rideSeconds += dt
            if quietSeconds >= Self.platformQuietMin, waiting { platformQuiet = quietSeconds }
            quietSeconds = 0
            if rideSeconds > 8 { dwellCounted = false }
            if waiting, platformQuiet >= Self.platformQuietMin, accelRideSeconds >= Self.departureRide, !departureSent {
                departureSent = true
                event = .departure
            }
        case .quiet:
            quietSeconds += dt
            if quietSeconds >= Self.stopQuiet, rideSeconds >= Self.stopRide, !dwellCounted {
                dwellCounted = true
                rideSeconds = 0
                if !waiting { event = .stop(run: runSeconds) }
            }
            if quietSeconds > 120 { rideSeconds = 0 }
        case .busy:
            runSeconds += dt
            rideSeconds = max(0, rideSeconds - dt)
            quietSeconds = 0
            platformQuiet = 0
        }
        if !waiting { departureSent = false; platformQuiet = 0 }
        return event
    }
}

/// 정차 한 번을 "역 도착"으로 받아들일지: 시간표로 신호 대기를 거른다.
enum StopGate {
    /// runMinutes: 앞 정차를 떠난 뒤 실제로 달린 분, hop: 다음 역까지 시간표상 분(정차 시간 포함), sinceEvent: 지난 정차 감지 뒤 초
    /// 역 사이를 45%도 못 달리고 선 것은 신호 대기로 본다.
    static func accept(runMinutes: Double, hop: Double, sinceEvent: TimeInterval) -> Bool {
        sinceEvent > 35 && runMinutes >= max(hop, 1) * 0.45
    }
}
