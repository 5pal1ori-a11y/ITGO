import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// 탑승 안내 중 잠금화면과 다이내믹 아일랜드에 보여 줄 내용. 앱과 위젯 확장이 함께 쓴다.
struct RideActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "출발역", "이번 역", "도착"
        var label: String
        var station: String
        var lineShort: String
        var colorHex: String
        /// 다음에 내리거나 갈아탈 역까지 남은 정거장 수
        var remaining: Int
        var target: String
        /// "환승" 또는 "도착"
        var action: String
        /// 다음 역(없으면 nil)
        var next: String? = nil
        /// 목적지 도착 예정 시각
        var arrival: Date? = nil
        /// 기차 하차 알림처럼 정거장 수 대신 보여 줄 한 줄(없으면 남은 정거장 수를 쓴다)
        var note: String? = nil
    }

    var destination: String
}
#endif
