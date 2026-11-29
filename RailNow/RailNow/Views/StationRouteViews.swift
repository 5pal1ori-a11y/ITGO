import SwiftUI

// MARK: - 역 안내

/// 역 안내: 위쪽에 이 역을 지나는 노선 탭, 역명판, 방향별 도착 정보를 양옆 두 칸으로, 앞뒤 열차 그림.
struct StationSheet: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    let line: SubwayLine
    let segment: Int
    let index: Int
    /// (역 이름, 출발역으로 쓸지)
    let onRoute: (String, Bool) -> Void
    @State private var pickedLineID: String?
    /// 이전·다음 역을 눌러 옮겨 간 역(없으면 처음 연 역)
    @State private var movedName: String?

    private var name: String { movedName ?? line.segments[segment][index] }

    /// 고른 노선 위의 이 역. 처음에는 연 노선.
    private var spot: StationSpot {
        if let id = pickedLineID, id != line.id, let other = store.spot(lineID: id, name: name) { return other }
        if movedName != nil, let here = store.spot(lineID: line.id, name: name) { return here }
        return StationSpot(line: line, segment: segment, index: index)
    }

    /// 옆 역으로 옮긴다. 그 역에 다른 노선이 없으면 노선 탭도 처음 노선으로 돌린다.
    private func move(to other: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            let current = spot.line.id
            movedName = other
            pickedLineID = current == line.id ? nil : (store.spot(lineID: current, name: other) != nil ? current : nil)
        }
    }

    var body: some View {
        let spot = spot
        let current = spot.line
        let lines = ((RouteFinder.shared.stationLines[name] ?? []).contains { $0.id == line.id } ? [line] : [])
            + (RouteFinder.shared.stationLines[name] ?? []).filter { $0.id != line.id }
        let source = store.subwaySource[current.id] ?? .preview
        let favorite = settings.isFavorite(lineID: current.id, name: name)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // ① 역 이름(가장 크게)과 즐겨찾기
                HStack(alignment: .center, spacing: 8) {
                    Text(name)
                        .font(.pre(28, .bold))
                        .kerning(-0.5)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.opacity)
                    Spacer(minLength: 8)
                    Button {
                        settings.toggleStation(lineID: current.id, name: name)
                    } label: {
                        Image(systemName: favorite ? "star.fill" : "star")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(favorite ? Palette.star : Palette.sub)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.9))
                    .sensoryFeedback(.success, trigger: favorite)
                    .accessibilityLabel(favorite ? "즐겨찾기 해제" : "즐겨찾기 추가")
                }
                .padding(.top, 14)
                .padding(.trailing, -10)

                // ② 이 역을 지나는 노선(고르면 그 노선의 도착 정보)
                if lines.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(lines) { item in
                                lineTab(item, on: item.id == current.id)
                            }
                        }
                    }
                } else {
                    lineTab(current, on: true)
                }

                // ③ 앞뒤 역: 누르면 그 역으로 옮겨 간다
                StationSign(line: current, name: name, before: spot.upNext, after: spot.downNext,
                            onBefore: { if let n = spot.upNext { move(to: n) } },
                            onAfter: { if let n = spot.downNext { move(to: n) } },
                            showName: false)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                Rectangle().fill(Palette.hairline).frame(height: 0.5)
                // ④ 방면별 도착: 왼쪽 방면은 왼쪽, 오른쪽 방면은 오른쪽에. 남은 시간이 가장 크다.
                HStack(alignment: .top, spacing: 0) {
                    if let up = spot.upNext {
                        ArrivalColumn(title: up, leading: true, arrivals: store.arrivals(at: spot, towardStart: true, limit: 2))
                    }
                    if spot.upNext != nil, spot.downNext != nil {
                        Rectangle().fill(Palette.hairline).frame(width: 0.5).padding(.vertical, 14)
                    }
                    if let down = spot.downNext {
                        ArrivalColumn(title: down, leading: spot.upNext == nil, arrivals: store.arrivals(at: spot, towardStart: false, limit: 2),
                                      chevronRight: true)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                Rectangle().fill(Palette.hairline).frame(height: 0.5)
                // 편의 정보: 이 역에서 내릴 때 빠른하차(방향별)
                if current.live != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        if let up = spot.upNext, let down = spot.downNext {
                            exitRow(from: down, toward: up, line: current)
                            exitRow(from: up, toward: down, line: current)
                        }
                    }
                    .padding(.vertical, 8)
                }
                StationStrip(spot: spot, trains: store.placed(current).filter { $0.segment == spot.segment })
                    .padding(.top, 12)

                HStack(spacing: 10) {
                    SecondaryButton(title: "출발", icon: "circle.circle") { onRoute(name, true) }
                    PrimaryButton(title: "도착", icon: "flag.fill") { onRoute(name, false) }
                }
                .padding(.top, 16)

                HStack(spacing: 6) {
                    SourcePill(source: source)
                    Text("· 도착 시간은 예상값이에요")
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                }
                .padding(.top, 14)
                .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
        .background(Palette.surface.ignoresSafeArea())
        .task(id: current.id) {
            while !Task.isCancelled {
                await store.refreshSubway(current, minInterval: 15)
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    private func boardRows(_ arrivals: [Arrival]) -> [(destination: String, place: String, when: String, soon: Bool)] {
        arrivals.map { a in
            (a.destinationText + (a.train.express ? " 급행" : "") + (a.train.lastCar ? " 막차" : ""),
             a.whereText, a.whenText, a.minutes <= 1)
        }
    }

    /// "역삼 방면 하차 · 빠른하차 3-2" 한 줄(정보가 있을 때만 보임)
    private func exitRow(from previous: String, toward: String, line: SubwayLine) -> some View {
        FastExitLine(station: name, line: line, previous: previous, title: "\(toward) 방면 하차")
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 노선 탭: 배지와 이름, 고르면 진한 글자와 밑줄
    private func lineTab(_ item: SubwayLine, on: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { pickedLineID = item.id }
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    LineBadge(line: item, size: 20)
                    Text(item.name)
                        .font(.pre(14.5, on ? .semibold : .regular))
                        .foregroundStyle(on ? Palette.ink : Palette.sub)
                        .lineLimit(1)
                }
                Rectangle().fill(on ? Palette.ink : Color.clear).frame(height: 2)
            }
            .padding(.top, 8)
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
    }
}

