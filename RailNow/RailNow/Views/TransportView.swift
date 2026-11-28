import MapKit
import SwiftUI

/// 교통수단 탭: 위쪽에서 길찾기 · 지하철 · 기차를 고른다.
struct TransportView: View {
    @EnvironmentObject private var store: TrainStore

    var body: some View {
        VStack(spacing: 0) {
            // 남색 머리: 길찾기 화면은 아래 입력칸까지 이어지고, 기차는 여기서 둥글게 끝난다.
            BrandHeader {
                HStack(spacing: 4) {
                    mode("길찾기", icon: "arrow.triangle.turn.up.right.diamond.fill", .routes)
                    mode("지하철", icon: "tram.fill", .subway)
                    mode("기차", icon: "train.side.front.car", .rail)
                }
                .padding(3)
                .background(Palette.track, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)
            }

            switch store.transportMode {
            case .routes: RoutesPane()
            case .subway: SubwayView()
            case .rail: RailView()
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .ignoresSafeArea(.keyboard)
    }

    private func mode(_ title: String, icon: String, _ value: TransportMode) -> some View {
        let on = store.transportMode == value
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { store.transportMode = value }
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.pre(14.5, on ? .semibold : .regular))
            }
            .foregroundStyle(on ? Palette.ink : Palette.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(on ? Palette.surface : Color.clear)
                    .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 2, y: 1)
            )
        }
        .buttonStyle(PressStyle(scale: 0.96))
    }
}

