import Foundation

private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 15
    config.waitsForConnectivity = false
    return URLSession(configuration: config)
}()

private func text(_ value: Any?) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}

/// 공공데이터포털 국토교통부 TAGO 열차정보(TrainInfo, 2026년 3월에 TrainInfoService에서 주소가 바뀌었다).
/// 출발역·도착역·날짜로 그날 열차 목록(열차번호, 종류, 출발·도착 시각)을 준다.
/// 열차의 현재 좌표를 주는 공개 API는 없어서, 이 시간표로 위치를 추정한다.
enum RailScheduleService {
    private static let base = "https://apis.data.go.kr/1613000/TrainInfo"
    private static let stationCacheKey = "tagoStationIDs.v2"

    private static func encodedKey(_ key: String) -> String {
        if key.contains("%") { return key }   // 이미 인코딩된 키
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
    }

    /// `key`가 nil이면 잇고 서버를 거친다.
    private static func items(_ operation: String, key: String?, query: String) async throws -> [[String: Any]] {
        let address: String
        if let key {
            address = "\(base)/\(operation)?serviceKey=\(encodedKey(key))&_type=json&numOfRows=400&pageNo=1\(query)"
        } else if let server = Backend.base {
            address = "\(server.absoluteString)/tago?op=\(operation)\(query)"
        } else {
            throw ServiceError(message: "서버 주소가 없어요")
        }
        guard let url = URL(string: address) else { throw ServiceError(message: "요청 주소를 만들지 못했어요") }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            let reason = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw ServiceError(message: reason ?? "시간표 응답 오류 (\(http.statusCode))")
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = (root["response"] as? [String: Any])?["body"] as? [String: Any]
        else {
            // 인증 오류는 _type=json이어도 XML로 온다.
            let raw = String(data: data, encoding: .utf8) ?? ""
            if raw.contains("SERVICE_KEY") { throw ServiceError(message: "공공데이터포털 인증키가 등록되지 않았어요") }
            if raw.contains("LIMITED_NUMBER") { throw ServiceError(message: "공공데이터포털 하루 호출 한도를 넘었어요") }
            throw ServiceError(message: "공공데이터포털 응답을 읽지 못했어요")
        }
        guard let wrapper = body["items"] as? [String: Any] else { return [] }   // 결과가 없으면 빈 문자열
        if let list = wrapper["item"] as? [[String: Any]] { return list }
        if let one = wrapper["item"] as? [String: Any] { return [one] }
        return []
    }

    /// 역 이름 → 역 ID. 한 번 받아 기기에 저장해 둔다.
    private static func stationIDs(key: String?) async throws -> [String: String] {
        if let cached = UserDefaults.standard.dictionary(forKey: stationCacheKey) as? [String: String],
           cached.count > 50 {
            return cached
        }
        var map: [String: String] = [:]
        let cities = try await items("GetCtyCodeList", key: key, query: "")
        for city in cities {
            let code = text(city["citycode"])
            guard !code.isEmpty else { continue }
            let stations = try await items("GetCtyAcctoTrainSttnList", key: key, query: "&cityCode=\(code)")
            for s in stations {
                let name = text(s["nodename"])
                let id = text(s["nodeid"])
                if !name.isEmpty, !id.isEmpty { map[name] = id }
            }
        }
        guard !map.isEmpty else { throw ServiceError(message: "역 목록을 받지 못했어요") }
        UserDefaults.standard.set(map, forKey: stationCacheKey)
        return map
    }

    private static func lookup(_ names: [String], in map: [String: String]) -> String? {
        for name in names {
            if let id = map[name] { return id }
        }
        for name in names {
            if let hit = map.first(where: { $0.key.hasPrefix(name) }) { return hit.value }
        }
        return nil
    }

    static func trains(day: Date, key: String?) async throws -> [RailTrain] {
        let ids = try await stationIDs(key: key)
        let date = KST.ymd(day)
        var cache: [String: [[String: Any]]] = [:]
        var out: [RailTrain] = []

        for route in RailCatalog.routes {
            guard let origin = lookup(route.originNames, in: ids),
                  let destination = lookup(route.destinationNames, in: ids) else { continue }
            for reversed in [false, true] {
                let from = reversed ? destination : origin
                let to = reversed ? origin : destination
                let pair = "\(from)>\(to)"
                let rows: [[String: Any]]
                if let hit = cache[pair] {
                    rows = hit
                } else {
                    rows = try await items(
                        "GetStrtpntAlocFndTrainInfo", key: key,
                        query: "&depPlaceId=\(from)&arrPlaceId=\(to)&depPlandTime=\(date)"
                    )
                    cache[pair] = rows
                }
                for row in rows {
                    let grade = text(row["traingradename"])
                    guard route.kind.matches(grade),
                          let depart = KST.parseStamp(text(row["depplandtime"])),
                          let arrive = KST.parseStamp(text(row["arrplandtime"])),
                          arrive > depart else { continue }
                    let number = text(row["trainno"])
                    out.append(RailTrain(
                        id: "\(route.id)-\(reversed ? "r" : "f")-\(number)-\(Int(depart.timeIntervalSince1970))",
                        routeID: route.id, reversed: reversed, number: number, kindName: grade,
                        depart: depart, arrive: arrive, scheduled: true
                    ))
                }
            }
        }
        guard !out.isEmpty else { throw ServiceError(message: "오늘 시간표를 받지 못했어요") }
        return out
    }

    enum StopLookup {
        /// 시간표에 있는 도착 시각
        case time(Date)
        /// 그 역까지 가는 열차 목록에 이 열차가 없다(서지 않는 것으로 보인다)
        case notStopping
        /// 확인하지 못했다
        case unknown
    }

    /// 열차가 중간 역에 닿는 시각. 출발역→그 역 시간표에서 같은 열차번호를 찾는다.
    static func arrival(of train: RailTrain, at stop: String, key: String?) async -> StopLookup {
        guard train.scheduled, !train.number.isEmpty else { return .unknown }
        do {
            let ids = try await stationIDs(key: key)
            let route = train.route
            let originNames = train.reversed ? route.destinationNames : route.originNames
            guard let from = lookup(originNames, in: ids), let to = ids[stop] else { return .unknown }
            let rows = try await items(
                "GetStrtpntAlocFndTrainInfo", key: key,
                query: "&depPlaceId=\(from)&arrPlaceId=\(to)&depPlandTime=\(KST.ymd(train.depart))"
            )
            for row in rows where text(row["trainno"]) == train.number {
                if let time = KST.parseStamp(text(row["arrplandtime"])),
                   time > train.depart, time <= train.arrive.addingTimeInterval(600) {
                    return .time(time)
                }
            }
            return rows.isEmpty ? .unknown : .notStopping
        } catch {
            return .unknown
        }
    }
}
