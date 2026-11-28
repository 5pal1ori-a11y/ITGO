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

/// 색 체계. 강조색은 Primary 하나만 쓰고, 그 밖의 채도 높은 색은 노선색·열차 종류색·상태색뿐이다.
enum Palette {
    static let background = Color(light: "#F5F7FA", dark: "#0E1014")   // 아주 밝은 쿨 그레이
    static let surface = Color(light: "#FFFFFF", dark: "#181A1F")
    static let raised = Color(light: "#EEF1F5", dark: "#23262D")        // 입력칸·보조 버튼 바탕
    static let hairline = Color(light: "#E6E9EE", dark: "#2A2E36")
    static let ink = Color(light: "#1C2128", dark: "#F1F3F6")           // 짙은 차콜
    static let sub = Color(light: "#6B7280", dark: "#9AA1AC")           // 중간 톤 그레이
    static let faint = Color(light: "#949CA8", dark: "#6B717C")
    static let accent = Color(light: "#2563EB", dark: "#5B8DEF")        // Primary
    static let accentSoft = Color(light: "#EAF1FD", dark: "#1B2740")
    static let live = Color(light: "#1E9E5A", dark: "#34C77B")          // Success
    static let star = Color(light: "#F59E0B", dark: "#FBBF24")          // Warning(앰버)·즐겨찾기
    static let error = Color(light: "#E5484D", dark: "#F2555A")
    static let track = Color(light: "#E9ECF1", dark: "#2A2E36")
    static let night = Color(hex: "#1C2128")

    // 예전 화면에서 쓰던 이름. 새 색 체계로 이어 둔다.
    static var success: Color { live }
    static var warning: Color { star }
    static let brand = [Color(hex: "#2563EB"), Color(hex: "#2563EB"), Color(hex: "#2563EB")]
    static let navy = Color(hex: "#1C2128")
    static let navyDeep = Color(hex: "#1C2128")
    static let navyRaised = Color(hex: "#1C2128")
    static let brandStart = Color(hex: "#2563EB")
    static let brandEnd = Color(hex: "#2563EB")
    static var brandGradient: LinearGradient {
        LinearGradient(colors: [accent, accent], startPoint: .leading, endPoint: .trailing)
    }
    static var navyGradient: LinearGradient {
        LinearGradient(colors: [accent, accent], startPoint: .leading, endPoint: .trailing)
    }
}

/// 모서리 규칙: 작은 배지·칩 10, 버튼·입력칸 14, 묶음(섹션)·시트 20
/// 모서리 규칙: 배지·입력칸·아이콘 칸 small, 버튼·조작부 medium, 카드·목록 묶음 large
enum Radius {
    static let small: CGFloat = 10
    static let medium: CGFloat = 14
    static let large: CGFloat = 18
}

/// 간격 규칙(4의 배수). 화면 좌우 여백은 gutter.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let gutter: CGFloat = 16
}

/// 글자 위계
/// 글자 위계: 화면 제목 > 시트 제목 > 구역 제목 > 줄 제목 > 본문 > 보조 > 아주 작은 표시.
/// 운행 시간·분·번호 같은 숫자는 num()으로 쓴다(SF 숫자, 자리 고정).
extension Font {
    static var titleL: Font { .pre(26, .bold) }      // 화면 제목
    static var titleM: Font { .pre(20, .bold) }      // 큰 숫자·시트 제목
    static var section: Font { .pre(17, .bold) }     // 구역 제목
    static var rowTitle: Font { .pre(16, .semibold) }
    static var body15: Font { .pre(15, .medium) }
    static var caption13: Font { .pre(13, .medium) }
    static var micro: Font { .pre(11.5, .semibold) }

    /// 숫자 전용: 자리 폭이 같아 시간이 바뀌어도 흔들리지 않는다.
    static func num(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default).monospacedDigit()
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