/// 길찾기: 도착역을 고르면 시간·요금·환승·걷는 시간을 따져 추천 경로를 몇 개 보여 준다.
struct RoutesPane: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter
    @EnvironmentObject private var guide: RideGuide
    @State private var from = ""
    @State private var to = ""
    @State private var picking: Slot?
    @State private var detail: RouteOption?
    @State private var walkTarget: WalkTarget?

    struct WalkTarget: Identifiable {
        let name: String
        let coordinate: CLLocationCoordinate2D
        var id: String { name }
    }

    private struct Place {
        let icon: String
        let label: String
        let tint: Color
        let station: String
    }

    enum Slot: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    private var fromLabel: String { from.isEmpty ? RouteSheet.here : from }

    var body: some View {
        VStack(spacing: 0) {
            // 남색 입력 영역은 스크롤 밖에 고정한다(스크롤·키보드에 밀려 빈칸이 생기지 않게).
            BrandHeader {
                VStack(alignment: .leading, spacing: 16) {
                    fields
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if to.isEmpty {
                        suggestions
                    } else {
                        results
                    }
                }
                .padding(.bottom, 28)
            }
        }
        .background(Palette.background)
        .ignoresSafeArea(.keyboard)
        .onAppear {
            location.start()
            consumeRequest()
        }
        .onChange(of: store.routeRequest) { _, _ in consumeRequest() }
        .onChange(of: to) { _, _ in askWalk() }
        .onChange(of: location.location) { _, _ in askWalk() }
        .sheet(item: $picking) { slot in
            StationSearchSheet(title: slot == .from ? "출발역" : "도착역") { name in
                if slot == .from { from = name } else { to = name }
                picking = nil
                settings.remember(from: fromLabel, to: to)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $walkTarget) { target in
            WalkGuidanceView(name: target.name, coordinate: target.coordinate)
        }
        .sheet(item: $detail) { option in
            RouteDetailSheet(option: option, from: fromLabel, to: to) { start(option) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.string(forKey: "screenshotTab") == "routes" && to.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { to = "판교" }
            }
            if UserDefaults.standard.string(forKey: "screenshotSheet") == "walkguide" {
                // 가장 가까운 역까지 도보 안내 화면
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    if let near = location.nearestStations(limit: 1).first {
                        walkTarget = WalkTarget(name: near.name, coordinate: near.coordinate)
                    }
                }
            }
            if UserDefaults.standard.string(forKey: "screenshotSheet") == "routedetail" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    detail = RoutePlanner.options(starts: starts, to: to).first
                }
            }
        }
        #endif
    }

    /// 도착역까지 실제 걷는 길을 Apple 지도에 묻는다(걷기와 비교하려고).
    private func askWalk() {
        guard !to.isEmpty, let here = location.location, let c = destinationCoordinate else { return }
        router.update(from: here, to: to, coordinate: c)
    }

    private func consumeRequest() {
        guard let request = store.routeRequest else { return }
        store.routeRequest = nil
        from = request.from == RouteSheet.here ? "" : request.from
        to = request.to
        if to.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { picking = .to }
        }
    }

    private func start(_ option: RouteOption) {
        settings.remember(from: fromLabel, to: to)
        guide.start(option.plan, walk: option.walk)
        detail = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { store.showGuide = true }
    }

    // MARK: 출발·도착 입력

    private var fields: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                fieldRow(dot: Palette.live, label: "출발", value: fromLabel, isHere: from.isEmpty) { picking = .from }
                Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, 40)
                fieldRow(dot: Palette.accent, label: "도착", value: to.isEmpty ? "역 선택" : to, isHere: false, empty: to.isEmpty) { picking = .to }
            }
            VStack(spacing: 8) {
                Button {
                    let oldFrom = from
                    from = to
                    to = oldFrom
                } label: {
                    // 바꾸기: 얇은 테두리 원(쓸 수 없으면 옅게)
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(to.isEmpty || from.isEmpty ? Palette.faint : Palette.ink)
                        .frame(width: 32, height: 32)
                        .background(Palette.surface, in: Circle())
                        .overlay(Circle().stroke(Palette.hairline, lineWidth: 1))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.9))
                .disabled(to.isEmpty || from.isEmpty)
                .animation(.easeOut(duration: 0.2), value: from + to)
                .accessibilityLabel("타는 곳과 내리는 역 바꾸기")
                if !from.isEmpty {
                    Button {
                        from = ""
                    } label: {
                        Image(systemName: "location")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(Palette.accent)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.9))
                    .accessibilityLabel("내 위치에서 출발")
                }
            }
            .padding(.trailing, 6)
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous).stroke(Palette.hairline, lineWidth: 0.5))
    }

    private func fieldRow(dot: Color, label: String, value: String, isHere: Bool, empty: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if isHere {
                    Image(systemName: "location.fill")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 14, height: 14)
                } else if label == "출발" {
                    Circle().stroke(Palette.ink, lineWidth: 2).frame(width: 9, height: 9).padding(2.5)
                } else {
                    RoundedRectangle(cornerRadius: 1.5).fill(Palette.ink).frame(width: 9, height: 9).padding(2.5)
                }
                Text(label)
                    .font(.pre(13.5, .regular))
                    .foregroundStyle(Palette.sub)
                    .frame(width: 32, alignment: .leading)
                Text(value)
                    .font(.rowTitle)
                    .foregroundStyle(empty ? Palette.faint : Palette.ink)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 도착역을 고르기 전

    @ViewBuilder
    private var suggestions: some View {
        let places = [
            Place(icon: "house.fill", label: "집", tint: Palette.accent, station: settings.homeStation),
            Place(icon: "briefcase.fill", label: "회사", tint: Palette.accent, station: settings.workStation),
        ].filter { !$0.station.isEmpty }
        let favorites = Array(Set(settings.favoriteStations.compactMap { $0.split(separator: "|").last.map(String.init) })).sorted()
        let recents: [[String]] = settings.recentRoutes.prefix(5)
            .map { $0.split(separator: ">", maxSplits: 1).map(String.init) }
            .filter { $0.count == 2 }

        if places.isEmpty && favorites.isEmpty && recents.isEmpty {
            Text("집·회사나 즐겨찾는 역을 정해 두면 여기서 바로 고를 수 있어요")
                .font(.body15)
                .foregroundStyle(Palette.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
    
                .padding(.top, 16)
        }

        if !places.isEmpty || !favorites.isEmpty {
            sectionLabel("즐겨찾는 목적지")
            VStack(spacing: 0) {
                ForEach(Array(places.enumerated()), id: \.element.label) { index, place in
                    if index > 0 { RowDivider() }
                    suggestionRow(icon: place.icon, tint: place.tint, title: place.label, subtitle: "\(place.station)역") { to = place.station }
                }
                ForEach(Array(favorites.enumerated()), id: \.element) { index, name in
                    if index > 0 || !places.isEmpty { RowDivider() }
                    suggestionRow(icon: "star.fill", tint: Palette.star, title: "\(name)역", subtitle: nil) { to = name }
                }
            }

        }

        if !recents.isEmpty {
            HStack {
                sectionLabel("최근 검색")
                Spacer()
                Button("지우기") { settings.recentRoutes = [] }
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .padding(.top, Space.xl)
                    .padding(.trailing, 16)
            }
            VStack(spacing: 0) {
                ForEach(Array(recents.enumerated()), id: \.offset) { index, parts in
                    if index > 0 { RowDivider() }
                    suggestionRow(icon: "clock.arrow.circlepath", tint: Palette.sub, title: "\(parts[0]) → \(parts[1])", subtitle: nil) {
                        from = parts[0] == RouteSheet.here ? "" : parts[0]
                        to = parts[1]
                    }
                }
            }

        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.section)
            .foregroundStyle(Palette.sub)
            .padding(.top, Space.xl)
            .padding(.bottom, 6)
            .padding(.leading, 16)
    }

    private func suggestionRow(icon: String, tint: Color, title: String, subtitle: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ListRow(title: title, subtitle: subtitle) {
                IconTile(icon: icon, tint: tint)
            } trailing: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.faint)
            }
        }
        .buttonStyle(RowPressStyle())
    }

    // MARK: 추천 경로

    private var starts: [(name: String, walk: NearStation?, walkMinutes: Int)] {
        if !from.isEmpty { return [(from, nil, 0)] }
        return location.nearestStations(limit: 3).map { near in
            (near.name, near, router.walk(to: near.name)?.minutes ?? near.walkMinutes)
        }
    }

    /// 도착역 좌표
    private var destinationCoordinate: CLLocationCoordinate2D? {
        for line in RouteFinder.shared.stationLines[to] ?? [] {
            if let c = line.coords[to], c.count == 2 { return CLLocationCoordinate2D(latitude: c[0], longitude: c[1]) }
        }
        return nil
    }

    /// 내 위치에서 도착역까지 그냥 걸어갈 때(분, 거리). 실제 길을 받았으면 그 값, 아니면 직선 거리로 어림한다.
    private var directWalk: (minutes: Int, distance: String)? {
        guard from.isEmpty, let here = location.location, let c = destinationCoordinate else { return nil }
        if let walk = router.walk(to: to) { return (walk.minutes, walk.distanceText) }
        let meters = here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
        let near = NearStation(name: to, coordinate: c, meters: meters, lines: [])
        return (near.walkMinutes, near.distanceText)
    }

    @ViewBuilder
    private var results: some View {
        let walk = directWalk
        // 30분 넘게 걸어야 하면 걷기와 비교하지 않는다.
        let walkable = walk.flatMap { $0.minutes <= 30 ? $0 : nil }
        let list = RoutePlanner.options(starts: starts, to: to, directWalk: walkable?.minutes)
        if let walkable {
            walkRow(walkable, faster: list.isEmpty)
        }
        if from.isEmpty && location.location == nil {
            notice(location.denied ? "위치를 쓸 수 없어요" : "위치를 찾고 있어요", detail: "타는 역을 직접 골라도 돼요")
        } else if list.isEmpty && walkable == nil {
            notice("길을 찾지 못했어요", detail: "다른 역을 골라 보세요")
        } else if list.isEmpty {
            EmptyView()
        } else {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("\(fromLabel == RouteSheet.here ? "내 위치" : fromLabel) → \(to) · 경로 \(list.count)개")
                Spacer()
                Text("예상값")
                    .font(.caption13)
                    .foregroundStyle(Palette.faint)
                    .padding(.trailing, 16)
            }
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, option in
                    if index > 0 { RowDivider() }
                    RouteOptionCard(option: option, best: index == 0) { detail = option } onStart: { start(option) }
                }
            }

        }
    }

    /// 걸어가기: 대중교통보다 낫거나 비슷하면 맨 위에. 누르면 잇고 안에서 도보 안내를 시작한다.
    private func walkRow(_ walk: (minutes: Int, distance: String), faster: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel(faster ? "걸어가는 게 더 빨라요" : "걸어서 가기")
            Button {
                guard let c = destinationCoordinate else { return }
                settings.remember(from: fromLabel, to: to)
                walkTarget = WalkTarget(name: to, coordinate: c)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("\(walk.minutes)")
                        .font(.num(26, .medium))
                    Text("분")
                        .font(.pre(15, .medium))
                        .padding(.leading, 1)
                    Text("도보 · \(walk.distance)")
                        .font(.num(13.5, .regular))
                        .foregroundStyle(Palette.sub)
                        .padding(.leading, 10)
                    Spacer()
                    Text("시작")
                        .font(.pre(14.5, .semibold))
                        .foregroundStyle(faster ? .white : Palette.accent)
                        .frame(width: 58, height: 32)
                        .background(faster ? Palette.accent : Palette.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
        }
    }

    private func notice(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
            Text(detail)
                .font(.caption13)
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .groupSurface()
        .padding(.top, 16)
    }
}