/// 한 방향의 도착 정보 한 칸: 남은 시간을 가장 크게, 그 아래 열차 위치와 행선지, 맨 아래 다음 열차.
private struct ArrivalColumn: View {
    let title: String
    /// 왼쪽 칸이면 true(오른쪽 칸은 가운데 선에서 띄운다)
    let leading: Bool
    let arrivals: [Arrival]
    var chevronRight = false

    private func extra(_ a: Arrival) -> String {
        a.destinationText + (a.train.express ? " · 급행" : "") + (a.train.lastCar ? " · 막차" : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if !chevronRight { Image(systemName: "chevron.left").font(.system(size: 10, weight: .medium)) }
                Text("\(title) 방면")
                    .font(.pre(13, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if chevronRight { Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)) }
            }
            .foregroundStyle(Palette.sub)

            if let first = arrivals.first {
                Text(first.whenText)
                    .font(.num(28, .semibold))
                    .kerning(-0.6)
                    .foregroundStyle(first.minutes <= 1 ? Palette.accent : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                    .padding(.top, 6)
                Text(first.whereText)
                    .font(.pre(13.5, .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .padding(.top, 1)
                Text(extra(first))
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 1)
                Group {
                    if arrivals.count > 1 {
                        HStack(spacing: 5) {
                            Text("다음").foregroundStyle(Palette.faint)
                            Text(arrivals[1].whenText)
                                .foregroundStyle(Palette.ink)
                                .monospacedDigit()
                            Text(arrivals[1].destinationText)
                                .foregroundStyle(Palette.sub)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .font(.pre(13, .medium))
                    } else {
                        Text("다음 열차 정보가 없어요")
                            .font(.caption13)
                            .foregroundStyle(Palette.faint)
                    }
                }
                .padding(.top, 10)
            } else {
                Text("열차 없음")
                    .font(.pre(19, .semibold))
                    .foregroundStyle(Palette.faint)
                    .padding(.top, 10)
                Text("지금 들어오는 열차가 없어요")
                    .font(.caption13)
                    .foregroundStyle(Palette.faint)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 14)
        .padding(.leading, leading ? 0 : 16)
        .padding(.trailing, leading ? 16 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 지금 역과 앞뒤 역: ‹ 이전 역 · 이번 역 · 다음 역 › 을 글자로만 쓰고, 그 아래 가는 노선과 역 표식을 둔다.
/// compact는 안내 화면의 짙은 머리 안에 넣는 작은 크기(노선은 생략. 바로 아래 진행 막대가 그 역할을 한다).
struct StationSign: View {
    let line: SubwayLine
    let name: String
    let before: String?
    let after: String?
    var onBefore: (() -> Void)? = nil
    var onAfter: (() -> Void)? = nil
    var compact = false
    /// false면 역 이름 없이 "‹ 이전 역 ──○── 다음 역 ›" 한 줄로만 그린다(역 이름이 위에 따로 있을 때).
    var showName = true

    var body: some View {
        let tint = compact ? Color.lineOnDark(line.color) : Color.line(line.color)
        if !showName {
            HStack(spacing: 10) {
                side(before, leading: true, action: onBefore).fixedSize()
                ZStack {
                    Capsule().fill(tint).frame(height: 3)
                    Circle()
                        .fill(Palette.surface)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(tint, lineWidth: 3))
                }
                .frame(maxWidth: .infinity)
                side(after, leading: false, action: onAfter).fixedSize()
            }
            .accessibilityElement(children: .contain)
        } else {
            full(tint)
        }
    }

    private func full(_ tint: Color) -> some View {
        VStack(spacing: compact ? 0 : 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                side(before, leading: true, action: onBefore)
                Text(name)
                    .font(.pre(compact ? 18 : 26, .bold))
                    .kerning(-0.4)
                    .foregroundStyle(compact ? Color.white : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.opacity)
                    .layoutPriority(1)
                side(after, leading: false, action: onAfter)
            }
            if !compact {
                ZStack {
                    Capsule().fill(tint).frame(height: 3)
                    Circle()
                        .fill(Palette.surface)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(tint, lineWidth: 3))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func side(_ station: String?, leading: Bool, action: (() -> Void)?) -> some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 3) {
                if leading, station != nil { Image(systemName: "chevron.left").font(.system(size: compact ? 9 : 10, weight: .medium)) }
                Text(station ?? "")
                    .font(.pre(compact ? 13.5 : 14.5, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !leading, station != nil { Image(systemName: "chevron.right").font(.system(size: compact ? 9 : 10, weight: .medium)) }
            }
            .foregroundStyle(compact ? Color.white.opacity(0.7) : Palette.sub)
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
            .frame(minHeight: compact ? 28 : 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(station == nil || action == nil)
        .accessibilityLabel(station.map { "\($0)역" } ?? "")
    }
}

// MARK: - 경로 부품

/// 출발이 "내 위치"일 때 쓰는 표시
enum RouteSheet {
    static let here = "내 위치"
}

struct StationListRow: View {
    let name: String

    var body: some View {
        HStack(spacing: 4) {
            Text(name)
                .font(.pre(16, .regular))
                .foregroundStyle(Palette.ink)
            Spacer()
            ForEach(RouteFinder.shared.stationLines[name] ?? []) { line in
                LineBadge(line: line, size: 20)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 50)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, 20)
        }
    }
}

struct LegView: View {
    let leg: RouteLeg
    let depart: Date
    let arrive: Date
    @State private var expanded = false

    var body: some View {
        let tint = Color.line(leg.line.color)
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                LineBadge(line: leg.line, size: 28)
                Rectangle().fill(tint).frame(width: 5)
                Circle()
                    .fill(Palette.surface)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().stroke(tint, lineWidth: 4))
            }
            .frame(width: 40)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(leg.from)
                        .font(.pre(18, .semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(depart))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                .frame(height: 28)
                Text("\(leg.line.name) · \(leg.heading)")
                    .font(.pre(13.5, .medium))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 2)

                Button {
                    withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(leg.hops)개 역, \(leg.minutes)분 타요")
                            .font(.pre(13, .semibold))
                        if leg.hops > 1 {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .medium))
                        }
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(tint.opacity(0.12), in: Capsule())
                }
                .buttonStyle(PressStyle(scale: 0.95))
                .disabled(leg.hops <= 1)
                .padding(.top, 10)

                if expanded {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(leg.stations.dropFirst().dropLast()), id: \.self) { name in
                            Text(name)
                                .font(.pre(14))
                                .foregroundStyle(Palette.sub)
                        }
                    }
                    .padding(.top, 10)
                }

                HStack {
                    Text(leg.to)
                        .font(.pre(18, .semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(arrive))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                .padding(.top, 16)
            }
        }
    }
}

/// 경로 맨 앞: 지금 있는 곳에서 타는 역까지 걷는 길.
struct WalkRow: View {
    let name: String
    let minutes: Int
    let distance: String
    let start: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Palette.accent, in: Circle())
                ForEach(0..<5, id: \.self) { _ in
                    Circle().fill(Palette.accent.opacity(0.5)).frame(width: 4, height: 4)
                }
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("지금 계신 곳")
                        .font(.pre(18, .semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(start))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                Text("\(name)역까지 \(minutes)분 걸어가요 · \(distance)")
                    .font(.pre(14, .semibold))
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.bottom, 12)
    }
}

