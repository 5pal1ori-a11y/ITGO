import SwiftUI

/// 탑승 안내의 역 목록 화면. 지도 안내 화면에서 "지나갈 역"을 누르면 열린다.
/// 탑승 여부는 묻지 않는다. RideGuide가 열차 위치와 GPS로 알아챈다.
struct GuidanceListView: View {
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var router: WalkRouter
    @Environment(\.dismiss) private var dismiss
    @State private var confirmStop = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CircleButton(icon: "chevron.down", tint: Palette.sub, fill: .clear, label: "목록 닫기") { dismiss() }
                Spacer()
                Text("\(guide.origin) → \(guide.destination)")
                    .font(.pre(15, .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer()
                Button {
                    if guide.phase == .finished { guide.stop(); dismiss() } else { confirmStop = true }
                } label: {
                    Text(guide.phase == .finished ? "완료" : "종료")
                        .font(.pre(15, .medium))
                        .foregroundStyle(guide.phase == .finished ? Palette.accent : Palette.error)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            if let current = guide.current {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            // 역명판과 안내 방송 문구
                            let line = guide.phase == .waiting ? (guide.currentLeg?.line ?? current.line) : current.line
                            StationSign(line: line, name: current.name,
                                        before: guide.stops.indices.contains(guide.index - 1) ? guide.stops[guide.index - 1].name : nil,
                                        after: guide.next?.name)
                                .padding(.top, 8)
                            Text(announcement(current))
                                .font(.pre(15, .medium))
                                .foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)
                                .padding(.top, 14)
                            Text("\(guide.minutesLeft)분 남음 · \(KST.hm(guide.arrivalTime)) 도착 예정")
                                .font(.num(13, .regular))
                                .foregroundStyle(Palette.sub)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                            trackingNote
                                .frame(maxWidth: .infinity)
                                .padding(.top, 6)

                            // 노선별로 나눈 역 목록
                            ForEach(Array(guide.legs.enumerated()), id: \.offset) { k, leg in
                                legHeader(leg, number: k)
                                    .padding(.top, 22)
                                let from = k == 0 ? leg.firstStop : leg.firstStop + 1
                                ForEach(Array(max(from, 0)...max(leg.lastStop, from)), id: \.self) { id in
                                    if guide.stops.indices.contains(id) {
                                        let stop = guide.stops[id]
                                        Button {
                                            guide.setCurrent(stop.id)
                                        } label: {
                                            StopLine(
                                                stop: stop,
                                                mode: stop.id < guide.index ? .passed : (stop.id == guide.index ? .current : .ahead),
                                                first: id == from,
                                                last: id == leg.lastStop
                                            )
                                        }
                                        .buttonStyle(RowPressStyle())
                                        .id(stop.id)
                                    }
                                }
                            }

                            Text("역을 누르면 지금 위치를 그 역으로 바꿔요")
                                .font(.caption13)
                                .foregroundStyle(Palette.faint)
                                .padding(.top, 16)
                                .padding(.bottom, 36)
                        }
                        .padding(.horizontal, 20)
                    }
                    .onAppear { proxy.scrollTo(max(guide.index - 1, 0), anchor: .top) }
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
        .alert("안내를 종료할까요?", isPresented: $confirmStop) {
            Button("취소", role: .cancel) {}
            Button("종료", role: .destructive) { guide.stop(); dismiss() }
        }
    }

    /// 안내 방송처럼: "이번 역은 동작입니다"
    private func announcement(_ current: RideStop) -> String {
        switch guide.step {
        case .finished: return "\(guide.destination)에 도착했습니다"
        case .walking: return "\(current.name)역으로 걸어가고 있습니다"
        case .waiting: return "\(current.name)역에서 열차를 기다리고 있습니다"
        case .transfer: return "\(current.name)역에서 \(guide.currentLeg?.line.name ?? "")으로 갈아탑니다"
        case .riding, .alightSoon:
            if let next = guide.next { return "이번 역은 \(current.name), 다음 역은 \(next.name)입니다" }
            return "이번 역은 \(current.name)입니다"
        }
    }