/// 추천 경로 한 줄. 위계: ① 걸리는 시간과 출발→도착 시각 ② 시간 막대 ③ 노선 순서 ④ 환승·도보·요금과 출발 버튼. 줄을 누르면 자세히.
private struct RouteOptionCard: View {
    let option: RouteOption
    var best = false
    let onDetail: () -> Void
    let onStart: () -> Void

    var body: some View {
        let now = Date()
        let arrive = now.addingTimeInterval(Double(option.totalMinutes) * 60)
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onDetail) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("\(option.totalMinutes)")
                            .font(.num(26, .medium))
                        Text("분")
                            .font(.pre(15, .medium))
                            .padding(.leading, 1)
                        Text("\(KST.hm(now)) – \(KST.hm(arrive))")
                            .font(.num(13.5, .regular))
                            .foregroundStyle(Palette.sub)
                            .padding(.leading, 10)
                        Spacer(minLength: 6)
                        // 최단 시간·최소 환승 등은 바탕 없는 글자로만 구분한다
                        Text(option.tags.map(\.rawValue).joined(separator: " · "))
                            .font(.pre(12.5, .medium))
                            .foregroundStyle(option.tags.contains(.fastest) ? Palette.accent : Palette.sub)
                            .lineLimit(1)
                    }
                    .foregroundStyle(Palette.ink)
                    TimeBar(option: option)
                    steps
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 12) {
                Text("환승 \(option.plan.transfers)회 · 도보 \(option.walkMinutes)분 · \(option.fareText)")
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Button(action: onStart) {
                    Text("시작")
                        .font(.pre(14.5, .semibold))
                        .foregroundStyle(best ? .white : Palette.accent)
                        .frame(width: 58, height: 32)
                        .background(best ? Palette.accent : Palette.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.95))
                    .accessibilityLabel("이 경로로 안내 시작")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(text).monospacedDigit()
        }
        .font(.caption13)
        .foregroundStyle(Palette.sub)
        .lineLimit(1)
    }

    /// 걷기 → 1호선 → 2호선 처럼 순서대로.
    private var steps: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if option.walkMinutes > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "figure.walk").font(.system(size: 11, weight: .semibold))
                        Text("\(option.walkMinutes)분").font(.pre(13, .regular))
                    }
                    .foregroundStyle(Palette.sub)
                    arrow
                }
                ForEach(option.plan.legs) { leg in
                    if leg.id > 0 { arrow }
                    HStack(spacing: 5) {
                        LineBadge(line: leg.line, size: 18)
                        Text("\(leg.stations.first ?? "") · \(leg.hops)역")
                            .font(.pre(13, .regular))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Palette.faint)
    }
}