/// 출발역 고르기 맨 위: 지금 위치에서 출발.
struct HereRow: View {
    let near: NearStation?
    let denied: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "location.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(denied ? Palette.faint : Palette.accent, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("지금 계신 곳에서 출발")
                    .font(.pre(16, .semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: 66)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 60)
        }
    }

    private var detail: String {
        if denied { return "설정에서 위치 사용을 허용하면 쓸 수 있어요" }
        guard let near else { return "위치를 찾고 있어요" }
        return "가장 가까운 \(near.name)역까지 걸어서 약 \(near.walkMinutes)분"
    }
}

/// 이 역 앞뒤 두 정거장 사이를 달리는 열차. 위 줄은 왼쪽(목록 앞쪽)으로, 아래 줄은 오른쪽으로 간다.
struct StationStrip: View {
    let spot: StationSpot
    let trains: [PlacedTrain]

    private var loopMain: Bool { spot.line.loop && spot.segment == 0 }
    private var count: Int { spot.stations.count }

    private func name(_ k: Int) -> String? {
        let j = spot.index + k
        if loopMain { return spot.stations[((j % count) + count) % count] }
        return (0..<count).contains(j) ? spot.stations[j] : nil
    }

    /// 이 역 기준 상대 위치(정거장). 순환선은 가까운 쪽으로 감는다.
    private func offset(_ p: PlacedTrain) -> Double {
        var r = p.row - Double(spot.index)
        if loopMain {
            let n = Double(count)
            if r > n / 2 { r -= n } else if r < -n / 2 { r += n }
        }
        return r
    }

