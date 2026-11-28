import SwiftUI

// MARK: - 역 안내

struct StationSheet: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    let line: SubwayLine
    let segment: Int
    let index: Int
    /// (역 이름, 출발역으로 쓸지)
    let onRoute: (String, Bool) -> Void

    var body: some View {
        let spot = StationSpot(line: line, segment: segment, index: index)
        let others = (RouteFinder.shared.stationLines[spot.name] ?? []).filter { $0.id != line.id }
        let source = store.subwaySource[line.id] ?? .preview
        let favorite = settings.isFavorite(lineID: line.id, name: spot.name)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    LineBadge(line: line, size: 26)
                    ForEach(others) { other in
                        LineBadge(line: other, size: 26)
                    }
                    Spacer()
                    SourcePill(source: source)
                    CircleButton(
                        icon: favorite ? "star.fill" : "star",
                        tint: favorite ? Palette.star : Palette.sub,
                        fill: Palette.surface,
                        label: favorite ? "즐겨찾기 해제" : "즐겨찾기 추가"
                    ) {
                        settings.toggleStation(lineID: line.id, name: spot.name)
                    }
                }
                .padding(.top, 26)

                StationSign(line: line, name: spot.name, before: spot.upNext, after: spot.downNext)
                    .padding(.top, 20)
                    .padding(.bottom, 18)

                StationStrip(spot: spot, trains: store.placed(line).filter { $0.segment == segment })
                    .padding(.bottom, 12)

                VStack(spacing: 12) {
                    if let up = spot.upNext {
                        DirectionCard(title: "\(up) 쪽으로 가는 열차", icon: "arrow.left", arrivals: store.arrivals(at: spot, towardStart: true))
                    }
                    if let down = spot.downNext {
                        DirectionCard(title: "\(down) 쪽으로 가는 열차", icon: "arrow.right", arrivals: store.arrivals(at: spot, towardStart: false))
                    }
                }

                HStack(spacing: 10) {
                    SecondaryButton(title: "이 역에서 타기") { onRoute(spot.name, true) }
                    PrimaryButton(title: "이 역까지 가기") { onRoute(spot.name, false) }
                }
                .padding(.top, 20)

                Text(source.isLive
                     ? "남은 시간은 열차 위치에 역 사이 평균 시간을 곱한 추정값이에요."
                     : "미리보기 데이터라 실제 열차 위치와 달라요.")
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 16)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
        .background(Palette.background.ignoresSafeArea())
        .task(id: line.id) {
            while !Task.isCancelled {
                await store.refreshSubway(line, minInterval: 15)
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }
}

/// 승강장 역명판처럼 이전 역과 다음 역 사이에 지금 역을 크게 둔다.
struct StationSign: View {
    let line: SubwayLine
    let name: String
    let before: String?
    let after: String?

    var body: some View {
        let tint = Color(hex: line.color)
        let ink = Color.onColor(hex: line.color)
        ZStack {
            HStack(spacing: 4) {
                if let before {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .heavy))
                    Text(before).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 150)
                if let after {
                    Text(after).lineLimit(1).minimumScaleFactor(0.6)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy))
                }
            }
            .font(.pre(13.5, .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(tint, in: Capsule())

            Text(name)
                .font(.pre(24, .bold))
                .foregroundStyle(Color(hex: "#14161A"))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 20)
                .frame(minWidth: 130, maxWidth: 180)
                .frame(height: 66)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().stroke(tint, lineWidth: 6))
        }
    }
}

private struct DirectionCard: View {
    let title: String
    let icon: String
    let arrivals: [Arrival]

