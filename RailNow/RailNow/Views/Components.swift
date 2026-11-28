import SwiftUI

// 화면들이 함께 쓰는 부품. 크기와 간격은 여기서 정한 값을 따른다.
// 제목 30·24·20, 본문 16·15, 보조 13·12 / 카드 모서리 22, 버튼 16 / 화면 좌우 여백 20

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
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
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
        .font(.pre(12.5, .semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Palette.surface, in: Capsule())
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
                .font(.pre(20, .bold))
                .foregroundStyle(Palette.ink)
            Spacer()
            if let trailing {
                if let action {
                    Button(action: action) {
                        HStack(spacing: 2) {
                            Text(trailing)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                        }
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                    }
                    .buttonStyle(PressStyle())
                } else {
                    Text(trailing)
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
            }
        }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
    }
}

extension View {
    /// 흰 카드: 얇은 테두리와 옅은 그림자
    func cardSurface(_ radius: CGFloat = 22) -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Palette.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 14, y: 6)
    }

    /// 지도 위에 뜨는 조작부: iOS 26은 유리 재질, 그 전에는 반투명 재질
    @ViewBuilder
    func glassSurface(_ radius: CGFloat = 20) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.12), radius: 14, y: 5)
        }
    }
}

/// 남색 머리 영역. 위로는 상태 표시줄 뒤까지 칠하고 아래 모서리를 둥글린다.
struct BrandHeader<Content: View>: View {
    var bottomRadius: CGFloat = 28
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Palette.navyGradient
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: bottomRadius, bottomTrailingRadius: bottomRadius, style: .continuous))
                    .ignoresSafeArea(edges: .top)
            )
            .environment(\.colorScheme, .dark)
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
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(fill, in: Circle())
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
                Text(title).font(.pre(17, .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Palette.brandGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Palette.brandStart.opacity(0.35), radius: 12, y: 6)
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
            .frame(height: 56)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// 고르는 칩. 고르면 진하게 칠한다.
struct Chip: View {
    let title: String
    var dot: Color? = nil
    let selected: Bool
    var selectedFill: Color = Palette.navy
    var selectedText: Color = .white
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
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(selected ? selectedFill : Palette.surface, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Palette.hairline, lineWidth: 1))
        }
        .buttonStyle(PressStyle(scale: 0.95))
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
                .font(.pre(24, .bold))
                .foregroundStyle(Palette.ink)
            Spacer()
            if let close {
                CircleButton(icon: "xmark", tint: Palette.sub, fill: Palette.raised, label: "닫기", action: close)
            }
        }
        .padding(.top, 24)
        .padding(.bottom, 16)
    }
}