    var body: some View {
        let tint = Color.line(spot.line.color)
        let visible = trains.filter { abs(offset($0)) <= 2.45 }
        let ks = Array(-2...2).filter { name($0) != nil }

        Group {
            VStack(alignment: .leading, spacing: 10) {
                Text("앞뒤 열차")
                    .font(.section)
                    .foregroundStyle(Palette.sub)
                GeometryReader { geo in
                    let w = geo.size.width
                    let step = (w - 56) / 4
                    let x: (Double) -> CGFloat = { k in 28 + CGFloat(k + 2) * step }
                    ZStack(alignment: .topLeading) {
                        if let first = ks.first, let last = ks.last {
                            Rectangle()
                                .fill(tint)
                                .frame(width: x(Double(last)) - x(Double(first)), height: 3)
                                .position(x: (x(Double(first)) + x(Double(last))) / 2, y: 80)
                        }
                        ForEach(ks, id: \.self) { k in
                            let center = k == 0
                            Circle()
                                .fill(center ? tint : Palette.surface)
                                .frame(width: center ? 13 : 9, height: center ? 13 : 9)
                                .overlay(Circle().stroke(center ? Palette.surface : tint, lineWidth: 2.5))
                                .position(x: x(Double(k)), y: 80)
                            Text(name(k) ?? "")
                                .font(.pre(center ? 13.5 : 12.5, center ? .semibold : .regular))
                                .foregroundStyle(center ? Palette.ink : Palette.sub)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(width: step + 6)
                                .position(x: x(Double(k)), y: 102)
                        }
                        ForEach(visible) { p in
                            TrainMarker(placed: p, hex: spot.line.color, above: p.towardStart)
                                .position(x: x(offset(p)), y: p.towardStart ? 36 : 146)
                                .animation(.easeInOut(duration: 0.6), value: p.row)
                        }
                        if visible.isEmpty {
                            Text("지금은 열차가 없어요")
                                .font(.pre(13))
                                .foregroundStyle(Palette.faint)
                                .frame(width: w)
                                .position(x: w / 2, y: 140)
                        }
                    }
                }
                .frame(height: 180)
                HStack {
                    Label(spot.upNext.map { "\($0) 쪽" } ?? "", systemImage: "arrow.left")
                    Spacer()
                    Label(spot.downNext.map { "\($0) 쪽" } ?? "", systemImage: "arrow.right")
                        .labelStyle(TrailingIconLabel())
                }
                .font(.pre(12, .semibold))
                .foregroundStyle(Palette.faint)
            }
        }
    }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

/// 열차 표시: 행선지 이름표와 열차 아이콘. 위 줄은 이름표가 위, 아래 줄은 아래에 온다.
private struct TrainMarker: View {
    let placed: PlacedTrain
    let hex: String
    let above: Bool

