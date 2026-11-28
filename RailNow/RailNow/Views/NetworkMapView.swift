import MapKit
import SwiftUI

/// 전체 노선도에 그릴 선과 역. 역의 실제 좌표(OpenStreetMap)를 그대로 써서 지도 위에 얹는다.
final class NetworkGeometry {
    static let shared = NetworkGeometry()

    struct Track: Identifiable {
        let id: String
        let line: SubwayLine
        let segment: Int
        let coordinates: [CLLocationCoordinate2D]
    }

    struct Station: Identifiable {
        let id: String
        let name: String
        let lineID: String
        let color: String
        let segment: Int
        let index: Int
        let coordinate: CLLocationCoordinate2D
    }

    let tracks: [Track]
    let stations: [Station]
    private let trackByKey: [String: Track]

    private init() {
        var tracks: [Track] = []
        var stations: [Station] = []
        var byKey: [String: Track] = [:]
        for line in SubwayCatalog.shared.lines {
            for (si, names) in line.segments.enumerated() {
                var points: [CLLocationCoordinate2D] = []
                for name in names {
                    if let c = line.coords[name], c.count == 2 {
                        points.append(CLLocationCoordinate2D(latitude: c[0], longitude: c[1]))
                    }
                }
                guard points.count == names.count, points.count >= 2 else { continue }
                for (i, name) in names.enumerated() {
                    stations.append(Station(
                        id: "\(line.id)#\(si)#\(i)", name: name, lineID: line.id, color: line.color,
                        segment: si, index: i, coordinate: points[i]
                    ))
                }
                let key = "\(line.id)#\(si)"
                // 순환선은 마지막 역에서 첫 역으로 선을 닫는다.
                let drawn = line.loop && si == 0 ? points + [points[0]] : points
                let track = Track(id: key, line: line, segment: si, coordinates: drawn)
                tracks.append(track)
                byKey[key] = track
            }
        }
        self.tracks = tracks
        self.stations = stations
        trackByKey = byKey
    }

    /// 노선 위 열차 좌표. `row`는 역 순서에 구간 내 위치를 더한 값이다.
    func coordinate(lineID: String, segment: Int, row: Double) -> CLLocationCoordinate2D? {
        guard let track = trackByKey["\(lineID)#\(segment)"] else { return nil }
        let last = Double(track.coordinates.count - 1)
        let r = min(max(row, 0), last)
        let i = Int(r.rounded(.down))
        let j = min(i + 1, track.coordinates.count - 1)
        let f = r - Double(i)
        let a = track.coordinates[i]
        let b = track.coordinates[j]
        return CLLocationCoordinate2D(
            latitude: a.latitude + (b.latitude - a.latitude) * f,
            longitude: a.longitude + (b.longitude - a.longitude) * f
        )
    }

    func station(named name: String) -> Station? {
        stations.first { $0.name == name }
    }
}

private enum MapSheet: Identifiable {
    case search
    case station(lineID: String, segment: Int, index: Int)

    var id: String {
        switch self {
        case .search: return "search"
        case .station(let lineID, let segment, let index): return "station-\(lineID)-\(segment)-\(index)"
        }
    }
}

private struct TrainDot: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let color: Color
}

struct NetworkMapView: View {
    /// 홈에서 패널 밑에 깔 때는 안내 문구를 위쪽에 둔다.
    var embedded = false
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter
    @State private var camera: MapCameraPosition = .region(NetworkMapView.seoul)
    @State private var region = NetworkMapView.seoul
    @State private var sheet: MapSheet?

    private let geometry = NetworkGeometry.shared

