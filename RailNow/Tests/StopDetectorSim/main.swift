import Foundation

// 정차 감지 시뮬레이션: 실제 열차·승객 움직임을 흉내 낸 가속도·자기장·기압 신호를 0.1초 간격으로 넣고,
// 역을 정확히 세는지·탑승(출발)을 알아채는지·잘못 세지 않는지 검사한다.
// 실행: swiftc -O RailNow/RailNow/Services/StopDetector.swift RailNow/Tests/StopDetectorSim/main.swift -o sim && ./sim

// 같은 결과가 나오게 고정 시드 난수
struct RNG {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func gauss() -> Double {
        let u = max(next(), 1e-12), v = next()
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }
}

/// 신호 구간: 길이(초), 가속도 제곱평균(g), 자기장 흔들림(µT 표준편차), 기압 변화 여부
struct Phase {
    let seconds: Double
    let accel: Double
    let magSD: Double
    let pressure: Bool
    let label: String
}

func dwell(_ s: Double) -> Phase { Phase(seconds: s, accel: 0.005, magSD: 0.4, pressure: false, label: "정차") }
func depart() -> Phase { Phase(seconds: 15, accel: 0.04, magSD: 4.0, pressure: true, label: "출발 가속") }
func cruise(_ s: Double, accel: Double = 0.022) -> Phase { Phase(seconds: s, accel: accel, magSD: 1.0, pressure: true, label: "주행") }
func brake() -> Phase { Phase(seconds: 15, accel: 0.035, magSD: 4.0, pressure: true, label: "제동") }
func busy(_ s: Double) -> Phase { Phase(seconds: s, accel: 0.18, magSD: 1.0, pressure: false, label: "휴대폰 만짐/걷기") }
func platform(_ s: Double, passingTrain: Bool = false) -> Phase {
    Phase(seconds: s, accel: 0.004, magSD: passingTrain ? 5.0 : 0.4, pressure: passingTrain, label: passingTrain ? "승강장(옆 열차 통과)" : "승강장 대기")
}

/// 역 사이 한 구간(출발→주행→제동)
func hop(_ cruiseSeconds: Double, accel: Double = 0.022) -> [Phase] { [depart(), cruise(cruiseSeconds, accel: accel), brake()] }

struct Result {
    var stops: [Double] = []      // 정차 감지 시각(초)
    var accepted: [Double] = []   // 시간표 거름을 통과한 정차 시각
    var departures: [Double] = []
}

/// trip을 흘려 보낸다. waitingUntil: 이 시각 전에는 승강장 대기 상태(출발 감지만), 그 뒤에는 탑승 중.
/// hopMinutes: 시간표상 역 사이 시간(분). 정차가 감지되면 StopGate로 받아들일지 정한다.
func run(_ trip: [Phase], seed: UInt64, waitingUntil: Double = 0, hopMinutes: Double = 2.0) -> Result {
    var rng = RNG(state: seed)
    var d = StopDetector()
    var r = Result()
    var t = 0.0
    var lastAccepted = 0.0
    var lastEvent = -1000.0
    var boarded = waitingUntil == 0
    for p in trip {
        let n = Int(p.seconds * 10)
        for _ in 0..<n {
            // 3축 가우스 잡음의 크기 → 제곱평균이 p.accel이 되도록
            let s = p.accel / 3.0.squareRoot()
            let x = rng.gauss() * s, y = rng.gauss() * s, z = rng.gauss() * s
            let g = (x * x + y * y + z * z).squareRoot()
            let mag = 45 + rng.gauss() * p.magSD
            d.waiting = !boarded
            if let e = d.feed(accel: g, mag: mag, pressureActive: p.pressure) {
                switch e {
                case .departure:
                    r.departures.append(t)
                    if !boarded { boarded = true; lastAccepted = t; lastEvent = t }
                case .stop:
                    r.stops.append(t)
                    if StopGate.accept(sinceStation: (t - lastAccepted) / 60, hop: hopMinutes, sinceEvent: t - lastEvent) {
                        r.accepted.append(t)
                        lastAccepted = t
                    }
                    lastEvent = t
                }
            }
            t += 0.1
        }
    }
    return r
}

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String) {
    print((ok ? "PASS" : "FAIL") + "  " + name + " — " + detail)
    if !ok { failures += 1 }
}

// 1) 5개 역을 지나는 평범한 주행(역 사이 1.5~2.5분, 정차 25~40초): 정확히 5번
do {
    var trip: [Phase] = []
    let cruises: [Double] = [70, 100, 60, 120, 85]
    let dwells: [Double] = [30, 25, 40, 35, 30]
    for k in 0..<5 { trip += hop(cruises[k]); trip.append(dwell(dwells[k])) }
    for seed in [1, 2, 3, 4, 5] as [UInt64] {
        let r = run(trip, seed: seed)
        check("평범한 5개 역(시드 \(seed))", r.accepted.count == 5, "감지 \(r.stops.count)번, 인정 \(r.accepted.count)번 / 정답 5")
    }
}