    var body: some View {
        let tint = Color.line(hex)
        let dest = SubwayLine.normalize(placed.train.destination)
        let label = dest.hasSuffix("순환") ? String(dest.prefix(2)) : (dest.isEmpty ? "열차" : dest)
        let tag = VStack(spacing: 0) {
            Text(label)
                .font(.pre(11, .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            if !placed.train.estimated && !placed.train.number.isEmpty {
                Text(placed.train.number)
                    .font(.pre(9.5, .semibold))
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
            } else if placed.train.express {
                Text("급행").font(.pre(9.5, .semibold)).foregroundStyle(tint)
            }
        }
        .padding(.horizontal, 2)
        .fixedSize()

        let icon = HStack(spacing: 2) {
            if placed.towardStart {
                Image(systemName: "arrowtriangle.left.fill").font(.system(size: 7))
            }
            Image(systemName: "tram.fill").font(.system(size: 14, weight: .medium))
            if !placed.towardStart {
                Image(systemName: "arrowtriangle.right.fill").font(.system(size: 7))
            }
        }
        .foregroundStyle(tint)

        VStack(spacing: 3) {
            if above {
                tag
                icon
            } else {
                icon
                tag
            }
        }
        .opacity(placed.train.estimated ? 0.85 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label)행 열차, \(placed.train.statusText)")
    }
}
