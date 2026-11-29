import Foundation

// 앱·위젯·워치가 함께 쓰는 시간 계산.

/// 한국 시간 기준 날짜 계산.
enum KST {
    static let zone = TimeZone(identifier: "Asia/Seoul") ?? .current

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }()

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func secondsOfDay(_ date: Date) -> Double {
        date.timeIntervalSince(startOfDay(date))
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    private static let hmFormatter = formatter("HH:mm")
    private static let hmsFormatter = formatter("HH:mm:ss")
    private static let ymdFormatter = formatter("yyyyMMdd")
    private static let dayFormatter = formatter("M월 d일 EEEE")
    private static let stampFormatter = formatter("yyyyMMddHHmmss")
    private static let dashedFormatter = formatter("yyyy-MM-dd HH:mm:ss")

    static func hm(_ date: Date) -> String { hmFormatter.string(from: date) }
    static func hms(_ date: Date) -> String { hmsFormatter.string(from: date) }
    static func ymd(_ date: Date) -> String { ymdFormatter.string(from: date) }
    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func parseStamp(_ text: String) -> Date? { stampFormatter.date(from: text) }
    static func parseDashed(_ text: String) -> Date? { dashedFormatter.date(from: text) }
}

/// 남은 시간을 "3분", "1시간 12분"처럼 쓴다.
func minutesText(_ interval: TimeInterval) -> String {
    let m = max(0, Int((interval / 60).rounded()))
    if m < 1 { return "곧" }
    if m < 60 { return "\(m)분" }
    return m % 60 == 0 ? "\(m / 60)시간" : "\(m / 60)시간 \(m % 60)분"
}
