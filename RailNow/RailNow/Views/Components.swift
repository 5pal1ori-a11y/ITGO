import SwiftUI

// 화면들이 함께 쓰는 부품. 크기·간격·모서리는 Theme의 Font·Space·Radius를 따른다.
// 높이: 큰 버튼 52, 칩·작은 버튼 34, 동그란 버튼 40, 아이콘 칸 34, 배지 22 / 화면 좌우 여백 16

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
            .background(Color(hex: line.color), in: Capsule())
    }
}

struct KindBadge: View {
    let kind: RailKind
    var text: String? = nil

    var body: some View {
        Text(text ?? kind.rawValue)
            .font(.pre(12, .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(kind.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// 깜박이는 점. 실시간 데이터에만 쓴다.
struct LiveDot: View {
    var color: Color = Palette.live
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .background(
                Circle()
                    .fill(color.opacity(0.35))
                    .frame(width: 16, height: 16)
                    .scaleEffect(pulse ? 1 : 0.4)
                    .opacity(pulse ? 0 : 1)
            )
            .onAppear {
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}

/// 데이터가 실제 수신값인지, 미리보기인지 알려 주는 표시.
struct SourcePill: View {
    let source: DataSource
    var liveLabel = "실시간"

    var body: some View {
        HStack(spacing: 6) {
            switch source {
            case .live:
                LiveDot()
                Text(liveLabel).foregroundStyle(Palette.live)
            case .preview:
                Circle().fill(Palette.faint).frame(width: 6, height: 6)
                Text("미리보기").foregroundStyle(Palette.sub)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.star)
                Text("연결 실패").foregroundStyle(Palette.sub)
            }
        }
        .font(.pre(12, .semibold))
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Palette.raised, in: Capsule())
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
            .shadow(color: Color.black.opacity(0.07), radius: 8, y: 2)
    }

    /// 목록 묶음: 흰 바탕, 모서리 20, 테두리·그림자 없음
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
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
                    Image(systemName: icon).font(.system(size: 16, weight: .bold))
                }
                Text(title).font(.pre(16, .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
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
                    Image(systemName: icon).font(.system(size: 15, weight: .bold))
                }
                Text(title).font(.pre(16, .semibold))
            }
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// 목록 줄 안의 작은 동작 버튼(예: 출발). prominent면 Primary로 채운다.
struct PillButton: View {
    let title: String
    var icon: String? = nil
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .bold))
                }
                Text(title).font(.pre(14, .bold))
            }
            .foregroundStyle(prominent ? .white : Palette.accent)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(prominent ? Palette.accent : Palette.accentSoft, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.94))
    }
}

/// 고르는 칩. 고르면 진하게 칠한다.
struct Chip: View {
    let title: String
    var dot: Color? = nil
    let selected: Bool
    var selectedFill: Color = Palette.ink
    var selectedText: Color = Palette.background
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 7, height: 7)
                }
                Text(title)
                    .font(.pre(14, selected ? .bold : .semibold))
                    .foregroundStyle(selected ? selectedText : Palette.sub)
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(selected ? selectedFill : Palette.surface, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Palette.hairline, lineWidth: 1))
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .buttonStyle(PressStyle(scale: 0.95))
        .sensoryFeedback(.selection, trigger: selected)
    }
}

struct ProgressBar: View {
    let value: Double
    let tint: Color
    var track: Color = Palette.raised
    var height: CGFloat = 6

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
            item(.home, title: "홈", icon: "house")
            item(.transport, title: "교통수단", icon: "tram")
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
                    .font(.system(size: 21, weight: on ? .semibold : .regular))
                    .frame(width: 30, height: 26)
                Text(title)
                    .font(.pre(10.5, on ? .bold : .medium))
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
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

/// 둥근 사각 아이콘 칸(목록 왼쪽)
struct IconTile: View {
    let icon: String
    var tint: Color = Palette.accent

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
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
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            trailing()
                .font(.caption13)
                .foregroundStyle(Palette.sub)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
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
    var inset: CGFloat = 62

    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, inset)
    }
}
