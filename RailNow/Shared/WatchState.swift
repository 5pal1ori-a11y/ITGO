import Foundation

/// 아이폰이 워치로 보내는 상태. 가장 마지막 것만 전달되면 된다.
struct WatchState: Codable, Equatable {
    /// 지하철 탑승 안내
    struct Guide: Codable, Equatable {
        /// "이번 역", "열차 기다리는 중", "도착"
        var label: String
        var station: String
        var next: String?
        var lineShort: String
        var colorHex: String
        /// 내리거나 갈아탈 역까지 남은 정거장 수
        var remaining: Int
        var target: String
        /// "환승" 또는 "도착"
        var action: String
        var arrival: Date?
        var finished: Bool
    }

    /// 기차 하차 알림
    struct Rail: Codable, Equatable {
        /// "KTX 105"
        var title: String
        var stop: String
        var colorHex: String
        var eta: Date
        var lead: Int
    }

    /// "노선ID|역 이름"
    var favorites: [String] = []
    var guide: Guide?
    var rail: Rail?

    static let contextKey = "state"

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.contextKey: data]
    }

    static func decode(_ context: [String: Any]) -> WatchState? {
        guard let data = context[contextKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchState.self, from: data)
    }
}
