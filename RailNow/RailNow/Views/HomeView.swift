import SwiftUI

private enum HomeSheet: Identifiable {
    case station(lineID: String, segment: Int, index: Int)
    case setPlace(work: Bool)

    var id: String {
        switch self {
        case .setPlace(let work): return work ? "set-work" : "set-home"
        case .station(let lineID, let segment, let index): return "station-\(lineID)-\(segment)-\(index)"
        }
    }
}

/// 첫 화면: 지도가 주인공이고, 아래에 접힘·중간·펼침 세 단계로 움직이는 시트를 둔다.
struct HomeView: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter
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
                panel(height: height, full: full)
            }
            // 상태 표시줄 뒤를 바탕색으로 덮어 시계와 지도 글자가 겹치지 않게 한다
            .overlay(alignment: .top) {
                Palette.background.opacity(0.92)
                    .frame(height: geo.safeAreaInsets.top)
                    .offset(y: -geo.safeAreaInsets.top)
                    .allowsHitTesting(false)
            }
        }
        .task(id: settings.favoriteStations) {
            while !Task.isCancelled {
                var done = Set<String>()
                for spot in favoriteSpots where done.insert(spot.line.id).inserted {
                    await store.refreshSubway(spot.line, minInterval: 25)
                }
                // 가장 가까운 역의 첫 노선도 받아 홈에서 바로 도착 정보를 보여 준다
                if let near = location.nearestStations(limit: 1).first, let line = near.lines.first,
                   done.insert(line.id).inserted {
                    await store.refreshSubway(line, minInterval: 25)
                }
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
        .task { await store.loadRail() }
        .onAppear { location.start() }
        .sheet(item: $sheet) { item in
            switch item {
            case .setPlace(let work):
                StationSearchSheet(title: work ? "회사 근처 역을 골라 주세요" : "집 근처 역을 골라 주세요") { name in
                    if work { settings.workStation = name } else { settings.homeStation = name }
                    sheet = nil
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            case .station(let lineID, let segment, let index):
                if let line = store.line(lineID), segment < line.segments.count, index < line.segments[segment].count {
                    StationSheet(line: line, segment: segment, index: index) { name, asOrigin in
                        sheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            store.request(from: asOrigin ? name : "", to: asOrigin ? "" : name)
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
        case .low: return 132
        case .middle: return full * 0.42
        case .high: return full - 64
        }
    }

    private func sheetDrag(full: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($drag) { value, state, _ in state = value.translation.height }
            .onEnded { settle($0, full: full) }
    }

    /// 손을 뗀 위치에서 가장 가까운 높이로 붙인다. 빠르게 튕기면 그 방향으로 한 칸 간다.
    private func settle(_ value: DragGesture.Value, full: CGFloat) {
        let current = panelHeight(stop, full: full) - value.translation.height
        let predicted = panelHeight(stop, full: full) - value.predictedEndTranslation.height
        let target = abs(predicted - current) > 120 ? predicted : current
        let stops: [PanelStop] = [.low, .middle, .high]
        let best = stops.min { abs(panelHeight($0, full: full) - target) < abs(panelHeight($1, full: full) - target) } ?? .middle
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { stop = best }
    }

    private func panel(height: CGFloat, full: CGFloat) -> some View {
        VStack(spacing: 0) {
            // 손잡이와 바로가기 줄: 시트가 접혀 있어도 보인다. 여기를 끌어서 높이를 바꾼다.
            VStack(spacing: 12) {
                Capsule()
                    .fill(Palette.hairline)
                    .frame(width: 36, height: 5)
                    .padding(.top, 7)
                quickActions
            }
            .padding(.bottom, 10)
            .contentShape(Rectangle())
            .gesture(sheetDrag(full: full))

            Rectangle().fill(Palette.hairline).frame(height: 0.5)

            // 시트 규칙(Apple 지도와 같음)
            // · 접힘·중간: 목록은 스크롤하지 않고, 시트 어디를 끌어도 높이가 바뀐다.
            // · 펼침: 목록을 스크롤한다. 목록 맨 위에서 아래로 더 당기면 중간 높이로 접힌다.
            TimelineView(.periodic(from: .now, by: 15)) { context in
                ScrollView {
                    VStack(spacing: 0) {
                        GeometryReader { geo in
                            Color.clear.preference(key: SheetPullKey.self, value: geo.frame(in: .named("sheetScroll")).minY)
                        }
                        .frame(height: 0)
                        sheetContent(now: context.date)
                            .padding(.top, 8)
                            .padding(.bottom, 40)
                    }
                }
                .coordinateSpace(name: "sheetScroll")
                .scrollDisabled(stop != .high)
                .onPreferenceChange(SheetPullKey.self) { pulled in
                    if stop == .high, pulled > 70 {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { stop = .middle }
                    }
                }
            }
            .background(Palette.surface)
            .contentShape(Rectangle())
            .gesture(sheetDrag(full: full), including: stop == .high ? .subviews : .all)
        }
        .frame(height: height, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(Palette.surface)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.large, topTrailingRadius: Radius.large, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 6, y: -1)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: stop)
    }

    // MARK: 바로가기 (집·회사·최근 목적지)

    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                placeChip(work: false)
                placeChip(work: true)
                ForEach(favoriteNames, id: \.self) { name in
                    QuickChip(icon: "star", title: name) {
                        store.request(from: "", to: name)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    /// 즐겨찾는 역 이름(바로가기 줄에 최근 목적지와 겹치지 않게)
    private var favoriteNames: [String] {
        var out: [String] = []
        for spot in favoriteSpots where !out.contains(spot.name) {
            out.append(spot.name)
        }
        return Array(out.prefix(4))
    }

    /// 최근 경로의 도착역(겹치지 않게 세 곳까지)
    private var recentDestinations: [String] {
        var out: [String] = []
        for key in settings.recentRoutes {
            guard let to = key.split(separator: ">", maxSplits: 1).last.map(String.init),
                  !out.contains(to), to != settings.homeStation, to != settings.workStation else { continue }
            out.append(to)
            if out.count == 3 { break }
        }
        return out
    }

    private func placeChip(work: Bool) -> some View {
        let name = work ? settings.workStation : settings.homeStation
        let label = work ? "회사" : "집"
        return QuickChip(icon: work ? "briefcase" : "house", title: name.isEmpty ? "\(label) 정하기" : label, filled: !name.isEmpty) {
            if name.isEmpty {
                sheet = .setPlace(work: work)
            } else {
                store.request(from: "", to: name)
            }
        }
        .contextMenu {
            Button("\(label) 역 바꾸기") { sheet = .setPlace(work: work) }
            if !name.isEmpty {
                Button("\(label) 지우기", role: .destructive) {
                    if work { settings.workStation = "" } else { settings.homeStation = "" }
                }
            }
        }
    }

    // MARK: 시트 내용

    @ViewBuilder
    private func sheetContent(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if guide.isActive {
                GuideRow { store.showGuide = true }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            // 교통수단: 두 칸을 세로 구분선으로만 나눈다
            HStack(spacing: 0) {
                modeCell(title: "지하철", detail: subwayDetail, live: settings.subwayLive) {
                    store.transportMode = .subway
                    store.tab = .transport
                }
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 36)
                modeCell(title: "기차", detail: "\(store.activeRail(at: now).count)대 운행 중", live: settings.railLive) {
                    store.transportMode = .rail
                    store.tab = .transport
                }
            }
            .padding(.vertical, 6)
            Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.horizontal, 16)

            nearby
                .padding(.top, 20)

            section("즐겨찾는 역") {
                if favoriteSpots.isEmpty {
                    Text("역 정보에서 ☆를 누르면 여기에 모여요")
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                ForEach(Array(favoriteSpots.enumerated()), id: \.element.id) { order, spot in
                    if order > 0 { RowDivider() }
                    Button {
                        sheet = .station(lineID: spot.line.id, segment: spot.segment, index: spot.index)
                    } label: {
                        FavoriteRow(
                            spot: spot,
                            up: store.arrivals(at: spot, towardStart: true, limit: 1).first,
                            down: store.arrivals(at: spot, towardStart: false, limit: 1).first,
                            loading: store.subwaySource[spot.line.id] == nil
                        )
                    }
                    .buttonStyle(RowPressStyle())
                }
            }
            .padding(.top, 20)

            if !settings.recentRoutes.isEmpty {
                section("최근 경로") {
                    ForEach(Array(settings.recentRoutes.prefix(4).enumerated()), id: \.element) { order, key in
                        let parts = key.split(separator: ">", maxSplits: 1).map(String.init)
                        if parts.count == 2 {
                            if order > 0 { RowDivider() }
                            Button {
                                store.request(from: parts[0] == RouteSheet.here ? "" : parts[0], to: parts[1])
                            } label: {
                                HStack(spacing: 8) {
                                    Text(parts[0] == RouteSheet.here ? "내 위치" : parts[0])
                                        .foregroundStyle(Palette.sub)
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Palette.faint)
                                    Text(parts[1])
                                        .foregroundStyle(Palette.ink)
                                    Spacer()
                                }
                                .font(.rowTitle)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(RowPressStyle())
                        }
                    }
                }
                .padding(.top, 20)
            }

            if needsKey {
                Button {
                    store.tab = .settings
                } label: {
                    HStack(spacing: 4) {
                        Text(!settings.subwayLive ? "지금 보이는 열차는 미리보기예요." : "기차는 아직 미리보기예요.")
                            .foregroundStyle(Palette.sub)
                        Text("설정 보기")
                            .foregroundStyle(Palette.accent)
                    }
                    .font(.caption13)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func modeCell(title: String, detail: String, live: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.pre(17, .semibold))
                    .foregroundStyle(Palette.ink)
                HStack(spacing: 5) {
                    if live { LiveDot() }
                    Text(detail)
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.faint)
    }

    /// 가까운 역의 첫 노선 양방향 다음 열차(받은 정보가 있을 때만)
    private func nearbyArrivals(_ station: NearStation) -> String? {
        guard let line = station.lines.first, store.subwaySource[line.id] != nil,
              let spot = store.spot(lineID: line.id, name: station.name) else { return nil }
        var parts: [String] = []
        if let next = spot.upNext, let a = store.arrivals(at: spot, towardStart: true, limit: 1).first {
            parts.append("\(next) \(a.whenText)")
        }
        if let next = spot.downNext, let a = store.arrivals(at: spot, towardStart: false, limit: 1).first {
            parts.append("\(next) \(a.whenText)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var subwayDetail: String {
        let live = store.subwaySource.values.filter(\.isLive).count
        return live > 0 ? "실시간 \(live)개 노선" : "노선별 열차 위치"
    }

    /// 구역: 작은 머리와 구분선으로 나눈 줄들(카드 없음)
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupHeader(title: title)
            content()
        }
    }

    /// 가까운 역: 역 이름 · 노선 배지 · 거리와 도보 시간
    @ViewBuilder
    private var nearby: some View {
        let near = location.nearestStations(limit: 3)
        if !near.isEmpty {
            section("가까운 역") {
                ForEach(Array(near.enumerated()), id: \.element.id) { order, station in
                    if order > 0 { RowDivider() }
                    Button {
                        if let line = station.lines.first, let spot = store.spot(lineID: line.id, name: station.name) {
                            sheet = .station(lineID: line.id, segment: spot.segment, index: spot.index)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(station.name)역")
                                    .font(.rowTitle)
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                HStack(spacing: 3) {
                                    ForEach(Array(station.lines.prefix(5))) { line in
                                        LineBadge(line: line, size: 17)
                                    }
                                    if let text = nearbyArrivals(station) {
                                        Text(text)
                                            .font(.caption13)
                                            .foregroundStyle(Palette.sub)
                                            .monospacedDigit()
                                            .lineLimit(1)
                                            .padding(.leading, 4)
                                    }
                                }
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 1) {
                                    Text("\(router.walk(to: station.name)?.minutes ?? station.walkMinutes)")
                                        .font(.num(19, .medium))
                                    Text("분").font(.pre(13, .medium))
                                }
                                .foregroundStyle(Palette.ink)
                                Text("도보 · \(router.walk(to: station.name)?.distanceText ?? station.distanceText)")
                                    .font(.caption13)
                                    .foregroundStyle(Palette.sub)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle())
                }
            }
        } else if location.denied {
            Text("위치를 허용하면 가까운 역이 보여요")
                .font(.caption13)
                .foregroundStyle(Palette.sub)
                .padding(.horizontal, 16)
        }
    }
}

/// 바로가기 칩
private struct QuickChip: View {
    let icon: String
    let title: String
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(filled ? Palette.ink : Palette.sub)
                Text(title)
                    .font(.pre(15, filled ? .medium : .regular))
                    .foregroundStyle(filled ? Palette.ink : Palette.sub)
                    .lineLimit(1)
            }
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.95))
    }
}

/// 즐겨찾는 역 한 줄: 노선 배지·역 이름, 오른쪽에 양방향 다음 열차
private struct FavoriteRow: View {
    let spot: StationSpot
    let up: Arrival?
    let down: Arrival?
    let loading: Bool

    var body: some View {
        HStack(spacing: 12) {
            LineBadge(line: spot.line, size: 22)
            Text("\(spot.name)역")
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                if let next = spot.upNext { line(next, up) }
                if let next = spot.downNext { line(next, down) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func line(_ toward: String, _ arrival: Arrival?) -> some View {
        HStack(spacing: 6) {
            Text("\(toward) 방면")
                .font(.caption13)
                .foregroundStyle(Palette.sub)
                .lineLimit(1)
            Text(arrival?.whenText ?? (loading ? "…" : "없음"))
                .font(.num(14, .medium))
                .foregroundStyle((arrival?.minutes ?? 99) <= 1 ? Palette.accent : Palette.ink)
                .monospacedDigit()
                .frame(minWidth: 46, alignment: .trailing)
        }
    }
}

/// 탑승 안내 중일 때 시트 맨 위에 붙는 한 줄
private struct GuideRow: View {
    let action: () -> Void

    var body: some View {
        GuideProgressBar(rounded: true, action: action)
    }
}

/// 펼친 시트에서 목록 맨 위를 아래로 당긴 거리
private struct SheetPullKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
