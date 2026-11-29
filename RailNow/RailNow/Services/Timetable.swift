import Foundation

/// 시간표 기반 열차 위치(부산 도시철도 1~4호선).
/// 부산교통공사 열차시각표를 역마다 받아(잇고 서버가 하루 동안 캐시) 열차 번호로 이어 붙이고,
/// 지금 시각이 어느 두 역 사이인지로 열차 위치를 정한다. 지연은 반영되지 않는다.
@MainActor
final class TimetableStore {
    static let shared = TimetableStore()

    /// 한 열차의 운행: 역(노선 자료 순서)과 그 역 도착 시각(운행일 0시부터 초)
    struct Run {
        let number: String
        let towardStart: Bool
        let destination: String
        let stops: [(index: Int, time: Double)]
    }

    private var cache: [String: (day: String, runs: [Run])] = [:]
    private var loading: [String: Task<[Run], Error>] = [:]

    enum Failure: Error { case noServer, empty }

    /// 노선이 시간표를 지원하는지(역 번호가 있고 서버가 있을 때)
    static func supports(_ line: SubwayLine) -> Bool {
        line.codes != nil && Backend.base != nil
    }

    /// 운행일: 새벽 3시 전은 전날 운행으로 본다
    static func serviceDay(_ date: Date) -> Date {
        KST.secondsOfDay(date) < 3 * 3600 ? date.addingTimeInterval(-86400) : date
    }

    /// 요일 구분: 평일 1, 토요일 2, 일요일 3(공휴일은 아직 따로 보지 않는다)
    static func dayType(_ date: Date) -> String {
        switch KST.calendar.component(.weekday, from: serviceDay(date)) {
        case 1: return "3"
        case 7: return "2"
        default: return "1"
        }
    }

    func runs(_ line: SubwayLine, at date: Date) async throws -> [Run] {
        guard Self.supports(line), let codes = line.codes else { throw Failure.noServer }
        let day = Self.dayType(date)
        let key = "\(line.id)|\(KST.calendar.startOfDay(for: Self.serviceDay(date)).timeIntervalSince1970)"
        if let hit = cache[key], hit.day == day { return hit.runs }
        if let running = loading[key] { return try await running.value }
        let task = Task { try await Self.download(line: line, codes: codes, day: day) }
        loading[key] = task
        defer { loading[key] = nil }
        let runs = try await task.value
        cache[key] = (day, runs)
        return runs
    }

    /// 역마다 시각표를 받아 열차 번호·방향으로 묶는다.
    private static func download(line: SubwayLine, codes: [String: Int], day: String) async throws -> [Run] {
        let stations = line.segments.first ?? []
        let nameByCode = Dictionary(uniqueKeysWithValues: codes.map { ($0.value, $0.key) })
        // 역별 [(열차번호, 방향, 요일, 도착 초, 종착 번호)]
        typealias Row = (train: String, updown: String, day: String, time: Double, end: Int?)
        var rowsByIndex: [Int: [Row]] = [:]
        try await withThrowingTaskGroup(of: (Int, [Row]).self) { group in
            for (i, name) in stations.enumerated() {
                guard let code = codes[name],
                      let url = Backend.url("busantime", [URLQueryItem(name: "scode", value: String(code)),
                                                          URLQueryItem(name: "day", value: "1"),
                                                          URLQueryItem(name: "updown", value: "0")]) else { continue }
                group.addTask {
                    let (data, response) = try await URLSession.shared.data(from: url)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { return (i, []) }
                    return (i, parse(data))
                }
            }
            for try await (i, rows) in group { rowsByIndex[i] = rows }
        }

        // 그날 요일 구분이 없으면 평일 시간표를 쓴다
        let allDays = Set(rowsByIndex.values.flatMap { $0.map(\.day) })
        let useDay = allDays.contains(day) ? day : (allDays.contains("1") ? "1" : (allDays.first ?? day))

        var byTrain: [String: [(index: Int, time: Double, end: Int?)]] = [:]
        for (i, rows) in rowsByIndex {
            for r in rows where r.day == useDay {
                byTrain["\(r.train)|\(r.updown)", default: []].append((i, r.time, r.end))
            }
        }
        var runs: [Run] = []
        for (key, list) in byTrain where list.count >= 2 {
            let stops = list.sorted { $0.time < $1.time }
            guard let first = stops.first, let last = stops.last, first.index != last.index else { continue }
            let towardStart = last.index < first.index
            let dest = last.end.flatMap { nameByCode[$0] } ?? stations[last.index]
            runs.append(Run(number: String(key.split(separator: "|").first ?? ""), towardStart: towardStart,
                            destination: dest, stops: stops.map { ($0.index, $0.time) }))
        }
        if runs.isEmpty { throw Failure.empty }
        return runs
    }

    /// 응답: body.items.item(배열 또는 하나)에서 trainno, updown, dayType, arrtime(HH:MM:SS), endcode
    nonisolated private static func parse(_ data: Data) -> [(train: String, updown: String, day: String, time: Double, end: Int?)] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["body"] as? [String: Any] else { return [] }
        var items: [[String: Any]] = []
        if let wrap = body["items"] as? [String: Any] {
            if let list = wrap["item"] as? [[String: Any]] { items = list }
            else if let one = wrap["item"] as? [String: Any] { items = [one] }
        } else if let list = body["items"] as? [[String: Any]] {
            items = list
        }
        func text(_ v: Any?) -> String {
            if let s = v as? String { return s }
            if let n = v as? NSNumber { return n.stringValue }
            return ""
        }
        return items.compactMap { item in
            let parts = text(item["arrtime"]).split(separator: ":").compactMap { Double($0) }
            guard parts.count >= 2 else { return nil }
            var t = parts[0] * 3600 + parts[1] * 60 + (parts.count > 2 ? parts[2] : 0)
            if t < 3 * 3600 { t += 86400 }   // 자정 넘은 열차는 전날 운행
            return (text(item["trainno"]), text(item["updown"]), text(item["dayType"]), t, Int(text(item["endcode"])))
        }
    }

    /// 지금 운행 중인 열차를 노선도용 열차로 만든다.
    static func trains(line: SubwayLine, runs: [Run], at date: Date) -> [SubwayTrain] {
        let stations = line.segments.first ?? []
        var t = KST.secondsOfDay(date)
        if t < 3 * 3600 { t += 86400 }
        var out: [SubwayTrain] = []
        for run in runs {
            guard let first = run.stops.first, let last = run.stops.last,
                  t >= first.time - 20, t <= last.time + 20 else { continue }
            var station = stations[first.index]
            var status: SubwayTrain.Status = .arrived
            for k in 0..<run.stops.count {
                let here = run.stops[k]
                let next = k + 1 < run.stops.count ? run.stops[k + 1] : nil
                if let next, t >= here.time, t < next.time {
                    let since = t - here.time
                    let span = max(next.time - here.time, 1)
                    if since < 25 {
                        station = stations[here.index]; status = .arrived
                    } else if since / span < 0.55 {
                        station = stations[here.index]; status = .departed
                    } else {
                        station = stations[next.index]; status = .approaching
                    }
                    break
                }
                if next == nil {
                    station = stations[here.index]; status = .arrived
                }
            }
            out.append(SubwayTrain(
                id: "\(line.id)-tt-\(run.number)-\(run.towardStart ? "u" : "d")",
                number: run.number, station: station, destination: run.destination,
                upbound: run.towardStart, status: status, express: false, lastCar: false,
                receivedAt: nil, estimated: false, segment: 0, towardStart: run.towardStart
            ))
        }
        return out
    }
}