/// 걷기와 노선별 시간을 길이로 보여 주는 막대. 각 조각은 걸리는 시간에 비례한다.
private struct TimeBar: View {
    let option: RouteOption

    var body: some View {
        let parts: [(color: Color, minutes: Int)] =
            (option.walkMinutes > 0 ? [(Palette.faint.opacity(0.6), option.walkMinutes)] : [])
            + option.plan.legs.map { (Color.line($0.line.color), max($0.minutes, 1)) }
        let sum = CGFloat(max(parts.reduce(0) { $0 + $1.minutes }, 1))
        GeometryReader { geo in
            let usable = max(geo.size.width - CGFloat(parts.count - 1) * 3, 10)
            HStack(spacing: 3) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Capsule()
                        .fill(part.color)
                        .frame(width: usable * CGFloat(part.minutes) / sum)
                }
            }
        }
        .frame(height: 4)
    }
}

/// 추천 경로 자세히: 위는 지도(노선색 경로·출발/도착 핀·환승 표시), 아래는 시간 막대와 역별 안내.
struct RouteDetailSheet: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter
    @Environment(\.dismiss) private var dismiss
    let option: RouteOption
    let from: String
    let to: String
    let onStart: () -> Void
    @State private var camera: MapCameraPosition = .automatic

    private var legCoordinates: [(leg: RouteLeg, points: [CLLocationCoordinate2D])] {
        option.plan.legs.map { leg in
            (leg, leg.stations.compactMap { name in
                leg.line.coords[name].flatMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
            })
        }
    }

    private var walkPoints: [CLLocationCoordinate2D] {
        guard let walk = option.walk else { return [] }
        if let route = router.walk(to: walk.name), route.points.count >= 2 { return route.points }
        if let here = location.location?.coordinate { return [here, walk.coordinate] }
        return []
    }

    private var times: [(Date, Date)] {
        var clock = Date().addingTimeInterval(Double(option.walkMinutes) * 60)
        var out: [(Date, Date)] = []
        for leg in option.plan.legs {
            let end = clock.addingTimeInterval(Double(leg.minutes) * 60)
            out.append((clock, end))
            clock = end.addingTimeInterval(RouteFinder.transferMinutes * 60)
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            map
                .frame(height: 300)
                .overlay(alignment: .topTrailing) {
                    CircleButton(icon: "xmark", tint: Palette.ink, fill: Palette.surface, label: "닫기") { dismiss() }
                        .padding(14)
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    SegmentBar(option: option)
                        .padding(.top, 14)
                    timeline
                        .padding(.top, 22)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 120)
            }
            .background(Palette.surface)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14, style: .continuous))
            .offset(y: -14)
            .padding(.bottom, -14)
        }
        .background(Palette.surface.ignoresSafeArea())
        .overlay(alignment: .bottom) { actions }
        .onAppear { fit() }
        .task {
            for leg in option.plan.legs { await store.refreshSubway(leg.line, minInterval: 15) }
        }
    }

    // MARK: 지도

    private var map: some View {
        Map(position: $camera) {
            if walkPoints.count >= 2 {
                MapPolyline(coordinates: walkPoints)
                    .stroke(Palette.sub, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 8]))
            }
            ForEach(legCoordinates, id: \.leg.id) { item in
                MapPolyline(coordinates: item.points)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: item.points)
                    .stroke(Color.line(item.leg.line.color), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            // 갈아타는 곳: [이전 노선] ▸ [다음 노선]
            ForEach(Array(legCoordinates.dropFirst().enumerated()), id: \.offset) { k, item in
                if let c = item.points.first {
                    Annotation("", coordinate: c, anchor: .bottom) {
                        HStack(spacing: 3) {
                            LineBadge(line: legCoordinates[k].leg.line, size: 20)
                            Image(systemName: "arrowtriangle.right.fill").font(.system(size: 7)).foregroundStyle(Palette.ink)
                            LineBadge(line: item.leg.line, size: 20)
                        }
                        .padding(3)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    }
                    .annotationTitles(.hidden)
                }
            }
            if let start = legCoordinates.first?.points.first {
                Annotation("", coordinate: start, anchor: .bottom) { Pin(text: "출발", color: Palette.accent) }
                    .annotationTitles(.hidden)
            }
            if let end = legCoordinates.last?.points.last {
                Annotation("", coordinate: end, anchor: .bottom) { Pin(text: "도착", color: Palette.night) }
                    .annotationTitles(.hidden)
            }
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
    }

    private func fit() {
        var points = legCoordinates.flatMap(\.points) + walkPoints
        if points.isEmpty, let here = location.location?.coordinate { points = [here] }
        guard let first = points.first else { return }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for p in points {
            minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
        }
        camera = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 - (maxLat - minLat) * 0.1, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max((maxLat - minLat) * 1.6, 0.01), longitudeDelta: max((maxLon - minLon) * 1.4, 0.01))
        ))
    }

    // MARK: 요약

    /// 안내 시작 전 요약: 어디서 어디로 / 총 시간과 출발·도착 시각 / 환승·도보·요금 세 칸
    private var summary: some View {
        let start = Date()
        let end = start.addingTimeInterval(Double(option.totalMinutes) * 60)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(from == RouteSheet.here ? "내 위치" : from)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.faint)
                Text(to)
                Spacer()
                Text(option.tags.map(\.rawValue).joined(separator: " · "))
                    .foregroundStyle(Palette.accent)
            }
            .font(.pre(14, .regular))
            .foregroundStyle(Palette.sub)
            .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(option.totalMinutes)").font(.num(34, .medium))
                Text("분").font(.pre(18, .medium))
                Spacer()
                Text("\(KST.hm(start)) 출발 · \(KST.hm(end)) 도착")
                    .font(.num(14, .regular))
                    .foregroundStyle(Palette.sub)
            }
            .foregroundStyle(Palette.ink)
            .padding(.top, 6)

            Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.top, 12)
            HStack(spacing: 0) {
                fact(option.plan.transfers == 0 ? "없음" : "\(option.plan.transfers)회", "환승")
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 28)
                fact("\(option.walkMinutes)분", "도보")
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 28)
                fact(option.fareText, "요금")
            }
            .padding(.vertical, 10)
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
        }
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.num(16, .medium))
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(.caption13)
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 역별 안내

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let walk = option.walk {
                TimelineRow(marker: .dot(Palette.sub), title: from == RouteSheet.here ? "지금 계신 곳" : from, trailing: KST.hm(Date()))
                TimelineRow(marker: .walk, title: nil, trailing: nil) {
                    Text("\(walk.name)역까지 \(router.walk(to: walk.name)?.distanceText ?? walk.distanceText), \(option.walkMinutes)분 걸어가요")
                        .font(.pre(14.5, .semibold))
                        .foregroundStyle(Palette.sub)
                }
            }
            ForEach(option.plan.legs) { leg in
                let time = times[leg.id]
                if leg.id > 0 {
                    let before = option.plan.legs[leg.id - 1]
                    TimelineRow(marker: .walk, title: nil, trailing: nil) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(Int(RouteFinder.transferMinutes))분 걸어서 \(leg.line.name)으로 갈아타요")
                                .font(.pre(14.5, .semibold))
                                .foregroundStyle(Palette.sub)
                            FastExitLine(station: before.to, line: before.line,
                                         previous: before.stations.dropLast().last ?? "", nextLine: leg.line)
                        }
                    }
                }
                TimelineRow(marker: .line(leg.line), title: "\(leg.from)역", subtitle: leg.line.name, trailing: KST.hm(time.0)) {
                    ArrivalBox(leg: leg)
                        .padding(.top, 8)
                }
                TimelineRow(marker: .bar(leg.line), title: nil, trailing: nil) {
                    Text("\(leg.hops)개 역을 지나요 · \(leg.minutes)분")
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Color.line(leg.line.color))
                }
                if leg.id == option.plan.legs.count - 1 {
                    TimelineRow(marker: .end(leg.line), title: "\(leg.to)역", subtitle: "도착", trailing: KST.hm(time.1)) {
                        FastExitLine(station: leg.to, line: leg.line, previous: leg.stations.dropLast().last ?? "")
                            .padding(.top, 6)
                    }
                }
            }
        }
    }

    private var actions: some View {
        let end = Date().addingTimeInterval(Double(option.totalMinutes) * 60)
        return HStack(spacing: 10) {
            ShareLink(item: "잇고로 확인한 도착 예정 시간이에요. \(to)역에 \(KST.hm(end))쯤 도착해요. (\(option.plan.legs.map(\.line.name).joined(separator: " → ")))") {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 50, height: 50)
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            }
            .accessibilityLabel("도착 시간 보내기")
            PrimaryButton(title: "안내 시작", icon: "location.north.line.fill", action: onStart)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Palette.surface.opacity(0.96).ignoresSafeArea(edges: .bottom))
    }
}