    /// 노선 머리: 배지 · 노선 이름 · 방면 · 정거장 수
    private func legHeader(_ leg: RideLeg, number: Int) -> some View {
        let toward = guide.stops.indices.contains(leg.lastStop) ? guide.stops[leg.lastStop].name : ""
        return HStack(spacing: 8) {
            LineBadge(line: leg.line, size: 22)
            Text(leg.line.name)
                .font(.pre(15, .semibold))
                .foregroundStyle(Palette.ink)
            Text("\(toward) 방면 · \(max(leg.lastStop - leg.firstStop, 0))정거장")
                .font(.caption13)
                .foregroundStyle(Palette.sub)
            Spacer()
        }
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.line(leg.line.color)).frame(height: 2) }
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
            case .motion:
                icon = "waveform.path"
                text = "열차 정차를 감지해 역을 세고 있어요"
                tint = Palette.live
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
                    .font(.pre(16, mode == .current ? .bold : .regular))
                    .foregroundStyle(mode == .passed ? Palette.faint : Palette.ink)
                if let caption {
                    Text(caption)
                        .font(.caption13)
                        .foregroundStyle(mode == .passed ? Palette.faint : captionColor)
                }
            }
            Spacer()
            if stop.kind == .transfer, let next = stop.nextLine {
                LineBadge(line: next, size: 18)
            }
            if mode == .current {
                Text("이번 역")
                    .font(.pre(12, .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(Color.line(stop.line.color), in: RoundedRectangle(cornerRadius: Radius.tiny, style: .continuous))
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
// MARK: - 안내 단계(색이 아니라 글자·기호·진행률로 구분)

extension RideGuide {
    enum Step: Equatable {
        case walking, waiting, transfer, riding, alightSoon, finished
    }

    /// 지금 해야 할 일의 단계
    var step: Step {
        switch phase {
        case .finished, .idle: return .finished
        case .waiting:
            if walkMinutesLeft != nil { return .walking }
            return current?.kind == .transfer ? .transfer : .waiting
        case .riding:
            return stopsToTarget <= 1 ? .alightSoon : .riding
        }
    }

    var stepIcon: String {
        switch step {
        case .walking: return "figure.walk"
        case .waiting: return "clock"
        case .transfer: return "arrow.triangle.swap"
        case .riding: return "tram.fill"
        case .alightSoon: return "arrow.down.to.line"
        case .finished: return "flag.checkered"
        }
    }

    var stepTitle: String {
        switch step {
        case .walking: return "역으로 이동"
        case .waiting: return "열차 대기"
        case .transfer: return "환승"
        case .riding: return "이동 중"
        case .alightSoon: return target?.kind == .transfer ? "곧 환승" : "곧 하차"
        case .finished: return "도착"
        }
    }

    /// 지금 해야 할 행동 한 문장(탑승·하차·환승)
    var headline: String {
        let line = currentLeg?.line ?? current?.line
        switch step {
        case .walking: return "\(current?.name ?? "")역까지 걸어가세요"
        case .waiting: return "\(current?.name ?? "")에서 \(line?.name ?? "열차") 타세요"
        case .transfer: return "\(line?.name ?? "")으로 갈아타세요"
        case .riding:
            guard let target else { return "" }
            return target.kind == .transfer ? "\(target.name)에서 갈아타요" : "\(target.name)에서 내려요"
        case .alightSoon:
            guard let target else { return "" }
            return stopsToTarget == 0 ? "\(target.name)에서 내리세요" : "다음 역 \(target.name)에서 내리세요"
        case .finished: return "\(destination)에 도착했어요"
        }
    }

    /// 지나온 정거장 / 전체 정거장
    var stopProgressText: String {
        "\(min(index, max(stops.count - 1, 0)))/\(max(stops.count - 1, 0)) 정거장"
    }

    /// 아직 남은 환승 횟수
    var transfersLeft: Int {
        stops.filter { $0.id > index && $0.kind == .transfer }.count + (step == .transfer ? 1 : 0)
    }
}

/// 안내 중 진행 바: 홈 시트 맨 위와 다른 탭 화면 위에 같은 모양으로 붙는다.
/// 누르면 안내 화면으로 돌아가고, 오른쪽 ×는 확인을 거쳐 안내를 끝낸다.
struct GuideProgressBar: View {
    @EnvironmentObject private var guide: RideGuide
    var rounded = false
    let action: () -> Void
    @State private var confirmStop = false

    var body: some View {
        if guide.current != nil {
            HStack(spacing: 0) {
                Button(action: action) {
                    HStack(spacing: 12) {
                        Image(systemName: guide.stepIcon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.line((guide.currentLeg?.line ?? guide.current!.line).color),
                                        in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(guide.headline)
                                .font(.pre(15, .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text("\(guide.stepTitle) · \(guide.minutesLeft)분 남음 · \(KST.hm(guide.arrivalTime)) 도착")
                                .font(.pre(12.5, .regular))
                                .foregroundStyle(.white.opacity(0.7))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .padding(.leading, 14)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("안내 화면 열기, \(guide.headline)")

                Button {
                    confirmStop = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("안내 끝내기")
            }
            .frame(height: 58)
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: geo.size.width * min(max(guide.progress, 0), 1), height: 2)
                }
                .frame(height: 2)
            }
            .background(Palette.night)
            .clipShape(RoundedRectangle(cornerRadius: rounded ? Radius.medium : 0, style: .continuous))
            .alert("안내를 종료할까요?", isPresented: $confirmStop) {
                Button("취소", role: .cancel) {}
                Button("종료", role: .destructive) { guide.stop() }
            }
            .animation(.easeOut(duration: 0.2), value: guide.step)
        }
    }
}

/// 예전 이름 유지
struct GuidanceBar: View {
    let action: () -> Void
    var body: some View { GuideProgressBar(action: action) }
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
