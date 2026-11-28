import SwiftUI
import UIKit

// 색과 글꼴, 시간 계산.

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(
            .sRGB,
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255,
            opacity: 1
        )
    }

    init(light: String, dark: String) {
        self.init(uiColor: UIColor { trait in
            UIColor(Color(hex: trait.userInterfaceStyle == .dark ? dark : light))
        })
    }

    /// 배경색 위에 올릴 글자색. 밝은 노선색(9호선, 우이신설선 등)에서는 어두운 글자를 쓴다.
    static func onColor(hex: String) -> Color {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.62 ? Color(hex: "#14161A") : .white
    }
}

enum Palette {
    // 밝은 화면: 옅은 회색 바탕 위에 흰 카드. 어두운 화면: 검정 바탕 위에 짙은 회색 카드.
    // 채도 높은 색은 강조 파랑, 노선색, 열차 종류색뿐이다.
    static let background = Color(light: "#F2F4F6", dark: "#0B0C0E")
    static let surface = Color(light: "#FFFFFF", dark: "#18191C")
    static let raised = Color(light: "#F2F4F6", dark: "#232529")
    static let hairline = Color(light: "#EBEDF0", dark: "#2A2C31")
    static let ink = Color(light: "#191F28", dark: "#F2F3F5")
    static let sub = Color(light: "#6B7684", dark: "#9AA0A8")
    static let faint = Color(light: "#B0B8C1", dark: "#5A5F68")
    static let accent = Color(light: "#2F7BF6", dark: "#4D8EFF")
    static let accentSoft = Color(light: "#E8F1FE", dark: "#1A2740")
    static let star = Color(light: "#FFB020", dark: "#FFC043")
    static let brand = [Color(hex: "#0A3BE0"), Color(hex: "#0A6CF5"), Color(hex: "#2FA8FF")]
    static let live = Color(light: "#15A85A", dark: "#2EDB8A")
    static let track = Color(light: "#E5E8EB", dark: "#2A2C31")   // 고르기 칸의 바탕
    static let night = Color(hex: "#15171B")   // 안내 카드처럼 늘 어두운 면

    // 브랜드: 남색 머리 영역과 파랑→하늘 그라데이션
    static let navy = Color(hex: "#0E1A3D")
    static let navyDeep = Color(hex: "#091129")
    static let navyRaised = Color(hex: "#1B2A5C")
    static let brandStart = Color(hex: "#2F6BFF")
    static let brandEnd = Color(hex: "#1FB6F0")
    static var brandGradient: LinearGradient {
        LinearGradient(colors: [brandStart, brandEnd], startPoint: .leading, endPoint: .trailing)
    }
    static var navyGradient: LinearGradient {
        LinearGradient(colors: [navyRaised, navy, navyDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

enum PreWeight: String {
    case regular = "Pretendard-Regular"
    case medium = "Pretendard-Medium"
    case semibold = "Pretendard-SemiBold"
    case bold = "Pretendard-Bold"
}

extension Font {
    static func pre(_ size: CGFloat, _ weight: PreWeight = .regular) -> Font {
        .custom(weight.rawValue, size: size)
    }
}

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