/// 지도 핀: 글자가 들어간 말풍선
private struct Pin: View {
    let text: String
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.pre(12, .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(color, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 9))
                .foregroundStyle(color)
                .offset(y: -2)
        }
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
    }
}

/// 걷기·노선 시간이 적힌 색 막대
private struct SegmentBar: View {
    let option: RouteOption

    var body: some View {
        let parts: [(line: SubwayLine?, minutes: Int)] =
            (option.walkMinutes > 0 ? [(nil, option.walkMinutes)] : [])
            + option.plan.legs.flatMap { leg -> [(line: SubwayLine?, minutes: Int)] in
                leg.id > 0 ? [(nil, Int(RouteFinder.transferMinutes)), (leg.line, leg.minutes)] : [(leg.line, leg.minutes)]
            }
        let sum = CGFloat(max(parts.reduce(0) { $0 + $1.minutes }, 1))
        GeometryReader { geo in
            let usable = geo.size.width - CGFloat(parts.count - 1) * 2
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    let width = max(usable * CGFloat(part.minutes) / sum, part.line == nil ? 30 : 52)
                    HStack(spacing: 3) {
                        if let line = part.line {
                            LineBadge(line: line, size: 16)
                        }
                        Text("\(part.minutes)분")
                            .font(.pre(11, .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(part.line == nil ? Palette.sub : Color.onColor(hex: part.line?.color ?? "#000000"))
                    .frame(width: width, height: 22)
                    .background(part.line.map { Color.line($0.color) } ?? Palette.raised, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
        }
        .frame(height: 22)
    }
}

/// 타임라인 한 줄: 왼쪽 표시, 제목, 오른쪽 시각, 아래 덧붙임
private struct TimelineRow<Extra: View>: View {
    enum Marker {
        case dot(Color), walk, line(SubwayLine), bar(SubwayLine), end(SubwayLine)
    }

    let marker: Marker
    let title: String?
    var subtitle: String? = nil
    let trailing: String?
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            markerView
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(title)
                            .font(.pre(17, .semibold))
                            .foregroundStyle(Palette.ink)
                        if let subtitle {
                            Text(subtitle)
                                .font(.pre(13, .semibold))
                                .foregroundStyle(Palette.sub)
                        }
                        Spacer()
                        if let trailing {
                            Text(trailing)
                                .font(.pre(14, .semibold))
                                .foregroundStyle(Palette.sub)
                                .monospacedDigit()
                        }
                    }
                }
                extra()
            }
            .padding(.vertical, title == nil ? 10 : 6)
        }
        .frame(minHeight: 40, alignment: .top)
    }

    @ViewBuilder
    private var markerView: some View {
        switch marker {
        case .dot(let color):
            Circle().stroke(color, lineWidth: 3).frame(width: 14, height: 14).padding(.top, 10)
        case .walk:
            VStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { _ in Circle().fill(Palette.faint).frame(width: 3, height: 3) }
                Image(systemName: "figure.walk").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.sub)
                ForEach(0..<2, id: \.self) { _ in Circle().fill(Palette.faint).frame(width: 3, height: 3) }
            }
            .padding(.top, 4)
        case .line(let line):
            LineBadge(line: line, size: 26).padding(.top, 4)
        case .bar(let line):
            Rectangle().fill(Color.line(line.color)).frame(width: 5).frame(minHeight: 40)
        case .end(let line):
            Circle().fill(Color.white).frame(width: 16, height: 16)
                .overlay(Circle().stroke(Color.line(line.color), lineWidth: 4)).padding(.top, 8)
        }
    }
}