// 2) 역 사이 터널에서 신호 대기로 15초 섰다 감: 정차 감지는 될 수 있어도 시간표 거름으로 인정 4번
do {
    var trip: [Phase] = []
    trip += hop(80); trip.append(dwell(30))
    trip += [depart(), cruise(15), brake(), dwell(15)]          // 출발 직후 신호 대기(역 아님)
    trip += [depart(), cruise(40), brake(), dwell(30)]
    trip += hop(90); trip.append(dwell(35))
    trip += hop(70); trip.append(dwell(30))
    let r = run(trip, seed: 11)
    check("출발 직후 신호 대기", r.accepted.count == 4, "감지 \(r.stops.count)번, 인정 \(r.accepted.count)번 / 정답 4")
}

// 3) 주행 중 휴대폰을 자주 만짐(큰 흔들림 3~6초): 그래도 정확히 4번
do {
    var trip: [Phase] = []
    for k in 0..<4 {
        trip += [depart(), cruise(30), busy(4), cruise(30), busy(6), cruise(20), brake()]
        trip.append(dwell(30 + Double(k) * 3))
    }
    let r = run(trip, seed: 21)
    check("주행 중 휴대폰 만짐", r.accepted.count == 4, "감지 \(r.stops.count)번, 인정 \(r.accepted.count)번 / 정답 4")
}

// 4) 진동이 아주 적은 신형 열차(가속도 0.008g): 자기장·기압으로 주행을 잡아 정확히 4번
do {
    var trip: [Phase] = []
    for _ in 0..<4 {
        trip += [Phase(seconds: 15, accel: 0.008, magSD: 4.0, pressure: true, label: "조용한 출발"),
                 Phase(seconds: 80, accel: 0.008, magSD: 1.0, pressure: true, label: "조용한 주행"),
                 Phase(seconds: 15, accel: 0.008, magSD: 4.0, pressure: true, label: "조용한 제동"),
                 dwell(30)]
    }
    let r = run(trip, seed: 31)
    check("진동 적은 열차", r.accepted.count == 4, "감지 \(r.stops.count)번, 인정 \(r.accepted.count)번 / 정답 4")
}

// 5) 승강장 대기 중 옆 선로로 열차가 두 번 지나감: 탑승(출발)으로 오판하지 않음
do {
    let trip = [platform(40), platform(20, passingTrain: true), platform(30), platform(20, passingTrain: true), platform(30)]
    let r = run(trip, seed: 41, waitingUntil: 1e9)
    check("승강장 옆 열차 통과", r.departures.isEmpty, "출발 감지 \(r.departures.count)번 / 정답 0")
}

// 6) 승강장에서 기다리다 열차를 타고 출발: 출발 감지 후 3개 역 인정
do {
    var trip = [platform(60), dwell(25)]                 // 열차 안에서 문 닫힘 대기
    trip += hop(80); trip.append(dwell(30))
    trip += hop(90); trip.append(dwell(30))
    trip += hop(70); trip.append(dwell(30))
    let r = run(trip, seed: 51, waitingUntil: 1e9)
    let departAt = r.departures.first.map { String(format: "%.0f초", $0) } ?? "없음"
    check("승강장 대기 후 탑승", r.departures.count == 1 && r.accepted.count == 3,
          "출발 감지 \(departAt), 역 인정 \(r.accepted.count)번 / 정답 출발 1번·역 3번")
}

// 7) 역으로 걸어가는 중(큰 흔들림)과 멈춰 섬 반복: 출발 오판 없음
do {
    let trip = [busy(60), platform(10), busy(40), platform(15), busy(30)]
    let r = run(trip, seed: 61, waitingUntil: 1e9)
    check("걸어가다 멈춤 반복", r.departures.isEmpty, "출발 감지 \(r.departures.count)번 / 정답 0")
}

// 8) 같은 주행을 시드 30개로 반복해 정확도 계산
do {
    var trip: [Phase] = []
    let cruises: [Double] = [60, 95, 75, 110, 65, 85]
    for k in 0..<6 { trip += hop(cruises[k]); trip.append(dwell(22 + Double(k * 4))) }
    var exact = 0
    for seed in 100..<130 {
        if run(trip, seed: UInt64(seed)).accepted.count == 6 { exact += 1 }
    }
    check("6개 역 반복 30회", exact >= 29, "정확히 맞힌 횟수 \(exact)/30")
}

print(failures == 0 ? "모든 시나리오 통과" : "실패 \(failures)개")
exit(failures == 0 ? 0 : 1)
