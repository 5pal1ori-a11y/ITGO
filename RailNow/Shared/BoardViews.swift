import SwiftUI

// 위젯(홈 화면·잠금화면)에 쓰는 "다음 열차" 그림. 앱에서도 미리 볼 수 있게 위젯 전용 기능은 쓰지 않는다.

extension Color {
    /// "#RRGGBB" → 색
    static func hexString(_ hex: String) -> Color {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        return Color(
            .sRGB,
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255,
            opacity: 1
        )
    }

    /// 노선색 위에 올릴 글자색. 밝은 노선색에서는 어두운 글자를 쓴다.
    static func textOn(hex: String) -> Color {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.62 ? Color(.sRGB, red: 0.08, green: 0.09, blue: 0.1, opacity: 1) : .white
    }
}

/// 노선 표시(동그라미 또는 알약)
struct BoardLineTag: View {
    let board: StationBoard
    var size: CGFloat = 22

    var body: some View {
        Text(board.lineShort)
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(Color.textOn(hex: board.colorHex))
            .lineLimit(1)
            .padding(.horizontal, board.lineShort.count > 1 ? size * 0.28 : 0)
            .frame(minWidth: size, minHeight: size)
            .background(Color.hexString(board.colorHex), in: Capsule())
    }
}

private func clock(_ date: Date) -> String { KST.hm(date) }

/// 한 방향: "역삼 방면" 아래에 가장 먼저 오는 열차
private struct SideBlock: View {
    let side: StationBoard.Side
    let stale: Bool
    var big: CGFloat = 21
    var second = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(side.toward) 방면")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let first = side.trains.first {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(first.when)
                        .font(.system(size: big, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(second ? first.destination : first.place)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                if second {
                    Text(first.place)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if side.trains.count > 1 {
                        let next = side.trains[1]
                        Text("다음 \(next.when) · \(next.destination)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.top, 3)
                    }
                }
            } else {
                Text("열차 없음")
                    .font(.system(size: big * 0.72, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .opacity(stale ? 0.35 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 작은 위젯: 역 이름과 방향별 다음 열차 한 대씩
struct BoardSmallView<Accessory: View>: View {
    let board: StationBoard
    let stale: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                BoardLineTag(board: board, size: 21)
                Text(board.station)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                accessory()
            }
            Spacer(minLength: 6)
            if let message = board.message {
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { _, side in
                        SideBlock(side: side, stale: stale)
                    }
                }
            }
            Spacer(minLength: 4)
            Text(stale ? "눌러서 새로 고침" : "\(clock(board.updated)) 기준")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(stale ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tertiary))
                .monospacedDigit()
        }
    }
}

/// 중간 위젯: 방향별 두 대씩
struct BoardMediumView<Accessory: View>: View {
    let board: StationBoard
    let stale: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                BoardLineTag(board: board, size: 22)
                Text(board.station)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(1)
                Text(board.lineName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(stale ? "새로 고침 필요" : "\(clock(board.updated)) 기준")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(stale ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tertiary))
                    .monospacedDigit()
                accessory()
            }
            Spacer(minLength: 8)
            if let message = board.message {
                Text(message)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { index, side in
                        if index > 0 {
                            Rectangle().fill(.quaternary).frame(width: 1)
                        }
                        SideBlock(side: side, stale: stale, big: 24, second: true)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// 잠금화면(네모): 역 이름과 방향별 한 줄
struct BoardLockView: View {
    let board: StationBoard
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(board.station) · \(board.lineName)")
                .font(.system(size: 14, weight: .bold))
                .lineLimit(1)
            if let message = board.message {
                Text(message).font(.system(size: 12.5)).lineLimit(2)
            } else if stale {
                Text("앱을 열어 새로 고쳐 주세요").font(.system(size: 12.5)).lineLimit(2)
            } else {
                ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { _, side in
                    Text("\(side.toward) 방면 \(side.trains.first?.when ?? "열차 없음")")
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension StationBoard {
    /// 잠금화면 한 줄: "강남 역삼 3분 · 교대 곧 도착"
    var inlineText: String {
        if let message { return "\(station) \(message)" }
        let parts = sides.prefix(2).map { "\($0.toward) \($0.trains.first?.when ?? "없음")" }
        return "\(station) " + parts.joined(separator: " · ")
    }
}
