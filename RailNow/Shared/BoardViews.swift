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

    /// 곧 도착하는 열차를 알리는 색
    static let boardUrgent = Color(.sRGB, red: 1.0, green: 0.37, blue: 0.2, opacity: 1)
}

/// 노선 표시(동그라미 또는 알약)
struct BoardLineTag: View {
    let short: String
    let colorHex: String
    var size: CGFloat = 22

    init(board: StationBoard, size: CGFloat = 22) {
        short = board.lineShort
        colorHex = board.colorHex
        self.size = size
    }

    init(short: String, colorHex: String, size: CGFloat = 22) {
        self.short = short
        self.colorHex = colorHex
        self.size = size
    }

    var body: some View {
        Text(short)
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(Color.textOn(hex: colorHex))
            .lineLimit(1)
            .padding(.horizontal, short.count > 1 ? size * 0.28 : 0)
            .frame(minWidth: size, minHeight: size)
            .background(Color.hexString(colorHex), in: Capsule())
    }
}

/// 남은 시간: 숫자는 크게, "분"은 작게. 곧 도착하면 눈에 띄는 색으로.
struct BoardWhen: View {
    let train: StationBoard.Train
    var size: CGFloat = 22

    var body: some View {
        if let number = train.number {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                if train.approx {
                    Text("약")
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)
                }
                Text("\(number)")
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("분")
                    .font(.system(size: size * 0.54, weight: .bold))
            }
            .lineLimit(1)
            .fixedSize()
        } else {
            Text(train.when)
                .font(.system(size: size * 0.8, weight: .bold))
                .foregroundStyle(Color.boardUrgent)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

extension StationBoard {
    /// 잠금화면 한 줄: "강남 역삼 3분 · 교대 곧 도착"
    var inlineText: String {
        if let message { return "\(station) \(message)" }
        return "\(station) \(summary)"
    }

    /// 두 방향 가운데 가장 먼저 오는 열차
    var soonest: StationBoard.Train? {
        sides.compactMap { $0.trains.first }.min { $0.minutes < $1.minutes }
    }

    /// 가장 먼저 오는 열차가 가는 쪽(다음 역 이름)
    var soonestToward: String? {
        sides.filter { !$0.trains.isEmpty }.min { ($0.trains.first?.minutes ?? 0) < ($1.trains.first?.minutes ?? 0) }?.toward
    }
}

#if os(iOS)

/// 위젯 바탕: 위쪽에 노선색이 살짝 비친다.
struct BoardBackground: View {
    let colorHex: String

    var body: some View {
        ZStack {
            Color(.systemBackground)
            LinearGradient(
                colors: [Color.hexString(colorHex).opacity(0.2), Color.hexString(colorHex).opacity(0.0)],
                startPoint: .top, endPoint: .center
            )
        }
    }
}

private func stamp(_ board: StationBoard, stale: Bool, short: Bool = false) -> some View {
    Text(stale ? (short ? "새로 고침" : "새로 고침 필요") : "\(KST.hm(board.updated)) 기준")
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(stale ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tertiary))
        .monospacedDigit()
        .lineLimit(1)
}

