import SwiftUI

private enum HomeSheet: Identifiable {
    case route(from: String, to: String, askDestination: Bool)
    case station(lineID: String, segment: Int, index: Int)

    var id: String {
        switch self {
        case .route(let from, let to, _): return "route-\(from)-\(to)"
        case .station(let lineID, let segment, let index): return "station-\(lineID)-\(segment)-\(index)"
        }
    }
}

/// 첫 화면: 지도 위에 끌어 올리는 패널을 얹는다. (지도 앱에서 흔히 쓰는 모양)
struct HomeView: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var location: LocationService
    @State private var sheet: HomeSheet?
    @State private var stop: PanelStop = .middle
    @GestureState private var drag: CGFloat = 0

    enum PanelStop {
        case low, middle, high
    }

    private var favoriteSpots: [StationSpot] {
        settings.favoriteStations.compactMap { key in
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return store.spot(lineID: parts[0], name: parts[1])
        }
    }

    private var needsKey: Bool {
        !settings.subwayLive || !settings.railLive
    }

    var body: some View {
        GeometryReader { geo in
            let full = geo.size.height
            let height = min(max(panelHeight(stop, full: full) - drag, 150), full - 20)
            ZStack(alignment: .bottom) {
                NetworkMapView(embedded: true)
                panel(height: height, full: full, bottomInset: geo.safeAreaInsets.bottom)
            }
        }
        .task(id: settings.favoriteStations) {
            while !Task.isCancelled {
                var done = Set<String>()
                for spot in favoriteSpots where done.insert(spot.line.id).inserted {
                    await store.refreshSubway(spot.line, minInterval: 25)
                }
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
        .task { await store.loadRail() }
        .onAppear { location.start() }
        .sheet(item: $sheet) { item in
            switch item {
            case .route(let from, let to, let ask):
                RouteSheet(from: from, to: to, askDestinationFirst: ask)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            case .station(let lineID, let segment, let index):
                if let line = store.line(lineID), segment < line.segments.count, index < line.segments[segment].count {
                    StationSheet(line: line, segment: segment, index: index) { name, asOrigin in
                        sheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            sheet = .route(from: asOrigin ? name : "", to: asOrigin ? "" : name, askDestination: asOrigin)
                        }
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
        }
    }

    private func panelHeight(_ stop: PanelStop, full: CGFloat) -> CGFloat {
        switch stop {
        case .low: return 210
        case .middle: return full * 0.5
        case .high: return full - 70
        }
    }

    /// 손을 뗀 위치에서 가장 가까운 높이로 붙인다. 빠르게 튕기면 그 방향으로 한 칸 간다.
    private func settle(_ value: DragGesture.Value, full: CGFloat) {
        let current = panelHeight(stop, full: full) - value.translation.height
        let predicted = panelHeight(stop, full: full) - value.predictedEndTranslation.height
        let target = abs(predicted - current) > 120 ? predicted : current
        let stops: [PanelStop] = [.low, .middle, .high]
        let best = stops.min { abs(panelHeight($0, full: full) - target) < abs(panelHeight($1, full: full) - target) } ?? .middle
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { stop = best }
    }

    private func panel(height: CGFloat, full: CGFloat, bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            // 손잡이와 제목 줄: 여기를 끌어서 패널 높이를 바꾼다.
            VStack(spacing: 0) {
                Capsule()
                    .fill(Palette.faint.opacity(0.6))
                    .frame(width: 40, height: 5)
                    .padding(.top, 9)
                HStack(spacing: 8) {
                    Image("LogoMark")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 15)
                        .foregroundStyle(Palette.accent)
                    Text(greeting)
                        .font(.pre(19, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    CircleButton(icon: "gearshape.fill", tint: Palette.sub, fill: Palette.raised, label: "설정") {
                        store.showSettings = true
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 10)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .updating($drag) { value, state, _ in state = value.translation.height }
                    .onEnded { settle($0, full: full) }
            )
            .onTapGesture {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    stop = stop == .high ? .middle : .high
                }
            }

            TimelineView(.periodic(from: .now, by: 15)) { context in
                ScrollView {
                    panelContent(now: context.date)
                        .padding(.horizontal, 20)
                        .padding(.bottom, bottomInset + 100)
                }
                .scrollDisabled(stop == .low)
            }
        }
        .frame(height: height + bottomInset, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(
            Palette.background
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 18, y: -2)
        )
        .offset(y: bottomInset)
    }

    private var greeting: String {
        let hour = KST.calendar.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "좋은 아침이에요, 어디로 가세요?"
        case 11..<17: return "오늘은 어디로 가세요?"
        case 17..<22: return "퇴근길도 함께할게요"
        default: return "늦은 시간엔 막차를 꼭 확인하세요"
        }
    }

    @ViewBuilder
    private func panelContent(now: Date) -> some View {
        let active = store.activeRail(at: now)
        VStack(alignment: .leading, spacing: 0) {
            if guide.isActive {
                GuideCard { store.showGuide = true }
                    .padding(.bottom, 18)
            }

            Button {
                sheet = .route(from: "", to: "", askDestination: true)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("어디로 가시는지 알려 주세요")
                            .font(.pre(16.5, .bold))
                            .foregroundStyle(Palette.ink)
                        Text("내리는 역만 고르면 지금 계신 곳에서 가는 길을 알려 드려요")
                            .font(.pre(13))
                            .foregroundStyle(Palette.sub)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.faint)
                }
                .padding(18)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(PressStyle(scale: 0.98))

            nearby

            if !settings.recentRoutes.isEmpty {
                Text("최근에 알아본 길")
                    .font(.pre(14, .bold))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 20)
                    .padding(.bottom, 10)
                recents
            }

            SectionTitle(title: "자주 타는 역에 들어오는 열차")
                .padding(.top, 30)
                .padding(.bottom, 14)
            if favoriteSpots.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("자주 타는 역을 모아 보세요")
                            .font(.pre(16, .semibold))
                            .foregroundStyle(Palette.ink)
                        Text("지도나 지하철 화면에서 역을 누른 뒤 별을 누르면, 여기에서 바로 다음 열차를 볼 수 있어요.")
                            .font(.pre(14))
                            .foregroundStyle(Palette.sub)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    ForEach(favoriteSpots) { spot in
                        Button {
                            sheet = .station(lineID: spot.line.id, segment: spot.segment, index: spot.index)
                        } label: {
                            StationCard(
                                spot: spot,
                                up: store.arrivals(at: spot, towardStart: true, limit: 2),
                                down: store.arrivals(at: spot, towardStart: false, limit: 2),
                                source: store.subwaySource[spot.line.id]
                            )
                        }
                        .buttonStyle(PressStyle(scale: 0.98))
                    }
                }
            }

            SectionTitle(title: "지금 달리고 있는 기차", trailing: "모두 보기") { store.tab = .rail }
                .padding(.top, 34)
                .padding(.bottom, 14)
            kindSummary(active)
                .padding(.bottom, 12)
            VStack(spacing: 10) {
                ForEach(Array(active.prefix(3))) { item in
                    Button {
                        store.openRail(item.train.id)
                    } label: {
                        RailRow(item: item, now: now)
                    }
                    .buttonStyle(PressStyle(scale: 0.98))
                }
            }

            if needsKey {
                keyNotice
                    .padding(.top, 28)
            }
        }
    }

    /// 지금 있는 곳에서 가까운 역 세 곳과 걷는 시간.
    @ViewBuilder
    private var nearby: some View {
        let near = location.nearestStations(limit: 3)
        if !near.isEmpty {
            SectionTitle(title: "지금 계신 곳에서 가까운 역")
                .padding(.top, 30)
                .padding(.bottom, 14)
            VStack(spacing: 0) {
                ForEach(Array(near.enumerated()), id: \.element.id) { order, station in
                    if order > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 18) }
                    Button {
                        if let line = station.lines.first, let spot = store.spot(lineID: line.id, name: station.name) {
                            sheet = .station(lineID: line.id, segment: spot.segment, index: spot.index)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(station.name)
                                    .font(.pre(17, .bold))
                                    .foregroundStyle(Palette.ink)
                                HStack(spacing: 3) {
                                    ForEach(Array(station.lines.prefix(5))) { line in
                                        LineBadge(line: line, size: 18)
                                    }
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                HStack(spacing: 4) {
                                    Image(systemName: "figure.walk").font(.system(size: 13, weight: .bold))
                                    Text("\(station.walkMinutes)분")
                                        .font(.pre(17, .bold))
                                        .monospacedDigit()
                                }
                                .foregroundStyle(Palette.accent)
                                Text(station.distanceText)
                                    .font(.pre(12.5, .medium))
                                    .foregroundStyle(Palette.sub)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.98))
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else if location.denied {
            Text("위치 사용을 허용하시면 가까운 역과 걸어서 걸리는 시간을 알려 드려요.")
                .font(.pre(13.5))
                .foregroundStyle(Palette.sub)
                .padding(.top, 16)
        }
    }

    private var recents: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(settings.recentRoutes, id: \.self) { key in
                    let parts = key.split(separator: ">", maxSplits: 1).map(String.init)
                    if parts.count == 2 {
                        Button {
                            sheet = .route(from: parts[0], to: parts[1], askDestination: false)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.faint)
                                Text("\(parts[0])에서 \(parts[1])까지")
                                    .font(.pre(14, .semibold))
                                    .foregroundStyle(Palette.ink)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 40)
                            .background(Palette.surface, in: Capsule())
                        }
                        .buttonStyle(PressStyle(scale: 0.95))
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
    }

    private func kindSummary(_ active: [ActiveRail]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RailKind.allCases) { kind in
                    let count = active.filter { $0.train.kind == kind }.count
                    HStack(spacing: 6) {
                        Circle().fill(kind.color).frame(width: 7, height: 7)
                        Text("\(kind.rawValue) \(count)대")
                            .font(.pre(13.5, .semibold))
                            .foregroundStyle(Palette.ink)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Palette.surface, in: Capsule())
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
    }

    private var keyNotice: some View {
        Button {
            store.showSettings = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(!settings.subwayLive ? "지금 보이는 열차는 미리보기예요" : "기차는 아직 미리보기예요")
                        .font(.pre(14.5, .semibold))
                        .foregroundStyle(Palette.ink)
                    Text("열차 정보를 받을 수 있게 되면 실제 위치로 바뀌어요. 자세한 내용은 설정에서 볼 수 있어요.")
                        .font(.pre(13))
                        .foregroundStyle(Palette.sub)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.98))
    }
}

