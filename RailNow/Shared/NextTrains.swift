import Foundation

/// 위젯과 워치가 보여 주는 "이 역의 다음 열차".
struct StationBoard: Codable, Hashable {
    struct Train: Codable, Hashable {
        /// "성수행", "내선순환"
        var destination: String
        /// "곧 도착", "3분"
        var when: String
        /// "2정거장 전"
        var place: String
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

    /// 실시간 위치를 받아 이 역으로 들어오는 열차를 방향별로 두 대씩 계산한다.
    static func board(lineID: String, station: String) async -> StationBoard {
        let now = Date()
        guard let line = line(lineID), let spot = line.spot(named: station) else {
            return StationBoard(
                lineID: lineID, lineShort: "", lineName: "", colorHex: "#1A5FE0", station: station,
                sides: [], updated: now, state: .failed
            )
        }
        var board = StationBoard(
            lineID: line.id, lineShort: line.short, lineName: line.name, colorHex: line.color, station: station,
            sides: [], updated: now, state: .unsupported
        )
        guard let liveName = line.live, Backend.base != nil else { return board }
        do {
            let trains = try await SubwayLiveService.fetchFromServer(lineName: liveName)
            let placed = trains.compactMap { line.place($0) }
            for towardStart in [true, false] {
                guard let next = towardStart ? spot.upNext : spot.downNext else { continue }
                let arrivals = spot.arrivals(from: placed, towardStart: towardStart, limit: 2)
                board.sides.append(StationBoard.Side(
                    toward: next,
                    trains: arrivals.map {
                        StationBoard.Train(destination: $0.destinationText, when: $0.whenText, place: $0.whereText)
                    }
                ))
            }
            board.state = board.sides.allSatisfy { $0.trains.isEmpty } ? .empty : .live
        } catch {
            board.state = .failed
        }
        return board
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
                StationBoard.Train(destination: "내선순환", when: "3분", place: "2정거장 전"),
                StationBoard.Train(destination: "성수행", when: "8분", place: "4정거장 전"),
            ]),
            StationBoard.Side(toward: "교대", trains: [
                StationBoard.Train(destination: "외선순환", when: "곧 도착", place: "전역 출발"),
                StationBoard.Train(destination: "신도림행", when: "6분", place: "3정거장 전"),
            ]),
        ],
        updated: Date(), state: .live
    )
}
