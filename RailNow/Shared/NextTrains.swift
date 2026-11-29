import Foundation

/// 위젯과 워치가 보여 주는 "이 역의 다음 열차".
struct StationBoard: Codable, Hashable {
    struct Train: Codable, Hashable {
        /// "성수행", "내선순환"
        var destination: String
        /// "곧 도착", "3분"
        var when: String
        /// "2정거장 전". 받은 뒤 시간이 흘러 어림한 값이면 비어 있다.
        var place: String
        /// 어림한 남은 시간(분)
        var minutes: Int
        /// 받은 뒤 흐른 시간만큼 줄여 어림한 값인지
        var approx = false

        /// 숫자로 보여 줄 남은 분. 곧 도착하면 nil.
        var number: Int? { minutes > 1 ? minutes : nil }
    }

    struct Side: Codable, Hashable {
        /// 이 방향의 다음 역 이름
        var toward: String
        var trains: [Train]
    }

    enum State: String, Codable {
        /// 실시간 위치로 계산했다
        case live
        /// 들어오는 열차가 없다(운행 종료 시간대 등)
        case empty
        /// 받지 못했다
        case failed
        /// 실시간 위치가 없는 노선이다
        case unsupported
    }

    var lineID: String
    var lineShort: String
    var lineName: String
    var colorHex: String
    var station: String
    var sides: [Side]
    var updated: Date
    var state: State

    var key: String { NextTrains.key(lineID: lineID, station: station) }

    var message: String? {
        switch state {
        case .live: return nil
        case .empty: return "지금 들어오는 열차가 없어요"
        case .failed: return "열차 정보를 받지 못했어요"
        case .unsupported: return "실시간 정보가 없는 노선이에요"
        }
    }

    /// 받은 지 `elapsed`분 지났을 때의 모습. 남은 시간을 그만큼 줄이고, 이미 지나갔을 열차는 뺀다.
    func advanced(by elapsed: Int) -> StationBoard {
        guard elapsed > 0, state == .live else { return self }
        var copy = self
        copy.sides = sides.map { side in
            var next = side
            next.trains = side.trains.compactMap { train in
                let left = train.minutes - elapsed
                guard left >= 0 else { return nil }
                var t = train
                t.minutes = left
                t.when = left <= 1 ? "곧 도착" : "\(left)분"
                t.place = ""
                t.approx = true
                return t
            }
            return next
        }
        return copy
    }

    /// 한 줄 요약: "역삼 3분 · 교대 곧 도착"
    var summary: String {
        if let message { return message }
        return sides.prefix(2).map { "\($0.toward) \($0.trains.first?.when ?? "없음")" }.joined(separator: " · ")
    }
}

enum NextTrains {
    /// 즐겨찾는 역과 같은 형식: "노선ID|역 이름"
    static func key(lineID: String, station: String) -> String { "\(lineID)|\(station)" }

