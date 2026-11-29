import SwiftUI

// 화면들이 함께 쓰는 부품. 크기·간격·모서리는 Theme의 Font·Space·Radius를 따른다.
// 높이: 큰 버튼 52, 칩·작은 버튼 34, 동그란 버튼 40, 아이콘 칸 34, 배지 22 / 화면 좌우 여백 16

/// 목록 줄을 누를 때: 줄어들지 않고 바탕만 옅게 칠한다(iOS 목록처럼).
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Palette.raised : Color.clear)
    }
}

/// 누르면 살짝 줄어드는 버튼 모양.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 노선 번호 배지. 숫자 노선은 원, 이름 노선은 둥근 사각형.
struct LineBadge: View {
    let line: SubwayLine
    var size: CGFloat = 26

    var body: some View {
        let single = line.short.count == 1
        Text(line.short)
            .font(.pre(single ? size * 0.54 : size * 0.42, .bold))
            .foregroundStyle(Color.onColor(hex: line.color))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, single ? 0 : size * 0.26)
            .frame(minWidth: size, minHeight: size)
            .frame(height: size)
            .background(Color.line(line.color), in: Capsule())
    }
}

/// 열차 종류: 채운 상자 대신 종류색 글자와 왼쪽 짧은 막대(운행 정보판처럼)
struct KindBadge: View {
    let kind: RailKind
    var text: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(kind.color)
                .frame(width: 3, height: 13)
            Text(text ?? kind.rawValue)
                .font(.pre(13, .semibold))
                .foregroundStyle(kind.color)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// 깜박이는 점. 실시간 데이터에만 쓴다.
struct LiveDot: View {
    var color: Color = Palette.live
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .background(
                Circle()
                    .fill(color.opacity(0.3))
                    .frame(width: 13, height: 13)
                    .scaleEffect(pulse ? 1 : 0.4)
                    .opacity(pulse ? 0 : 1)
            )
            .onAppear {
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}

/// 데이터가 실제 수신값인지, 미리보기인지 알려 주는 표시(점과 글자만).
struct SourcePill: View {
    let source: DataSource
    var liveLabel = "실시간"

    var body: some View {
        HStack(spacing: 5) {
            switch source {
            case .live:
                LiveDot()
                Text(liveLabel)
            case .preview:
                Circle().fill(Palette.faint).frame(width: 6, height: 6)
                Text("미리보기")
            case .timetable:
                Image(systemName: "clock").font(.system(size: 10, weight: .medium))
                Text("시간표")
            case .failed:
                Circle().fill(Palette.error).frame(width: 6, height: 6)
                Text("연결 실패")
            }
        }
        .font(.caption13)
        .foregroundStyle(Palette.sub)
    }
}

/// 구역 제목. 오른쪽에 보조 글이나 버튼을 둘 수 있다.
struct SectionTitle: View {
    let title: String
    var trailing: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.section)
                .foregroundStyle(Palette.ink)
            Spacer()
            if let trailing {
                if let action {
                    Button(action: action) {
                        HStack(spacing: 2) {
                            Text(trailing)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                        }
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                    }
                    .buttonStyle(PressStyle())
                } else {
                    Text(trailing)
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
            }
        }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(Radius.large)
    }
}

extension View {
    /// 흰 카드: 얇은 테두리와 옅은 그림자
    func cardSurface(_ radius: CGFloat = Radius.large) -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// 지도 위에 뜨는 조작부: 흰 바탕에 얇은 테두리, 지도와 구분될 만큼만 옅은 그림자(블러 없음)
    func glassSurface(_ radius: CGFloat = Radius.medium) -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Palette.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.06), radius: 6, y: 1)
    }

    /// 설정처럼 묶어야 의미가 있는 목록에만 쓰는 흰 묶음(모서리 12, 테두리·그림자 없음)
    func groupSurface() -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
    }
}

/// 화면 머리 영역(밝은 바탕에 큰 제목). 예전 남색 머리를 대신한다.
struct BrandHeader<Content: View>: View {
    var bottomRadius: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.background.ignoresSafeArea(edges: .top))
    }
}

/// 화면 맨 위 큰 제목 줄.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.pre(30, .bold))
                .foregroundStyle(Palette.ink)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }
}

/// 동그란 아이콘 버튼.
struct CircleButton: View {
    let icon: String
    var tint: Color = Palette.ink
    var fill: Color = Palette.surface
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .accessibilityLabel(label)
    }
}

/// 화면에서 가장 중요한 동작 하나에만 쓰는 파란 버튼.
struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(.pre(16, .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

struct SecondaryButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .medium))
                }
                Text(title).font(.pre(16, .medium))
            }
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// 목록 줄 안의 작은 동작: 바탕 없이 글자만. prominent면 Primary 색.
struct PillButton: View {
    let title: String
    var icon: String? = nil
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.pre(15, .semibold))
                if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                }
            }
            .foregroundStyle(prominent ? Palette.accent : Palette.ink)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
    }
}