/// 한 방향을 한 줄 높이로: 노선색 막대 | "역삼 방면" / 3분 · 2정거장 전
private struct SideRow: View {
    let side: StationBoard.Side
    let colorHex: String
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Color.hexString(colorHex))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(side.toward) 방면")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let first = side.trains.first {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        BoardWhen(train: first, size: size)
                        Text(first.place.isEmpty ? first.destination : first.place)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                } else {
                    Text("열차 없음")
                        .font(.system(size: size * 0.74, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 한 방향을 칸으로: 첫 열차는 크게, 뒤 열차는 한 줄씩
private struct SideCard: View {
    let side: StationBoard.Side
    let colorHex: String
    var more = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(Color.hexString(colorHex)).frame(width: 6, height: 6)
                Text("\(side.toward) 방면")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let first = side.trains.first {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    BoardWhen(train: first, size: 25)
                    Text(first.destination)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if !first.place.isEmpty {
                    Text(first.place)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ForEach(Array(side.trains.dropFirst().prefix(more).enumerated()), id: \.offset) { _, train in
                    HStack(spacing: 4) {
                        Text(train.approx && train.number != nil ? "약 \(train.when)" : train.when)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(train.number == nil ? AnyShapeStyle(Color.boardUrgent) : AnyShapeStyle(.primary))
                        Text(train.destination)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 2)
                }
            } else {
                Text("열차 없음")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct BoardMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            Spacer(minLength: 5)
            if let message = board.message {
                BoardMessage(text: message)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { _, side in
                        SideRow(side: side, colorHex: board.colorHex)
                    }
                }
                .opacity(stale ? 0.35 : 1)
            }
            Spacer(minLength: 3)
            stamp(board, stale: stale)
        }
    }
}

/// 중간 위젯: 방향별 두 대씩
struct BoardMediumView<Accessory: View>: View {
    let board: StationBoard
    let stale: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                BoardLineTag(board: board, size: 22)
                Text(board.station)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(board.lineName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                stamp(board, stale: stale)
                accessory()
            }
            if let message = board.message {
                BoardMessage(text: message)
            } else {
                HStack(spacing: 8) {
                    ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { _, side in
                        SideCard(side: side, colorHex: board.colorHex)
                    }
                }
                .opacity(stale ? 0.35 : 1)
            }
        }
    }
}

/// 큰 위젯: 역 하나면 방향별 세 대씩, 여러 역이면 역마다 한 줄씩
struct BoardLargeView<Accessory: View>: View {
    let boards: [StationBoard]
    let stale: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        if boards.count == 1, let board = boards.first {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    BoardLineTag(board: board, size: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(board.station)
                            .font(.system(size: 21, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(board.lineName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    stamp(board, stale: stale)
                    accessory()
                }
                if let message = board.message {
                    BoardMessage(text: message)
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { _, side in
                            SideCard(side: side, colorHex: board.colorHex, more: 2)
                        }
                    }
                    .opacity(stale ? 0.35 : 1)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text("다음 열차")
                        .font(.system(size: 16, weight: .bold))
                    Spacer(minLength: 4)
                    if let first = boards.first { stamp(first, stale: stale) }
                    accessory()
                }
                .padding(.bottom, 8)
                ForEach(Array(boards.prefix(3).enumerated()), id: \.offset) { index, board in
                    if index > 0 {
                        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.vertical, 8)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            BoardLineTag(board: board, size: 20)
                            Text(board.station)
                                .font(.system(size: 16, weight: .bold))
                                .lineLimit(1)
                            Text(board.lineName)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let message = board.message {
                            Text(message)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(alignment: .top, spacing: 10) {
                                ForEach(Array(board.sides.prefix(2).enumerated()), id: \.offset) { _, side in
                                    SideRow(side: side, colorHex: board.colorHex, size: 19)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .opacity(stale ? 0.35 : 1)
                        }
                    }
                }
                Spacer(minLength: 0)
                if boards.count < 3 {
                    Text("위젯을 길게 눌러 역을 더 고를 수 있어요")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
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

/// 잠금화면(동그라미): 가장 먼저 오는 열차까지 남은 분
struct BoardCircleView: View {
    let board: StationBoard
    let stale: Bool

    var body: some View {
        VStack(spacing: -1) {
            Text(board.lineShort)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
            if stale || board.message != nil {
                Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .bold))
            } else if let train = board.soonest {
                if let number = train.number {
                    Text("\(number)").font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("분").font(.system(size: 9, weight: .semibold))
                } else {
                    Text("곧").font(.system(size: 19, weight: .bold))
                }
            } else {
                Text("–").font(.system(size: 19, weight: .bold))
            }
        }
    }
}

#endif
