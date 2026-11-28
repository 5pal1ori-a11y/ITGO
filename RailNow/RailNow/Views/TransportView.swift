import MapKit
import SwiftUI

/// 교통수단 탭: 위쪽에서 길찾기 · 지하철 · 기차를 고른다.
struct TransportView: View {
    @EnvironmentObject private var store: TrainStore

    var body: some View {
        VStack(spacing: 0) {
            // 남색 머리: 길찾기 화면은 아래 입력칸까지 이어지고, 기차는 여기서 둥글게 끝난다.
            BrandHeader(bottomRadius: store.transportMode == .rail ? 28 : 0) {
                HStack(spacing: 4) {
                    mode("길찾기", icon: "arrow.triangle.turn.up.right.diamond.fill", .routes)
                    mode("지하철", icon: "tram.fill", .subway)
                    mode("기차", icon: "train.side.front.car", .rail)
                }
                .padding(4)
                .background(Palette.track, in: Capsule())
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, store.transportMode == .rail ? 18 : 12)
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
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                Text(title).font(.pre(14.5, on ? .bold : .semibold))
            }
            .foregroundStyle(on ? Palette.ink : Palette.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(on ? Palette.surface : Color.clear, in: Capsule())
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
                    Text(to.isEmpty ? "어디로 가세요?" : "\(to)까지 가는 길이에요")
                        .font(.pre(26, .bold))
                        .foregroundStyle(Palette.ink)
                    fields
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 22)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if to.isEmpty {
                        suggestions
                    } else {
                        results
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
        .background(Palette.background)
        .ignoresSafeArea(.keyboard)
        .onAppear {
            location.start()
            consumeRequest()
        }
        .onChange(of: store.routeRequest) { _, _ in consumeRequest() }
        .sheet(item: $picking) { slot in
            StationSearchSheet(title: slot == .from ? "출발역" : "도착역") { name in
                if slot == .from { from = name } else { to = name }
                picking = nil
                settings.remember(from: fromLabel, to: to)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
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
            if UserDefaults.standard.string(forKey: "screenshotSheet") == "routedetail" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    detail = RoutePlanner.options(starts: starts, to: to).first
                }
            }
        }
        #endif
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
                Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 46)
                fieldRow(dot: Palette.accent, label: "도착", value: to.isEmpty ? "역 선택" : to, isHere: false, empty: to.isEmpty) { picking = .to }
            }
            VStack(spacing: 8) {
                Button {
                    let oldFrom = from
                    from = to
                    to = oldFrom
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.sub)
                        .frame(width: 38, height: 38)
                        .background(Palette.raised, in: Circle())
                }
                .buttonStyle(PressStyle(scale: 0.9))
                .disabled(to.isEmpty || from.isEmpty)
                .accessibilityLabel("타는 곳과 내리는 역 바꾸기")
                if !from.isEmpty {
                    Button {
                        from = ""
                    } label: {
                        Image(systemName: "location.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Palette.accent)
                            .frame(width: 38, height: 38)
                            .background(Palette.accentSoft, in: Circle())
                    }
                    .buttonStyle(PressStyle(scale: 0.9))
                    .accessibilityLabel("내 위치에서 출발")
                }
            }
            .padding(.trailing, 12)
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func fieldRow(dot: Color, label: String, value: String, isHere: Bool, empty: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if isHere {
                    Image(systemName: "location.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Palette.accent, in: Circle())
                } else {
                    Circle().stroke(dot, lineWidth: 3.5).frame(width: 12, height: 12).padding(4)
                }
                Text(label)
                    .font(.pre(13.5, .semibold))
                    .foregroundStyle(Palette.sub)
                    .frame(width: 34, alignment: .leading)
                Text(value)
                    .font(.pre(17, .bold))
                    .foregroundStyle(empty ? Palette.faint : Palette.ink)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 도착역을 고르기 전

    @ViewBuilder
    private var suggestions: some View {
        let places = [
            Place(icon: "house.fill", label: "집", tint: Color(hex: "#F59E0B"), station: settings.homeStation),
            Place(icon: "briefcase.fill", label: "회사", tint: Color(hex: "#8B5CF6"), station: settings.workStation),
        ].filter { !$0.station.isEmpty }
        let favorites = settings.favoriteStations.compactMap { $0.split(separator: "|").last.map(String.init) }

        if !places.isEmpty || !favorites.isEmpty || !settings.recentRoutes.isEmpty {
            SectionTitle(title: "바로 가기")
                .padding(.top, 30)
                .padding(.bottom, 12)
            VStack(spacing: 0) {
                ForEach(places, id: \.label) { place in
                    suggestionRow(icon: place.icon, tint: place.tint, title: "\(place.label) · \(place.station)역") { to = place.station }
                }
                ForEach(settings.recentRoutes.prefix(4), id: \.self) { key in
                    let parts = key.split(separator: ">", maxSplits: 1).map(String.init)
                    if parts.count == 2 {
                        suggestionRow(icon: "clock.arrow.circlepath", tint: Palette.sub, title: "\(parts[0])에서 \(parts[1])까지") {
                            from = parts[0] == RouteSheet.here ? "" : parts[0]
                            to = parts[1]
                        }
                    }
                }
                ForEach(Array(Set(favorites)).sorted(), id: \.self) { name in
                    suggestionRow(icon: "star.fill", tint: Palette.star, title: "\(name)역") { to = name }
                }
            }
            .cardSurface(20)
        } else {
            Card {
                Text("홈에서 집·회사를 정해 두세요")
                    .font(.pre(14))
                    .foregroundStyle(Palette.sub)
            }
            .padding(.top, 24)
        }
    }

    private func suggestionRow(icon: String, tint: Color, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(tint, in: Circle())
                Text(title)
                    .font(.pre(16, .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
    }

    // MARK: 추천 경로

    private var starts: [(name: String, walk: NearStation?, walkMinutes: Int)] {
        if !from.isEmpty { return [(from, nil, 0)] }
        return location.nearestStations(limit: 3).map { near in
            (near.name, near, router.walk(to: near.name)?.minutes ?? near.walkMinutes)
        }
    }

    @ViewBuilder
    private var results: some View {
        let list = RoutePlanner.options(starts: starts, to: to)
        if from.isEmpty && location.location == nil {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text(location.denied ? "위치를 쓸 수 없어요" : "위치를 찾고 있어요")
                        .font(.pre(16, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("타는 역을 직접 골라도 돼요")
                        .font(.pre(14))
                        .foregroundStyle(Palette.sub)
                }
            }
            .padding(.top, 20)
        } else if list.isEmpty {
            Card {
                Text("길을 찾지 못했어요")
                    .font(.pre(15))
                    .foregroundStyle(Palette.sub)
            }
            .padding(.top, 20)
        } else {
            SectionTitle(title: "추천 경로")
                .padding(.top, 28)
                .padding(.bottom, 12)
            VStack(spacing: 12) {
                ForEach(list) { option in
                    RouteOptionCard(option: option) { detail = option } onStart: { start(option) }
                }
            }
            Text("시간·요금은 예상값이에요")
                .font(.pre(12.5))
                .foregroundStyle(Palette.sub)
                .lineSpacing(3)
                .padding(.top, 16)
        }
    }
}

/// 추천 경로 카드.
private struct RouteOptionCard: View {
    let option: RouteOption
    let onDetail: () -> Void
    let onStart: () -> Void

    var body: some View {
        let arrive = Date().addingTimeInterval(Double(option.totalMinutes) * 60)
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(option.tags, id: \.rawValue) { tag in
                        Text(tag.rawValue)
                            .font(.pre(12, .bold))
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Palette.accentSoft, in: Capsule())
                    }
                    Spacer()
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(option.totalMinutes)")
                        .font(.pre(34, .bold))
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                    Text("분")
                        .font(.pre(17, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(KST.hm(arrive)) 도착")
                            .font(.pre(15, .bold))
                            .foregroundStyle(Palette.accent)
                            .monospacedDigit()
                        Text("\(option.fareText) · 환승 \(option.plan.transfers)")
                            .font(.pre(12.5, .semibold))
                            .foregroundStyle(Palette.sub)
                    }
                }
                TimeBar(option: option)
                steps
                HStack(spacing: 10) {
                    Button(action: onDetail) {
                        Text("자세히")
                            .font(.pre(15, .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                    Button(action: onStart) {
                        HStack(spacing: 6) {
                            Image(systemName: "location.north.line.fill").font(.system(size: 13, weight: .bold))
                            Text("안내 시작").font(.pre(15, .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    /// 걷기 → 1호선 → 2호선 처럼 순서대로.
    private var steps: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if option.walkMinutes > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "figure.walk").font(.system(size: 11, weight: .bold))
                        Text("\(option.walkMinutes)분").font(.pre(12.5, .bold))
                    }
                    .foregroundStyle(Palette.sub)
                    arrow
                }
                ForEach(option.plan.legs) { leg in
                    if leg.id > 0 { arrow }
                    HStack(spacing: 5) {
                        LineBadge(line: leg.line, size: 20)
                        Text("\(leg.hops)역")
                            .font(.pre(12.5, .semibold))
                            .foregroundStyle(Palette.ink)
                    }
                }
            }
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(Palette.faint)
    }
}

/// 걷기와 노선별 시간을 길이로 보여 주는 막대. 각 조각은 걸리는 시간에 비례한다.
private struct TimeBar: View {
    let option: RouteOption

    var body: some View {
        let parts: [(color: Color, minutes: Int)] =
            (option.walkMinutes > 0 ? [(Palette.faint.opacity(0.6), option.walkMinutes)] : [])
            + option.plan.legs.map { (Color(hex: $0.line.color), max($0.minutes, 1)) }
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
        .frame(height: 8)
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
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
            .offset(y: -20)
            .padding(.bottom, -20)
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
                    .stroke(Color(hex: item.leg.line.color), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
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
                        .padding(4)
                        .background(Color.white, in: Capsule())
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                    }
                    .annotationTitles(.hidden)
                }
            }
            if let start = legCoordinates.first?.points.first {
                Annotation("", coordinate: start, anchor: .bottom) { Pin(text: "출발", color: Palette.accent) }
                    .annotationTitles(.hidden)
            }
            if let end = legCoordinates.last?.points.last {
                Annotation("", coordinate: end, anchor: .bottom) { Pin(text: "도착", color: Color(hex: "#F04452")) }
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

    private var summary: some View {
        let start = Date()
        let end = start.addingTimeInterval(Double(option.totalMinutes) * 60)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(option.tags, id: \.rawValue) { tag in
                    Text(tag.rawValue)
                        .font(.pre(12, .bold))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.accentSoft, in: Capsule())
                }
            }
            Text("\(option.totalMinutes)분")
                .font(.pre(30, .bold))
                .foregroundStyle(Palette.ink)
            Text("\(KST.hm(start)) - \(KST.hm(end)) · \(option.fareText) · \(option.plan.transfers == 0 ? "한 번에 가요" : "\(option.plan.transfers)번 갈아타요")")
                .font(.pre(14, .semibold))
                .foregroundStyle(Palette.sub)
                .monospacedDigit()
        }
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
                    TimelineRow(marker: .walk, title: nil, trailing: nil) {
                        Text("\(Int(RouteFinder.transferMinutes))분 걸어서 \(leg.line.name)으로 갈아타요")
                            .font(.pre(14.5, .semibold))
                            .foregroundStyle(Palette.sub)
                    }
                }
                TimelineRow(marker: .line(leg.line), title: "\(leg.from)역", subtitle: leg.line.name, trailing: KST.hm(time.0)) {
                    ArrivalBox(leg: leg)
                        .padding(.top, 8)
                }
                TimelineRow(marker: .bar(leg.line), title: nil, trailing: nil) {
                    Text("\(leg.hops)개 역을 지나요 · \(leg.minutes)분")
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Color(hex: leg.line.color))
                }
                if leg.id == option.plan.legs.count - 1 {
                    TimelineRow(marker: .end(leg.line), title: "\(leg.to)역", subtitle: "도착", trailing: KST.hm(time.1))
                }
            }
        }
    }

    private var actions: some View {
        let end = Date().addingTimeInterval(Double(option.totalMinutes) * 60)
        return HStack(spacing: 10) {
            ShareLink(item: "잇고로 확인한 도착 예정 시간이에요. \(to)역에 \(KST.hm(end))쯤 도착해요. (\(option.plan.legs.map(\.line.name).joined(separator: " → ")))") {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 56, height: 56)
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                .font(.pre(12, .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(color, in: Capsule())
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 9))
                .foregroundStyle(color)
                .offset(y: -2)
        }
        .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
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
                            .font(.pre(11, .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(part.line == nil ? Palette.sub : Color.onColor(hex: part.line?.color ?? "#000000"))
                    .frame(width: width, height: 24)
                    .background(part.line.map { Color(hex: $0.color) } ?? Palette.raised, in: Capsule())
                }
            }
        }
        .frame(height: 24)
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
                            .font(.pre(17, .bold))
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
                Image(systemName: "figure.walk").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.sub)
                ForEach(0..<2, id: \.self) { _ in Circle().fill(Palette.faint).frame(width: 3, height: 3) }
            }
            .padding(.top, 4)
        case .line(let line):
            LineBadge(line: line, size: 26).padding(.top, 4)
        case .bar(let line):
            Rectangle().fill(Color(hex: line.color)).frame(width: 5).frame(minHeight: 40)
        case .end(let line):
            Circle().fill(Color.white).frame(width: 16, height: 16)
                .overlay(Circle().stroke(Color(hex: line.color), lineWidth: 4)).padding(.top, 8)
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
                        .font(.pre(13, .bold))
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
                                .font(.pre(13.5, .bold))
                                .foregroundStyle(Color(hex: "#F04452"))
                                .monospacedDigit()
                            Text(item.whereText)
                                .font(.pre(12.5))
                                .foregroundStyle(Palette.sub)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

extension RouteOption: Hashable {
    static func == (a: RouteOption, b: RouteOption) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
