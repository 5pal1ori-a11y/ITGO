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

extension Color {
    /// 짙은 바탕(안내 띠) 위에 쓰는 노선색: 어두운 노선색은 늘 밝혀 읽히게 한다.
    static func lineOnDark(_ hex: String) -> Color {
        let base = UIColor(Color(hex: hex))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getRed(&r, green: &g, blue: &b, alpha: &a)
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        guard lum < 0.5 else { return Color(base) }
        let k = min(0.55, (0.5 - lum) * 1.6)
        return Color(UIColor(red: r + (1 - r) * k, green: g + (1 - g) * k, blue: b + (1 - b) * k, alpha: a))
    }

    /// 노선 구분용 색. 다크 모드에서 어두운 노선색(1호선 남색 등)은 바탕과 구분되게 밝힌다.
    static func line(_ hex: String) -> Color {
        let base = UIColor(Color(hex: hex))
        return Color(UIColor { traits in
            guard traits.userInterfaceStyle == .dark else { return base }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            base.getRed(&r, green: &g, blue: &b, alpha: &a)
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            guard lum < 0.42 else { return base }
            let k = min(0.45, (0.42 - lum) * 1.4)
            return UIColor(red: r + (1 - r) * k, green: g + (1 - g) * k, blue: b + (1 - b) * k, alpha: a)
        })
    }
}

/// 색 체계. 강조색은 Primary 하나만 쓰고, 그 밖의 채도 높은 색은 노선색·열차 종류색·상태색뿐이다.
enum Palette {
    // 라이트: 쿨 화이트 바탕에 흰 면, 차콜 글자. 다크: 반전이 아니라 따로 고른 짙은 회청색 단계.
    static let background = Color(light: "#FAFAFA", dark: "#121314")   // 오프화이트 / 짙은 차콜
    static let surface = Color(light: "#FFFFFF", dark: "#1C1D1F")      // 시트·지도 위 조작부·설정 묶음(한 단계 밝은 차콜)
    static let raised = Color(light: "#F2F2F4", dark: "#262729")        // 입력칸·눌린 상태
    static let hairline = Color(light: "#E3E3E6", dark: "#2E2F32")      // 구분선
    static let ink = Color(light: "#111214", dark: "#F2F2F3")           // 본문(거의 검정 / 거의 흰색)
    static let sub = Color(light: "#6B6E75", dark: "#A0A2A8")           // 중립 회색
    static let faint = Color(light: "#A2A5AC", dark: "#6A6C72")         // 아주 옅은 보조(장식 아님)
    static let accent = Color(light: "#1A5FE0", dark: "#5E95FF")        // 주요 동작에만
    static let accentSoft = Color(light: "#EDF2FD", dark: "#1D2638")
    static let live = Color(light: "#18935A", dark: "#3CC383")          // 실시간 점에만
    static let star = Color(light: "#E8A100", dark: "#F5C04A")
    static let error = Color(light: "#D93A3F", dark: "#F0595D")
    static let track = Color(light: "#EDEDF0", dark: "#262729")
    static let grouped = Color(light: "#F2F2F4", dark: "#121314")     // 설정처럼 묶음 목록 뒤 바탕
    static let night = Color(light: "#18191B", dark: "#26272A")       // 안내 띠(지도 위 차콜)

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
    static let small: CGFloat = 6
    static let medium: CGFloat = 10
    static let large: CGFloat = 12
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
    static var titleL: Font { .pre(24, .bold) }      // 화면 제목
    static var titleM: Font { .pre(19, .semibold) }  // 시트 제목
    static var section: Font { .pre(13, .semibold) } // 구역 머리(작고 차분하게)
    static var rowTitle: Font { .pre(16, .medium) }
    static var body15: Font { .pre(15, .regular) }
    static var caption13: Font { .pre(13, .regular) }
    static var micro: Font { .pre(11.5, .medium) }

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

    var system: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

extension Font {
    /// 앱 전체 글꼴: iOS 기본 서체(SF Pro, 한글은 Apple SD Gothic Neo). 이름은 예전 그대로 둔다.
    static func pre(_ size: CGFloat, _ weight: PreWeight = .regular) -> Font {
        .system(size: size, weight: weight.system)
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