/// 고르는 항목: 바탕 없이 글자와 밑줄. 고르면 진한 글자에 짧은 밑줄.
struct Chip: View {
    let title: String
    var dot: Color? = nil
    let selected: Bool
    var selectedFill: Color = Palette.ink
    var selectedText: Color = Palette.background
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    if let dot {
                        Circle().fill(dot).frame(width: 6, height: 6)
                    }
                    Text(title)
                        .font(.pre(14.5, selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Palette.ink : Palette.sub)
                        .lineLimit(1)
                        .fixedSize()
                }
                Rectangle()
                    .fill(selected ? Palette.ink : Color.clear)
                    .frame(height: 2)
            }
            .padding(.top, 8)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

struct ProgressBar: View {
    let value: Double
    let tint: Color
    var track: Color = Palette.track
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.pre(15, .medium))
                .foregroundStyle(Palette.sub)
            Spacer()
            Text(value)
                .font(.pre(15, .semibold))
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
        }
        .padding(.vertical, 13)
    }
}

/// 시트 맨 위 제목과 닫기 버튼.
struct SheetHeader: View {
    let title: String
    var close: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .font(.titleM)
                .foregroundStyle(Palette.ink)
            Spacer()
            if let close {
                CircleButton(icon: "xmark", tint: Palette.sub, fill: Palette.raised, label: "닫기", action: close)
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 12)
    }
}


/// 하단 탭바: 흰 바탕에 얇은 위쪽 선, 선택한 탭만 Primary 색. 블러·테두리·그림자 없음.
struct AppTabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            item(.home, title: "홈", icon: "map")
            item(.transport, title: "교통수단", icon: "point.topleft.down.to.point.bottomright.curvepath")
            item(.settings, title: "설정", icon: "gearshape")
        }
        .padding(.top, 1)
        .background(Palette.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
        }
    }

    private func item(_ tab: AppTab, title: String, icon: String) -> some View {
        let on = selection == tab
        return Button {
            selection = tab
        } label: {
            VStack(spacing: 2) {
                Image(systemName: on ? icon + ".fill" : icon)
                    .font(.system(size: 20, weight: .regular))
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 30, height: 25)
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.pre(10.5, on ? .semibold : .regular))
            }
            .foregroundStyle(on ? Palette.accent : Palette.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 49)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 목록 한 줄: 왼쪽 아이콘, 제목·보조 글, 오른쪽 덧붙임. 묶음 안에서 구분선과 함께 쓴다.
struct ListRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// 목록 왼쪽 기호: 바탕 칸 없이 기호만(보조 회색). 뜻이 있을 때만 쓴다.
struct IconTile: View {
    let icon: String
    var tint: Color = Palette.sub

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 16, weight: .regular))
            .foregroundStyle(tint)
            .frame(width: 24, height: 24)
    }
}

/// 구역 머리: 구역 제목과 오른쪽 덧붙임(글 또는 버튼). 모든 화면의 목록 묶음 위에 쓴다.
struct GroupHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.section)
                .foregroundStyle(Palette.sub)
            Spacer(minLength: 8)
            trailing()
                .font(.caption13)
                .foregroundStyle(Palette.sub)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }
}

extension GroupHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

/// 묶음 안 구분선(왼쪽 들여쓰기)
struct RowDivider: View {
    var inset: CGFloat = 16

    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, inset)
    }
}


/// 승강장 전광판: 까만 판에 노란 LED 글씨로 다음 열차를 보여 준다(지하철역 모티브).
/// rows: (행선지, 위치 설명, 남은 시간 글자, 곧 도착인지)
struct DepartureBoard: View {
    let title: String
    var leading = true
    let rows: [(destination: String, place: String, when: String, soon: Bool)]
    var empty = "들어오는 열차가 없습니다"

    private let amber = Color(hex: "#FFB400")
    // 한글은 보통 글꼴(고정폭이면 글자 사이가 벌어져 보인다), 숫자만 자리 고정
    private let led = Font.system(size: 15, weight: .semibold).monospacedDigit()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                if leading { Image(systemName: "arrowtriangle.left.fill").font(.system(size: 7)) }
                Text(title)
                if !leading { Image(systemName: "arrowtriangle.right.fill").font(.system(size: 7)) }
                Spacer()
            }
            .font(.pre(12.5, .medium))
            .foregroundStyle(.white.opacity(0.65))

            if rows.isEmpty {
                Text(empty)
                    .font(led)
                    .foregroundStyle(amber.opacity(0.5))
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { k, row in
                HStack(spacing: 8) {
                    Text("\(k + 1)")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(.black)
                        .frame(width: 16, height: 16)
                        .background(amber.opacity(k == 0 ? 1 : 0.6), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    Text(row.destination)
                        .font(led)
                        .foregroundStyle(amber)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(row.place)
                        .font(.system(size: 12, weight: .regular).monospacedDigit())
                        .foregroundStyle(amber.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text(row.when)
                        .font(led)
                        .foregroundStyle(row.soon ? Color(hex: "#FF5A4E") : amber)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
                .opacity(k == 0 ? 1 : 0.85)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#111213"), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color(hex: "#2C2D30"), lineWidth: 2))
    }
}