    static func split(_ key: String) -> (lineID: String, station: String)? {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    static func line(_ id: String) -> SubwayLine? {
        SubwayCatalog.shared.lines.first { $0.id == id }
    }

    /// 실시간 위치를 받아 이 역으로 들어오는 열차를 방향별로 계산한다.
    static func board(lineID: String, station: String, limit: Int = 2) async -> StationBoard {
        await boards(keys: [key(lineID: lineID, station: station)], limit: limit).first
            ?? StationBoard(lineID: lineID, lineShort: "", lineName: "", colorHex: "#1A5FE0", station: station,
                            sides: [], updated: Date(), state: .failed)
    }

    /// 여러 역을 한꺼번에. 같은 노선은 한 번만 받는다.
    static func boards(keys: [String], limit: Int = 2) async -> [StationBoard] {
        let now = Date()
        var wanted: [(key: String, line: SubwayLine, spot: StationSpot)] = []
        for key in keys {
            guard let parts = split(key), let line = line(parts.lineID), let spot = line.spot(named: parts.station) else { continue }
            wanted.append((key, line, spot))
        }
        // 노선별로 열차 위치를 받는다.
        var placed: [String: [PlacedTrain]] = [:]
        var failed = Set<String>()
        var lines: [String: SubwayLine] = [:]
        for item in wanted { lines[item.line.id] = item.line }
        await withTaskGroup(of: (String, [PlacedTrain]?).self) { group in
            for line in lines.values {
                guard let liveName = line.live, Backend.base != nil else { continue }
                group.addTask {
                    guard let trains = try? await SubwayLiveService.fetchFromServer(lineName: liveName) else { return (line.id, nil) }
                    return (line.id, trains.compactMap { line.place($0) })
                }
            }
            for await (id, list) in group {
                if let list { placed[id] = list } else { failed.insert(id) }
            }
        }
        return wanted.map { item in
            var board = StationBoard(
                lineID: item.line.id, lineShort: item.line.short, lineName: item.line.name, colorHex: item.line.color,
                station: item.spot.name, sides: [], updated: now, state: .unsupported
            )
            if failed.contains(item.line.id) {
                board.state = .failed
                return board
            }
            guard let trains = placed[item.line.id] else { return board }
            for towardStart in [true, false] {
                guard let next = towardStart ? item.spot.upNext : item.spot.downNext else { continue }
                let arrivals = item.spot.arrivals(from: trains, towardStart: towardStart, limit: limit)
                board.sides.append(StationBoard.Side(
                    toward: next,
                    trains: arrivals.map {
                        StationBoard.Train(destination: $0.destinationText, when: $0.whenText, place: $0.whereText, minutes: $0.minutes)
                    }
                ))
            }
            board.state = board.sides.allSatisfy { $0.trains.isEmpty } ? .empty : .live
            return board
        }
    }

    struct Near: Hashable {
        /// "노선ID|역 이름"
        var key: String
        var meters: Double

        var distanceText: String {
            meters < 1000 ? "\(Int((meters / 10).rounded()) * 10)m" : String(format: "%.1fkm", meters / 1000)
        }
    }

    /// 내 위치에서 가까운 역(실시간 위치가 있는 노선만). 거리순.
    static func nearest(latitude: Double, longitude: Double, limit: Int = 3, within: Double = 1500) -> [Near] {
        var out: [Near] = []
        let k = cos(latitude * .pi / 180)
        for line in SubwayCatalog.shared.lines where line.live != nil {
            for (name, c) in line.coords where c.count >= 2 {
                let dy = (c[0] - latitude) * 111_320
                let dx = (c[1] - longitude) * 111_320 * k
                let d = (dx * dx + dy * dy).squareRoot()
                guard d <= within, line.spot(named: name) != nil else { continue }
                out.append(Near(key: key(lineID: line.id, station: name), meters: d))
            }
        }
        return Array(out.sorted { $0.meters < $1.meters }.prefix(limit))
    }

    /// 실시간 위치가 있는 노선의 역 가운데 이름에 `text`가 들어가는 것. (노선ID, 역, 노선 이름)
    static func stations(matching text: String, limit: Int = 40) -> [(lineID: String, station: String, lineName: String)] {
        let query = text.trimmingCharacters(in: .whitespaces)
        var out: [(String, String, String)] = []
        var seen = Set<String>()
        for line in SubwayCatalog.shared.lines where line.live != nil {
            for stations in line.segments {
                for name in stations where query.isEmpty || name.contains(query) {
                    let id = key(lineID: line.id, station: name)
                    guard seen.insert(id).inserted else { continue }
                    out.append((line.id, name, line.name))
                    if out.count >= limit { return out }
                }
            }
        }
        return out
    }

    /// 위젯을 고르는 화면이나 자리 표시에 쓰는 보기 자료(실제 열차가 아니다).
    static let sample = StationBoard(
        lineID: "2", lineShort: "2", lineName: "2호선", colorHex: "#00A84D", station: "강남",
        sides: [
            StationBoard.Side(toward: "역삼", trains: [
                StationBoard.Train(destination: "내선순환", when: "3분", place: "2정거장 전", minutes: 3),
                StationBoard.Train(destination: "성수행", when: "8분", place: "4정거장 전", minutes: 8),
                StationBoard.Train(destination: "내선순환", when: "13분", place: "7정거장 전", minutes: 13),
            ]),
            StationBoard.Side(toward: "교대", trains: [
                StationBoard.Train(destination: "외선순환", when: "곧 도착", place: "전역 출발", minutes: 1),
                StationBoard.Train(destination: "신도림행", when: "6분", place: "3정거장 전", minutes: 6),
                StationBoard.Train(destination: "외선순환", when: "11분", place: "6정거장 전", minutes: 11),
            ]),
        ],
        updated: Date(), state: .live
    )

    static let sample2 = StationBoard(
        lineID: "1", lineShort: "1", lineName: "1호선", colorHex: "#0052A4", station: "서울",
        sides: [
            StationBoard.Side(toward: "시청", trains: [
                StationBoard.Train(destination: "광운대행", when: "5분", place: "2정거장 전", minutes: 5),
            ]),
            StationBoard.Side(toward: "남영", trains: [
                StationBoard.Train(destination: "인천행", when: "2분", place: "전역 출발", minutes: 2),
            ]),
        ],
        updated: Date(), state: .live
    )

    static let sample3 = StationBoard(
        lineID: "shinbundang", lineShort: "신분", lineName: "신분당선", colorHex: "#D4003B", station: "판교",
        sides: [
            StationBoard.Side(toward: "청계산입구", trains: [
                StationBoard.Train(destination: "신사행", when: "곧 도착", place: "전역 출발", minutes: 1),
            ]),
            StationBoard.Side(toward: "정자", trains: [
                StationBoard.Train(destination: "광교행", when: "7분", place: "3정거장 전", minutes: 7),
            ]),
        ],
        updated: Date(), state: .live
    )
}
