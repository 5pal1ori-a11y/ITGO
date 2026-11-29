import Foundation

// 앱·위젯·워치가 함께 쓰는 실시간 열차 위치 받기.

struct ServiceError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 15
    config.waitsForConnectivity = false
    return URLSession(configuration: config)
}()

/// 잇고 중계 서버 주소. 빌드할 때 Supabase 프로젝트 ID를 넣는다. 없으면 nil.
enum Backend {
    static let base: URL? = {
        let ref = (Bundle.main.object(forInfoDictionaryKey: "ItgoProjectRef") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ref.isEmpty, !ref.hasPrefix("$"), ref.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return URL(string: "https://\(ref).supabase.co/functions/v1/itgo")
    }()

    static func url(_ path: String, _ items: [URLQueryItem]) -> URL? {
        guard let base else { return nil }
        var parts = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        parts?.queryItems = items
        return parts?.url
    }
}

private func text(_ value: Any?) -> String {
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return ""
}

/// 서울 열린데이터광장 "지하철 실시간 열차 위치정보" (realtimePosition).
/// 응답 필드: trainNo, statnNm, statnTnm(종착역), updnLine(0 상행·내선 / 1 하행·외선),
/// trainSttus(0 진입 / 1 도착 / 2 출발 / 3 전역출발), directAt(1 급행, 7 특급), lstcarAt(1 막차), recptnDt
enum SubwayLiveService {
    /// 잇고 서버를 거쳐 받는다. 서버가 인증키를 갖고 있고 결과를 15초 동안 나눠 준다.
    static func fetchFromServer(lineName: String) async throws -> [SubwayTrain] {
        guard let url = Backend.url("subway", [URLQueryItem(name: "line", value: lineName)]) else {
            throw ServiceError(message: "서버 주소가 없어요")
        }
        let (data, _) = try await session.data(from: url)
        return try parse(data)
    }

    /// 인증키로 서울시에 바로 묻는다(설정에 키를 직접 넣었을 때만).
    static func fetch(lineName: String, key: String) async throws -> [SubwayTrain] {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let name = lineName.addingPercentEncoding(withAllowedCharacters: allowed),
              let safeKey = key.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "http://swopenapi.seoul.go.kr/api/subway/\(safeKey)/json/realtimePosition/0/200/\(name)")
        else { throw ServiceError(message: "요청 주소를 만들지 못했어요") }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw ServiceError(message: "서울시 서버 응답 오류 (\(http.statusCode))")
        }
        return try parse(data)
    }

    private static func parse(_ data: Data) throws -> [SubwayTrain] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ServiceError(message: "열차 위치 응답을 읽지 못했어요")
        }
        guard let rows = root["realtimePositionList"] as? [[String: Any]] else {
            let code = text(root["code"])
            if code == "INFO-200" { return [] }   // 해당하는 데이터 없음 (운행 종료 시간대)
            let message = text(root["message"])
            throw ServiceError(message: message.isEmpty ? "서울시 응답에 열차 정보가 없어요" : message)
        }

        var seen = Set<String>()
        var out: [SubwayTrain] = []
        for row in rows {
            let number = text(row["trainNo"])
            let station = text(row["statnNm"])
            guard !number.isEmpty, !station.isEmpty, seen.insert(number).inserted else { continue }
            let direct = text(row["directAt"])
            out.append(SubwayTrain(
                id: number,
                number: number,
                station: station,
                destination: text(row["statnTnm"]),
                upbound: text(row["updnLine"]) == "0",
                status: SubwayTrain.Status(rawValue: Int(text(row["trainSttus"])) ?? 1) ?? .arrived,
                express: direct == "1" || direct == "7",
                lastCar: text(row["lstcarAt"]) == "1",
                receivedAt: KST.parseDashed(text(row["recptnDt"])),
                estimated: false
            ))
        }
        return out
    }
}
