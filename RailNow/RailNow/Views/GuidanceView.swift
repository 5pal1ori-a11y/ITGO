import SwiftUI

/// 탑승 안내 화면. 지금 역을 크게 보여 주고, 내릴 역까지 남은 정거장과 지나갈 역을 늘어놓는다.
/// 탑승 여부는 묻지 않는다. RideGuide가 열차 위치와 GPS로 알아챈다.
struct GuidanceView: View {
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var router: WalkRouter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CircleButton(icon: "chevron.down", tint: Palette.sub, fill: Palette.surface, label: "안내 화면 내리기") { dismiss() }
                Spacer()
                Text("\(guide.origin) → \(guide.destination)")
                    .font(.pre(15, .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer()
                Button {
                    guide.stop()
                    dismiss()
                } label: {
                    Text(guide.phase == .finished ? "완료" : "종료")
                        .font(.pre(15, .bold))
                        .foregroundStyle(guide.phase == .finished ? Palette.accent : Palette.sub)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            if let current = guide.current {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            hero(current)
                            stats
                                .padding(.top, 12)
                            trackingNote
                                .padding(.top, 14)
                                .padding(.horizontal, 4)

                            Card(padding: 18) {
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
                            .padding(.top, 20)

                            Text("타고 있는 역이 실제와 다르면 위 목록에서 지금 있는 역을 눌러 주세요. 거기서부터 다시 안내해요. 위치는 이 기기 안에서 가까운 역을 찾는 데만 쓰고 저장하거나 밖으로 보내지 않아요.")
                                .font(.pre(12.5))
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
        .background(Palette.background.ignoresSafeArea())
    }

    /// 노선색 판 위에 지금 역 이름을 크게 쓴다. 기다리는 중이면 탈 노선 색을 쓴다.
    private func hero(_ current: RideStop) -> some View {
        let line = guide.phase == .waiting ? (guide.currentLeg?.line ?? current.line) : current.line
        let tint = Color(hex: line.color)
        let ink = Color.onColor(hex: line.color)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(line.name)
                    .font(.pre(13, .bold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(ink, in: Capsule())
                if guide.phase == .riding || guide.phase == .waiting {
                    LiveDot(color: ink)
                }
                Text(guide.statusLabel)
                    .font(.pre(14.5, .semibold))
                    .foregroundStyle(ink.opacity(0.85))
                Spacer()
            }
            Text(current.name)
                .font(.pre(46, .bold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, 14)

            heroDetail(current, ink: ink)
                .font(.pre(16.5, .semibold))
                .foregroundStyle(ink)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 8) {
                ProgressBar(value: guide.progress, tint: ink, track: ink.opacity(0.22), height: 5)
                HStack {
                    Text(guide.origin)
                    Spacer()
                    Text(guide.phase == .finished ? "도착 완료" : "\(KST.hm(guide.arrivalTime)) \(guide.destination) 도착")
                        .monospacedDigit()
                }
                .font(.pre(12.5, .semibold))
                .foregroundStyle(ink.opacity(0.75))
            }
            .padding(.top, 22)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [tint, tint.opacity(0.82)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .animation(.easeInOut(duration: 0.3), value: guide.index)
    }

    @ViewBuilder
    private func heroDetail(_ current: RideStop, ink: Color) -> some View {
        if guide.phase == .finished {
            Text("목적지에 도착했어요")
        } else if guide.phase == .waiting, let walk = guide.walkMinutesLeft {
            Text("\(current.name)역까지 걸어서 약 \(router.walk(to: current.name)?.minutes ?? walk)분 남았어요")
        } else if guide.phase == .waiting {
            if let incoming = guide.incoming {
                let when = incoming.stops < 0.15 ? "지금 들어와 있어요" : (incoming.minutes <= 1 ? "곧 들어와요" : "약 \(incoming.minutes)분 뒤 도착")
                Text("\(incoming.destination.isEmpty ? "다음 열차" : incoming.destination) · \(when)")
            } else {
                Text("들어오는 열차를 찾고 있어요")
            }
        } else if let next = guide.next {
            HStack(spacing: 6) {
                Text("다음 역")
                    .foregroundStyle(ink.opacity(0.75))
                Text(next.name)
                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(ink.opacity(0.75))
            }
        }
    }

    private var stats: some View {
        let target = guide.target
        let word = target?.kind == .transfer ? "환승" : "도착"
        return HStack(spacing: 10) {
            tile(
                label: "\(target?.name ?? "")에서 \(word == "환승" ? "갈아타기" : "내리기")까지",
                value: "\(guide.stopsToTarget)",
                unit: "정거장"
            )
            tile(
                label: "도착까지 남은 시간",
                value: "\(guide.minutesLeft)",
                unit: "분"
            )
        }
    }

    private func tile(label: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.pre(13, .semibold))
                .foregroundStyle(Palette.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.pre(32, .bold))
                    .foregroundStyle(Palette.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.pre(15, .bold))
                    .foregroundStyle(Palette.sub)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(.pre(14, .semibold))
                .foregroundStyle(Palette.ink)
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
        let tint = Color(hex: stop.line.color)
        let after = Color(hex: (stop.nextLine ?? stop.line).color)
        HStack(spacing: 14) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(first ? Color.clear : tint.opacity(mode == .ahead ? 1 : 0.3)).frame(width: 5)
                    Rectangle().fill(last ? Color.clear : after.opacity(mode == .passed ? 0.3 : 1)).frame(width: 5)
                }
                if mode == .current {
                    Circle()
                        .fill(tint)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Palette.surface, lineWidth: 3.5))
                        .shadow(color: tint.opacity(0.5), radius: 6)
                } else {
                    Circle()
                        .fill(Palette.surface)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(tint.opacity(mode == .passed ? 0.3 : 1), lineWidth: 3))
                }
            }
            .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(stop.name)
                    .font(.pre(mode == .current ? 18 : 16, mode == .current ? .bold : .medium))
                    .foregroundStyle(mode == .passed ? Palette.faint : Palette.ink)
                if let caption {
                    Text(caption)
                        .font(.pre(12.5, .bold))
                        .foregroundStyle(mode == .passed ? Palette.faint : captionColor)
                }
            }
            Spacer()
            if mode == .current {
                Text("지금")
                    .font(.pre(12, .bold))
                    .foregroundStyle(Color.onColor(hex: stop.line.color))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(tint, in: Capsule())
            }
        }
        .frame(height: 52)
        .contentShape(Rectangle())
    }

    private var captionColor: Color {
        switch stop.kind {
        case .transfer: return Color(hex: stop.nextLine?.color ?? stop.line.color)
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
                            .font(.pre(14.5, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(guide.target?.name ?? "")까지 \(guide.stopsToTarget)정거장 · \(guide.minutesLeft)분 남음")
                            .font(.pre(12.5, .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 14)
                .frame(height: 56)
                .background(Palette.night, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
            .buttonStyle(PressStyle(scale: 0.98))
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