/// 즐겨찾는 역 카드: 방향마다 가장 먼저 오는 열차.
private struct StationCard: View {
    let spot: StationSpot
    let up: [Arrival]
    let down: [Arrival]
    let source: DataSource?

    var body: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    LineBadge(line: spot.line, size: 28)
                    Text(spot.name)
                        .font(.pre(20, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    if source?.isLive == true {
                        LiveDot()
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.faint)
                }
                .padding(.bottom, 12)

                if let upNext = spot.upNext {
                    DirectionLine(title: "\(upNext) 쪽", arrivals: up, loading: source == nil)
                }
                if spot.upNext != nil && spot.downNext != nil {
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 2)
                }
                if let downNext = spot.downNext {
                    DirectionLine(title: "\(downNext) 쪽", arrivals: down, loading: source == nil)
                }
            }
        }
    }
}

private struct DirectionLine: View {
    let title: String
    let arrivals: [Arrival]
    let loading: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(.pre(14.5, .medium))
                .foregroundStyle(Palette.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if let first = arrivals.first {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(first.whenText)
                        .font(.pre(17, .bold))
                        .foregroundStyle(first.minutes <= 1 ? Palette.accent : Palette.ink)
                        .monospacedDigit()
                    Text(first.whereText)
                        .font(.pre(12, .medium))
                        .foregroundStyle(Palette.sub)
                }
                if arrivals.count > 1 {
                    Text(arrivals[1].whenText)
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.faint)
                        .monospacedDigit()
                        .frame(minWidth: 40, alignment: .trailing)
                }
            } else {
                Text(loading ? "열차 정보를 받고 있어요" : "들어오는 열차가 없어요")
                    .font(.pre(14, .medium))
                    .foregroundStyle(Palette.faint)
            }
        }
        .padding(.vertical, 10)
    }
}

/// 홈에 놓는 탑승 안내 카드.
private struct GuideCard: View {
    @EnvironmentObject private var guide: RideGuide
    let action: () -> Void

    var body: some View {
        if let current = guide.current {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        LiveDot(color: Color(hex: current.line.color))
                        Text("탑승 안내 중 · \(guide.origin) → \(guide.destination)")
                            .font(.pre(13, .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(guide.statusLabel)
                            .font(.pre(15, .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        Text(current.name)
                            .font(.pre(26, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    ProgressBar(value: guide.progress, tint: Color(hex: current.line.color), track: .white.opacity(0.15))
                    Text("\(guide.target?.name ?? "") \(guide.target?.kind == .transfer ? "환승" : "도착")까지 \(guide.stopsToTarget)정거장 · \(KST.hm(guide.arrivalTime)) 도착 예정")
                        .font(.pre(13.5, .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .monospacedDigit()
                }
                .padding(20)
                .background(Palette.night, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(PressStyle(scale: 0.98))
        }
    }
}