extension TimelineRow where Extra == EmptyView {
    init(marker: Marker, title: String?, subtitle: String? = nil, trailing: String?) {
        self.init(marker: marker, title: title, subtitle: subtitle, trailing: trailing) { EmptyView() }
    }
}

/// 타는 역에서 내 방향으로 들어오는 열차 두 대
private struct ArrivalBox: View {
    @EnvironmentObject private var store: TrainStore
    let leg: RouteLeg

    var body: some View {
        if let spot = store.spot(lineID: leg.line.id, name: leg.from), leg.stations.count > 1 {
            let next = leg.stations[1]
            let toward: Bool? = spot.upNext == next ? true : (spot.downNext == next ? false : nil)
            if let toward {
                let list = store.arrivals(at: spot, towardStart: toward, limit: 2)
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(next) 방면")
                        .font(.pre(13, .semibold))
                        .foregroundStyle(Palette.ink)
                    if list.isEmpty {
                        Text("들어오는 열차가 없어요")
                            .font(.pre(13))
                            .foregroundStyle(Palette.sub)
                    }
                    ForEach(list) { item in
                        HStack(spacing: 6) {
                            Text(item.destinationText.isEmpty ? "열차" : item.destinationText)
                                .font(.pre(13.5, .semibold))
                                .foregroundStyle(Palette.ink)
                            Text(item.whenText)
                                .font(.pre(13.5, .semibold))
                                .foregroundStyle(Color(hex: "#F04452"))
                                .monospacedDigit()
                            Text(item.whereText)
                                .font(.pre(12.5))
                                .foregroundStyle(Palette.sub)
                        }
                    }
                }
                .padding(.leading, 12)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { Rectangle().fill(Palette.hairline).frame(width: 2) }
            }
        }
    }
}

extension RouteOption: Hashable {
    static func == (a: RouteOption, b: RouteOption) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