    private static let seoul = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.545, longitude: 126.99),
        span: MKCoordinateSpan(latitudeDelta: 0.24, longitudeDelta: 0.24)
    )

    private var liveKey: Bool { settings.subwayLive }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            map(dots: trainDots(at: context.date))
        }
        .overlay(alignment: .top) {
            // 상태 표시줄 뒤: 지도 글자와 겹치지 않게 바탕색을 옅게 깐다(검색창과 지도를 잇는 층)
            Palette.background.opacity(0.86)
                .frame(height: 0)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .top) {
            VStack(alignment: .leading, spacing: 10) {
                topBar
                HStack(alignment: .top) {
                    legend
                    Spacer()
                    locationButton
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.string(forKey: "screenshotSheet") == "guidewalk" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    if let here = location.location?.coordinate {
                        camera = .region(MKCoordinateRegion(center: here, span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
                    }
                }
            }
        }
        #endif
        .sheet(item: $sheet) { item in
            switch item {
            case .search:
                StationSearchSheet { name in focus(name) }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            case .station(let lineID, let segment, let index):
                if let line = store.catalog.lines.first(where: { $0.id == lineID }) {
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

    // MARK: 지도

    private func inView(_ c: CLLocationCoordinate2D) -> Bool {
        abs(c.latitude - region.center.latitude) <= region.span.latitudeDelta * 0.6
            && abs(c.longitude - region.center.longitude) <= region.span.longitudeDelta * 0.6
    }

    private func map(dots: [TrainDot]) -> some View {
        // 역 표시는 충분히 확대했을 때 화면 안에 있는 것만 그린다.
        let span = region.span.latitudeDelta
        let showStations = span < 0.12
        let showNames = span < 0.07
        let stations = showStations ? geometry.stations.filter { inView($0.coordinate) } : []
        // 멀리서 볼 때는 열차 점을 빼서 노선 모양이 먼저 보이게 한다.
        let visibleDots = span < 0.2 ? dots.filter { inView($0.coordinate) } : []
        let width: CGFloat = span < 0.06 ? 6 : (span < 0.15 ? 4.5 : 3)

        return MapReader { proxy in
            Map(position: $camera) {
                // 노선: 흰 테두리를 먼저 깔고 노선색을 올려 지하철 노선도처럼 또렷하게
                // 어두운 노선도: 안내 중이면 내 경로 노선만 또렷하게, 나머지는 흐리게
                ForEach(geometry.tracks) { track in
                    MapPolyline(coordinates: track.coordinates)
                        .stroke(Color.line(track.line.color).opacity(dimmed(track.line.id) ? 0.28 : 1),
                                style: StrokeStyle(lineWidth: dimmed(track.line.id) ? width * 0.7 : width, lineCap: .round, lineJoin: .round))
                }
                ForEach(stations) { station in
                    Annotation(station.name, coordinate: station.coordinate, anchor: .center) {
                        let transfer = (RouteFinder.shared.stationLines[station.name]?.count ?? 1) > 1
                        Circle()
                            .fill(Palette.surface)
                            .frame(width: transfer ? 13 : 9, height: transfer ? 13 : 9)
                            .overlay(Circle().stroke(transfer ? Palette.ink : Color.line(station.color), lineWidth: 2))
                            .allowsHitTesting(false)
                    }
                    .annotationTitles(showNames ? .visible : .hidden)
                }
                ForEach(visibleDots) { dot in
                    Annotation("", coordinate: dot.coordinate, anchor: .center) {
                        Group {
                            if span < 0.07 {
                                // 가까이 보면 열차 아이콘으로
                                Image(systemName: "tram.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 20, height: 20)
                                    .background(dot.color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Palette.surface, lineWidth: 1.5))
                            } else {
                                Circle()
                                    .fill(dot.color)
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().stroke(Palette.surface, lineWidth: 1.5))
                            }
                        }
                        .allowsHitTesting(false)
                    }
                    .annotationTitles(.hidden)
                }
                // 안내 중인 경로: 흰 테두리를 두른 굵은 파란 선
                if guide.isActive {
                    MapPolyline(coordinates: guide.stops.compactMap(\.coordinate))
                        .stroke(Color.white, style: StrokeStyle(lineWidth: width + 8, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: guide.stops.compactMap(\.coordinate))
                        .stroke(Palette.accent, style: StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round))
                    if let walk = walkLine {
                        MapPolyline(coordinates: walk.points)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: walk.points)
                            .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round, dash: walk.real ? [] : [0.5, 10]))
                        Annotation("", coordinate: walk.middle, anchor: .center) {
                            Label("걸어서 \(walk.minutes)분", systemImage: "figure.walk")
                                .font(.pre(12.5, .medium))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                                .allowsHitTesting(false)
                        }
                        .annotationTitles(.hidden)
                    }
                    if let current = guide.current, let c = current.coordinate {
                        Annotation(current.name, coordinate: c, anchor: .bottom) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(.white, Palette.accent)
                                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                                .allowsHitTesting(false)
                        }
                    }
                }
                UserAnnotation()
            }
            // 지도도 기기 화면 모드를 따른다(라이트는 옅은 회색 지도, 다크는 짙은 지도). 노선색만 또렷하게.
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .onMapCameraChange(frequency: .onEnd) { context in
                region = context.region
            }
            .onTapGesture { location in
                if let coordinate = proxy.convert(location, from: .local) {
                    tap(coordinate)
                }
            }
        }
    }

    /// 지도에 찍을 열차. 인증키가 없으면 전 노선 미리보기, 있으면 이미 받아 둔 노선의 실제 위치만.
    private func trainDots(at now: Date) -> [TrainDot] {
        var out: [TrainDot] = []
        for line in store.catalog.lines {
            let trains: [SubwayTrain]
            if let loaded = store.subway[line.id], store.subwaySource[line.id]?.isLive == true {
                trains = loaded
            } else if !liveKey {
                trains = SubwayEstimator.trains(line: line, at: now)
            } else {
                trains = []
            }
            let color = Color.line(line.color)
            for train in trains {
                guard let placed = line.place(train),
                      let c = geometry.coordinate(lineID: line.id, segment: placed.segment, row: placed.row) else { continue }
                out.append(TrainDot(id: "\(line.id)#\(train.id)", coordinate: c, color: color))
            }
        }
        return out
    }

    /// 안내 중일 때 경로에 없는 노선은 흐리게
    private func dimmed(_ lineID: String) -> Bool {
        guard guide.isActive else { return false }
        return !guide.legs.contains { $0.line.id == lineID }
    }

    private struct WalkLine {
        let points: [CLLocationCoordinate2D]
        let minutes: Int
        /// 실제 걷는 길이면 true, 길을 못 받아 직선이면 false(점선으로 그린다)
        let real: Bool

        var middle: CLLocationCoordinate2D { points[points.count / 2] }
    }

    /// 안내를 시작했는데 아직 역에 오지 않았으면 내 위치에서 타는 역까지 걷는 길을 긋는다.
    private var walkLine: WalkLine? {
        guard guide.phase == .waiting, let minutes = guide.walkMinutesLeft, let current = guide.current,
              let here = location.location?.coordinate, let station = current.coordinate else { return nil }
        if let walk = router.walk(to: current.name), walk.points.count >= 2 {
            return WalkLine(points: walk.points, minutes: walk.minutes, real: true)
        }
        return WalkLine(points: [here, station], minutes: minutes, real: false)
    }

    /// 내 위치로 지도를 옮긴다. 권한이 없으면 먼저 묻는다.
    private func showMe() {
        location.start()
        guard let here = location.location?.coordinate else { return }
        withAnimation(.easeInOut(duration: 0.4)) {
            camera = .region(MKCoordinateRegion(center: here, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
        }
    }

    // MARK: 조작

    /// 누른 곳에서 가장 가까운 역을 연다. 화면에 보이는 범위의 4% 안쪽만 인정한다.
    private func tap(_ c: CLLocationCoordinate2D) {
        let limit = region.span.latitudeDelta * 0.04
        let scale = cos(c.latitude * .pi / 180)
        var best: NetworkGeometry.Station?
        var bestDistance = limit
        for station in geometry.stations {
            let dx = (station.coordinate.longitude - c.longitude) * scale
            let dy = station.coordinate.latitude - c.latitude
            let d = (dx * dx + dy * dy).squareRoot()
            if d < bestDistance {
                bestDistance = d
                best = station
            }
        }
        if let station = best { open(station) }
    }

    private func open(_ station: NetworkGeometry.Station) {
        sheet = .station(lineID: station.lineID, segment: station.segment, index: station.index)
        if let line = store.catalog.lines.first(where: { $0.id == station.lineID }) {
            Task { await store.refreshSubway(line) }
        }
    }

    /// 검색한 역으로 지도를 옮기고 역 안내를 연다.
    private func focus(_ name: String) {
        guard let station = geometry.station(named: name) else {
            sheet = nil
            return
        }
        let target = MKCoordinateRegion(
            center: station.coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035)
        )
        camera = .region(target)
        region = target
        open(station)
    }

    // MARK: 덧붙는 부품

    /// 위쪽 검색창: 누르면 도착역을 고르는 길찾기로 간다. 오른쪽 돋보기는 역 찾기.
    /// 검색창: 로고와 안내 문구(누르면 길찾기), 오른쪽 작은 역 찾기 버튼. 테두리 없이 옅은 그림자로 지도와 나눈다.
    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                store.request(from: "", to: "")
            } label: {
                HStack(spacing: 10) {
                    Image("LogoMark")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22)
                        .foregroundStyle(Palette.accent)
                    Text("어디로 갈까요?")
                        .font(.pre(16.5, .regular))
                        .foregroundStyle(Palette.sub)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("목적지 검색")

            Button {
                sheet = .search
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.9))
            .padding(.trailing, 8)
            .accessibilityLabel("역 찾기")
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.large, style: .continuous).stroke(Palette.hairline.opacity(0.6), lineWidth: 0.5))
        .shadow(color: Color.black.opacity(0.10), radius: 10, y: 2)
    }

    private var locationButton: some View {
        Button(action: showMe) {
            Image(systemName: location.location == nil ? "location" : "location.fill")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Palette.accent)
                .frame(width: 44, height: 44)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .shadow(color: Color.black.opacity(0.10), radius: 8, y: 2)
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .accessibilityLabel("내 위치로 지도 옮기기")
    }

    /// 작은 상태 배지: 실시간 열차가 몇 개 노선에서 보이는지
    private var legend: some View {
        let liveLines = store.subwaySource.values.filter(\.isLive).count
        return HStack(spacing: 6) {
            if liveKey && liveLines > 0 {
                LiveDot()
                Text("실시간 \(liveLines)개 노선")
            } else if liveKey {
                Circle().fill(Palette.live).frame(width: 6, height: 6)
                Text("실시간 연결됨")
            } else {
                Circle().fill(Palette.faint).frame(width: 6, height: 6)
                Text("미리보기")
            }
        }
        .font(.micro)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(Palette.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
    }
}

/// 역 이름으로 찾기.
struct StationSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    var title = "어느 역을 찾으세요?"
    let onPick: (String) -> Void
    @State private var query = ""
    @FocusState private var focused: Bool

    private let finder = RouteFinder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(title: title) { dismiss() }
                .padding(.horizontal, 20)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.sub)
                TextField("역 이름을 적어 보세요", text: $query)
                    .font(.pre(16, .regular))
                    .foregroundStyle(Palette.ink)
                    .autocorrectionDisabled()
                    .focused($focused)
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(finder.search(query).prefix(80)), id: \.self) { name in
                        Button {
                            onPick(name)
                        } label: {
                            StationListRow(name: name)
                        }
                        .buttonStyle(RowPressStyle())
                    }
                }
                .animation(.easeOut(duration: 0.15), value: query)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.surface.ignoresSafeArea())
        .onAppear { focused = true }
    }
}