    var body: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 11, weight: .heavy))
                    Text(title).font(.pre(14.5, .bold))
                }
                .foregroundStyle(Palette.sub)
                .padding(.bottom, 6)

                if arrivals.isEmpty {
                    Text("지금은 이쪽으로 들어오는 열차가 없어요")
                        .font(.pre(15))
                        .foregroundStyle(Palette.faint)
                        .padding(.vertical, 10)
                }
                ForEach(Array(arrivals.enumerated()), id: \.offset) { order, item in
                    if order > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.whereText)
                                .font(.pre(order == 0 ? 17 : 15, order == 0 ? .bold : .semibold))
                                .foregroundStyle(order == 0 ? Palette.ink : Palette.sub)
                            Text(detail(item))
                                .font(.pre(12.5))
                                .foregroundStyle(Palette.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(item.whenText)
                            .font(.pre(order == 0 ? 22 : 16, .bold))
                            .foregroundStyle(order == 0 ? Palette.accent : Palette.sub)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 11)
                }
            }
        }
    }

    private func detail(_ item: Arrival) -> String {
        var parts: [String] = []
        if !item.destinationText.isEmpty { parts.append(item.destinationText) }
        if item.train.express { parts.append("급행") }
        if item.train.lastCar { parts.append("막차") }
        parts.append("지금 \(SubwayLine.normalize(item.train.station))")
        return parts.joined(separator: " · ")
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
        HStack(spacing: 6) {
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Palette.faint)
            Text(name)
                .font(.pre(16, .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 4)
            Spacer()
            ForEach(RouteFinder.shared.stationLines[name] ?? []) { line in
                LineBadge(line: line, size: 22)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 46)
        }
    }
}

struct LegView: View {
    let leg: RouteLeg
    let depart: Date
    let arrive: Date
    @State private var expanded = false

    var body: some View {
        let tint = Color(hex: leg.line.color)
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
                        .font(.pre(18, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(depart))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                .frame(height: 28)
                Text("\(leg.line.name) \(leg.heading)으로 타세요")
                    .font(.pre(13.5, .medium))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 2)

                Button {
                    withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(leg.hops)개 역을 지나요 · 약 \(leg.minutes)분")
                            .font(.pre(13, .bold))
                        if leg.hops > 1 {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .heavy))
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
                        .font(.pre(18, .bold))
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
                    .font(.system(size: 14, weight: .bold))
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
                        .font(.pre(18, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(start))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                Text("\(name)역까지 걸어서 약 \(minutes)분이에요 · \(distance)")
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
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(denied ? Palette.faint : Palette.accent, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("지금 계신 곳에서 출발")
                    .font(.pre(16, .bold))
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
        let tint = Color(hex: spot.line.color)
        let visible = trains.filter { abs(offset($0)) <= 2.45 }
        let ks = Array(-2...2).filter { name($0) != nil }

        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("앞뒤 두 정거장 사이를 달리는 열차")
                    .font(.pre(14.5, .bold))
                    .foregroundStyle(Palette.sub)
                GeometryReader { geo in
                    let w = geo.size.width
                    let step = (w - 56) / 4
                    let x: (Double) -> CGFloat = { k in 28 + CGFloat(k + 2) * step }
                    ZStack(alignment: .topLeading) {
                        if let first = ks.first, let last = ks.last {
                            Capsule()
                                .fill(tint)
                                .frame(width: x(Double(last)) - x(Double(first)), height: 5)
                                .position(x: (x(Double(first)) + x(Double(last))) / 2, y: 80)
                        }
                        ForEach(ks, id: \.self) { k in
                            let center = k == 0
                            Circle()
                                .fill(center ? tint : Palette.surface)
                                .frame(width: center ? 18 : 12, height: center ? 18 : 12)
                                .overlay(Circle().stroke(center ? Palette.surface : tint, lineWidth: 3))
                                .position(x: x(Double(k)), y: 80)
                            Text(name(k) ?? "")
                                .font(.pre(center ? 13.5 : 12.5, center ? .bold : .medium))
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
                            Text("지금 이 구간에는 열차가 없어요")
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
        let tint = Color(hex: hex)
        let dest = SubwayLine.normalize(placed.train.destination)
        let label = dest.hasSuffix("순환") ? String(dest.prefix(2)) : (dest.isEmpty ? "열차" : dest)
        let tag = VStack(spacing: 0) {
            Text(label)
                .font(.pre(11, .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            if !placed.train.estimated && !placed.train.number.isEmpty {
                Text(placed.train.number)
                    .font(.pre(9.5, .semibold))
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
            } else if placed.train.express {
                Text("급행").font(.pre(9.5, .bold)).foregroundStyle(tint)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(tint, lineWidth: 1.5))
        .fixedSize()

        let icon = HStack(spacing: 2) {
            if placed.towardStart {
                Image(systemName: "arrowtriangle.left.fill").font(.system(size: 7))
            }
            Image(systemName: "tram.fill").font(.system(size: 14, weight: .semibold))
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
