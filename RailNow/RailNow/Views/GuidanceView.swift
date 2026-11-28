import SwiftUI

/// 탑승 안내의 역 목록 화면. 지도 안내 화면에서 "지나갈 역"을 누르면 열린다.
/// 탑승 여부는 묻지 않는다. RideGuide가 열차 위치와 GPS로 알아챈다.
struct GuidanceListView: View {
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var router: WalkRouter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CircleButton(icon: "chevron.down", tint: Palette.sub, fill: .clear, label: "안내 화면 내리기") { dismiss() }
                Spacer()
                Text("\(guide.origin) → \(guide.destination)")
                    .font(.pre(15, .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer()
                Button {
                    guide.stop()
                    dismiss()
                } label: {
                    Text(guide.phase == .finished ? "완료" : "종료")
                        .font(.pre(15, .semibold))
                        .foregroundStyle(guide.phase == .finished ? Palette.accent : Palette.sub)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 4)

            if let current = guide.current {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            // 지도 화면에 지금 역·남은 시간이 이미 있으므로 여기서는 역 목록만 보여 준다.
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(current.name) · \(guide.statusLabel)")
                                    .font(.titleM)
                                    .foregroundStyle(Palette.ink)
                                Spacer()
                                Text("\(guide.minutesLeft)분 · \(KST.hm(guide.arrivalTime)) 도착")
                                    .font(.num(14, .regular))
                                    .foregroundStyle(Palette.sub)
                            }
                            trackingNote
                                .padding(.top, 6)
                            Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.top, 14)

                            VStack(spacing: 0) {
                                VStack(spacing: 0) {
                                    ForEach(guide.stops) { stop in
                                        Button {
                                            guide.setCurrent(stop.id)
                                        } label: {
                                            StopLine(
                                                stop: stop,
                                                mode: stop.id < guide.index ? .passed : (stop.id == guide.index ? .current : .ahead),
                                                first: stop.id == 0,
                                                last: stop.id == guide.stops.count - 1
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .id(stop.id)
                                    }
                                }
                            }
                            .padding(.top, 8)

                            Text("역을 누르면 지금 위치로 바뀌어요")
                                .font(.caption13)
                                .foregroundStyle(Palette.sub)
                                .lineSpacing(3)
                                .padding(.top, 16)
                                .padding(.horizontal, 4)
                                .padding(.bottom, 36)
                        }
                        .padding(.horizontal, 20)
                    }
                    .onChange(of: guide.index) { _, id in
                        withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(max(id - 1, 0), anchor: .center) }
                    }
                }
            } else {
                Spacer()
                Text("진행 중인 안내가 없어요")
                    .font(.pre(15))
                    .foregroundStyle(Palette.sub)
                Spacer()
            }
        }
        .background(Palette.surface.ignoresSafeArea())
    }

    /// 지금 위치를 무엇으로 알아냈는지.
    private var trackingNote: some View {
        let icon: String
        let text: String
        let tint: Color
        switch guide.phase {
        case .waiting:
            icon = "sparkles"
            text = guide.walkMinutesLeft != nil
                ? "역까지 걸어가세요. 열차에 타면 자동으로 안내가 이어져요"
                : "열차에 타면 자동으로 알아채요. 따로 누를 필요 없어요"
            tint = Palette.accent
        case .finished:
            icon = "checkmark.circle.fill"
            text = "안내가 끝났어요"
            tint = Palette.live
        default:
            switch guide.source {
            case .train:
                icon = "tram.fill"
                text = "\(guide.trainNumber.map { "\($0) 열차" } ?? "탄 열차")를 실시간으로 따라가고 있어요"
                tint = Palette.live
            case .gps:
                icon = "location.fill"
                text = "GPS로 위치를 확인했어요"
                tint = Palette.live
            case .manual:
                icon = "hand.tap.fill"
                text = "직접 고른 위치에서 이어 가요"
                tint = Palette.accent
            case .time:
                icon = "clock.fill"
                text = guide.locationDenied ? "위치 권한이 없어 시간으로 추정해요" : "신호가 약해 시간으로 추정하고 있어요"
                tint = Palette.star
            }
        }
        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(tint == Palette.star ? Palette.star : Palette.sub)
            Text(text)
                .font(.caption13)
                .foregroundStyle(Palette.sub)
        }
    }
}

private struct StopLine: View {
    enum Mode {
        case passed, current, ahead
    }

    let stop: RideStop
    let mode: Mode
    let first: Bool
    let last: Bool

    var body: some View {
        let tint = Color.line(stop.line.color)
        let after = Color.line((stop.nextLine ?? stop.line).color)
        HStack(spacing: 14) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(first ? Color.clear : tint.opacity(mode == .ahead ? 1 : 0.3)).frame(width: 4)
                    Rectangle().fill(last ? Color.clear : after.opacity(mode == .passed ? 0.3 : 1)).frame(width: 4)
                }
                if mode == .current {
                    Circle()
                        .fill(tint)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Palette.surface, lineWidth: 3))
                } else {
                    Circle()
                        .fill(Palette.surface)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(stop.kind == .pass ? tint.opacity(mode == .passed ? 0.3 : 1) : Palette.ink.opacity(mode == .passed ? 0.3 : 1), lineWidth: 2.5))
                }
            }
            .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(stop.name)
                    .font(.pre(16, mode == .current ? .semibold : .regular))
                    .foregroundStyle(mode == .passed ? Palette.faint : Palette.ink)
                if let caption {
                    Text(caption)
                        .font(.caption13)
                        .foregroundStyle(mode == .passed ? Palette.faint : captionColor)
                }
            }
            Spacer()
            if mode == .current {
                Text("지금")
                    .font(.caption13)
                    .foregroundStyle(Palette.accent)
            }
        }
        .frame(height: 48)
        .contentShape(Rectangle())
    }

    private var captionColor: Color {
        switch stop.kind {
        case .transfer: return Color.line(stop.nextLine?.color ?? stop.line.color)
        case .arrive: return Palette.accent
        default: return Palette.sub
        }
    }

    private var caption: String? {
        switch stop.kind {
        case .board: return "\(stop.line.name) 승차"
        case .transfer: return "\(stop.nextLine?.name ?? "") 환승"
        case .arrive: return "도착"
        case .pass: return nil
        }
    }
}

/// 안내 중일 때 화면 위에 붙는 작은 줄. 누르면 안내 화면이 다시 열린다.
struct GuidanceBar: View {
    @EnvironmentObject private var guide: RideGuide
    let action: () -> Void

    var body: some View {
        if let current = guide.current {
            Button(action: action) {
                HStack(spacing: 10) {
                    LineBadge(line: guide.currentLeg?.line ?? current.line, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(guide.statusLabel) · \(current.name)")
                            .font(.pre(14.5, .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(guide.target?.name ?? "")까지 \(guide.stopsToTarget)정거장 · \(guide.minutesLeft)분 남음")
                            .font(.pre(12.5, .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 16)
                .frame(height: 54)
                .background(Palette.night)
            }
            .buttonStyle(.plain)
        }
    }
}

/// 탭 화면마다 붙인다. 안내 중이면 화면 위쪽에 표시줄을 끼워 넣어 내용을 아래로 민다.
private struct GuidanceBarInset: ViewModifier {
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var store: TrainStore

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if guide.isActive && !store.showGuide {
                GuidanceBar { store.showGuide = true }
            }
        }
    }
}

extension View {
    func guidanceBar() -> some View {
        modifier(GuidanceBarInset())
    }
}
