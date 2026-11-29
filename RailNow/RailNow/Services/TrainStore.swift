import Foundation
import SwiftUI

enum AppTab: Hashable {
    case home, transport, settings
}

/// 교통수단 탭 위쪽에서 고르는 화면
enum TransportMode: Hashable {
    case routes, subway, rail
}

/// 다른 화면에서 교통수단 탭으로 넘기는 길찾기 요청
struct RouteRequest: Equatable {
    let id = UUID()
    let from: String
    let to: String
}

enum DataSource: Equatable {
    case live              // 실제 수신 데이터 (지하철 위치 / 열차 시간표)
    case preview           // 인증키 없음: 운행 간격으로 만든 미리보기
    case timetable         // 운영기관 시간표로 계산한 위치(부산). 지연은 반영되지 않는다
    case failed(String)    // 요청 실패: 미리보기로 대신 표시

    var isLive: Bool { self == .live }
}

/// 어느 역으로 들어오는 열차 하나.
struct Arrival: Identifiable {
    let train: SubwayTrain
    /// 역까지 남은 정거장 (0이면 역에 있음)
    let stops: Double
    let minutes: Int

    var id: String { train.id }

    var whenText: String {
        if stops < 0.15 { return "도착" }
        if minutes <= 1 { return "곧 도착" }
        return "\(minutes)분"
    }

    var whereText: String {
        if stops < 0.15 { return "지금 역에 있어요" }
        if stops < 1 { return "전역 출발" }
        return "\(Int((stops - 0.01).rounded(.up)))정거장 전"
    }

    var destinationText: String {
        let d = SubwayLine.normalize(train.destination)
        if d.isEmpty { return "" }
        return d.hasSuffix("순환") ? d : "\(d)행"
    }
}

/// 노선 위의 역 한 곳.
struct StationSpot: Identifiable {
    let line: SubwayLine
    let segment: Int
    let index: Int

    var id: String { "\(line.id)|\(segment)|\(index)" }

    var stations: [String] { line.segments[segment] }
    var name: String { stations[index] }
    private var loopMain: Bool { line.loop && segment == 0 }

    /// 위쪽(역 목록 앞쪽)으로 가면 다음 역
    var upNext: String? {
        if index > 0 { return stations[index - 1] }
        return loopMain ? stations.last : nil
    }

    var downNext: String? {
        if index < stations.count - 1 { return stations[index + 1] }
        return loopMain ? stations.first : nil
    }
}

/// 인증키, 즐겨찾는 역, 최근 경로. 키는 무료 공공데이터 키라 기기 설정에 그대로 저장한다.
final class AppSettings: ObservableObject {
    @Published var seoulKey: String {
        didSet { UserDefaults.standard.set(seoulKey, forKey: "seoulKey") }
    }
    @Published var railKey: String {
        didSet { UserDefaults.standard.set(railKey, forKey: "railKey") }
    }
    /// "노선ID|역이름"
    @Published var favoriteStations: [String] {
        didSet { UserDefaults.standard.set(favoriteStations, forKey: "favoriteStations.v1") }
    }
    /// 집·회사로 정해 둔 역 이름
    @Published var homeStation: String {
        didSet { UserDefaults.standard.set(homeStation, forKey: "homeStation") }
    }
    @Published var workStation: String {
        didSet { UserDefaults.standard.set(workStation, forKey: "workStation") }
    }
    /// "출발>도착", 최근 것이 앞
    @Published var recentRoutes: [String] {
        didSet { UserDefaults.standard.set(recentRoutes, forKey: "recentRoutes.v1") }
    }

    init() {
        let defaults = UserDefaults.standard
        seoulKey = defaults.string(forKey: "seoulKey") ?? ""
        railKey = defaults.string(forKey: "railKey") ?? ""
        favoriteStations = defaults.stringArray(forKey: "favoriteStations.v1") ?? ["2|강남", "1|서울", "shinbundang|판교"]
        recentRoutes = defaults.stringArray(forKey: "recentRoutes.v1") ?? []
        homeStation = defaults.string(forKey: "homeStation") ?? ""
        workStation = defaults.string(forKey: "workStation") ?? ""
    }

    private func bundled(_ name: String) -> String {
        let value = Bundle.main.object(forInfoDictionaryKey: name) as? String ?? ""
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 어디서 받을지: 설정에 직접 넣은 키 → 잇고 서버 → (옛 빌드에 넣은) 키 → 없음
    enum Route {
        case key(String)
        case server
        case none
    }

    var subwayRoute: Route {
        let typed = seoulKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return .key(typed) }
        if Backend.base != nil { return .server }
        let built = bundled("SeoulSubwayKey")
        return built.isEmpty ? .none : .key(built)
    }

    var railRoute: Route {
        let typed = railKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return .key(typed) }
        if Backend.base != nil { return .server }
        let built = bundled("DataGoKrKey")
        return built.isEmpty ? .none : .key(built)
    }

    var subwayLive: Bool {
        if case .none = subwayRoute { return false }
        return true
    }

    var railLive: Bool {
        if case .none = railRoute { return false }
        return true
    }

    /// 설정 화면에 넣은 키가 우선이고, 없으면 빌드할 때 넣은 키를 쓴다.
    var effectiveSeoulKey: String {
        let typed = seoulKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? bundled("SeoulSubwayKey") : typed
    }

    var effectiveRailKey: String {
        let typed = railKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? bundled("DataGoKrKey") : typed
    }

    func isFavorite(lineID: String, name: String) -> Bool {
        favoriteStations.contains("\(lineID)|\(name)")
    }

    func toggleStation(lineID: String, name: String) {
        let key = "\(lineID)|\(name)"
        if let i = favoriteStations.firstIndex(of: key) {
            favoriteStations.remove(at: i)
        } else {
            favoriteStations.append(key)
        }
    }

    func remember(from: String, to: String) {
        guard !from.isEmpty, !to.isEmpty, from != to else { return }
        let key = "\(from)>\(to)"
        var list = recentRoutes.filter { $0 != key }
        list.insert(key, at: 0)
        recentRoutes = Array(list.prefix(6))
    }
}

@MainActor
final class TrainStore: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var transportMode: TransportMode = .routes
    @Published var routeRequest: RouteRequest?
    @Published var selectedLineID: String = "2" {
        didSet { UserDefaults.standard.set(selectedLineID, forKey: "selectedLine.v1") }
    }
    /// 지하철 화면에서 보는 도시
    @Published var city: String = UserDefaults.standard.string(forKey: "city.v1") ?? "서울" {
        didSet {
            UserDefaults.standard.set(city, forKey: "city.v1")
            // 도시를 바꾸면 그 도시의 첫 노선으로
            if catalog.line(selectedLineID)?.cityName != city, let first = catalog.lines(in: city).first {
                selectedLineID = first.id
            }
        }
    }
    @Published var focusedRailID: String?
    /// 탑승 안내 화면을 띄울지
    @Published var showGuide = false

    @Published private(set) var subway: [String: [SubwayTrain]] = [:]
    @Published private(set) var subwaySource: [String: DataSource] = [:]
    @Published private(set) var subwayUpdated: [String: Date] = [:]

    @Published private(set) var rail: [RailTrain] = []
    @Published private(set) var railSource: DataSource = .preview
    @Published private(set) var railLoading = false

    let catalog = SubwayCatalog.shared
    let settings: AppSettings
    private var railLoadedFor = ""
    private var inFlight = Set<String>()

    init(settings: AppSettings) {
        self.settings = settings
        rail = RailCatalog.previewTrains(day: Date())
        // 지난번에 보던 노선을 다시 연다(도시와 맞지 않으면 그 도시의 첫 노선)
        if let saved = UserDefaults.standard.string(forKey: "selectedLine.v1"), catalog.lines.contains(where: { $0.id == saved }) {
            selectedLineID = saved
        }
        if catalog.line(selectedLineID)?.cityName != city, let first = catalog.lines(in: city).first {
            selectedLineID = first.id
        }
        #if DEBUG
        // 시뮬레이터 스크린샷용 실행 인자: -screenshotTab map|subway|rail|settings -screenshotLine 1 -screenshotSheet rail
        let args = UserDefaults.standard
        switch args.string(forKey: "screenshotTab") {
        case "subway": tab = .transport; transportMode = .subway
        case "rail": tab = .transport; transportMode = .rail
        case "routes": tab = .transport; transportMode = .routes
        case "settings": tab = .settings
        default: break
        }
        if let c = args.string(forKey: "screenshotCity") { city = c }
        if let line = args.string(forKey: "screenshotLine") { selectedLineID = line }
        if ["rail", "railalarm"].contains(args.string(forKey: "screenshotSheet") ?? "") {
            let now = Date()
            // 하차 알림 화면은 아직 갈 길이 남은 열차로 찍는다.
            let alarmShot = args.string(forKey: "screenshotSheet") == "railalarm"
            focusedRailID = rail.first {
                let progress = $0.position(at: now)?.progress ?? 0
                return $0.kind == .ktx && progress > 0.4 && (!alarmShot || progress < 0.6)
            }?.id
        }
        #endif
    }

    /// 노선의 열차 위치를 새로 받는다. 여러 화면이 같은 노선을 부르므로 `minInterval` 안에 받은 적이 있으면 건너뛴다.
    func refreshSubway(_ line: SubwayLine, minInterval: TimeInterval = 0) async {
        if let last = subwayUpdated[line.id], Date().timeIntervalSince(last) < minInterval { return }
        if inFlight.contains(line.id) { return }
        inFlight.insert(line.id)
        defer { inFlight.remove(line.id) }

        let route = settings.subwayRoute
        let now = Date()
        // 시뮬레이터 화면 촬영(자동 검사)은 실시간 API를 부르지 않는다.
        // 서울시 실시간 지하철 API는 하루 1000건 한도라, 검사가 한도를 다 써 버리면 실제 사용자가 미리보기를 보게 된다.
        #if DEBUG && targetEnvironment(simulator)
        let allowLive = UserDefaults.standard.bool(forKey: "liveInSimulator")
        #else
        let allowLive = true
        #endif
        if allowLive, let liveName = line.live, settings.subwayLive {
            do {
                let list: [SubwayTrain]
                if case .key(let key) = route {
                    list = try await SubwayLiveService.fetch(lineName: liveName, key: key)
                } else {
                    list = try await SubwayLiveService.fetchFromServer(lineName: liveName)
                }
                subway[line.id] = list
                subwaySource[line.id] = .live
            } catch is CancellationError {
                return
            } catch {
                if (error as? URLError)?.code == .cancelled { return }
                subway[line.id] = SubwayEstimator.trains(line: line, at: now)
                subwaySource[line.id] = .failed(error.localizedDescription)
            }
        } else if TimetableStore.supports(line), let runs = try? await TimetableStore.shared.runs(line, at: now) {
            // 실시간이 없는 도시(부산): 시간표로 지금 위치를 계산한다
            subway[line.id] = TimetableStore.trains(line: line, runs: runs, at: now)
            subwaySource[line.id] = .timetable
        } else {
            subway[line.id] = SubwayEstimator.trains(line: line, at: now)
            subwaySource[line.id] = .preview
        }
        subwayUpdated[line.id] = now
    }

    func loadRail(force: Bool = false) async {
        let route = settings.railRoute
        var key: String?
        if case .key(let k) = route { key = k }
        let today = Date()
        let stamp = "\(KST.ymd(today))|\(key ?? (settings.railLive ? "server" : ""))"
        if !force && stamp == railLoadedFor { return }
        if railLoading { return }
        railLoading = true
        defer { railLoading = false }

        // 자정을 넘겨 달리는 열차가 빠지지 않도록 어제 출발분도 함께 둔다.
        let yesterday = today.addingTimeInterval(-86400)
        let preview = RailCatalog.previewTrains(day: yesterday) + RailCatalog.previewTrains(day: today)
        guard settings.railLive else {
            rail = preview
            railSource = .preview
            railLoadedFor = stamp
            return
        }
        do {
            rail = try await RailScheduleService.trains(day: today, key: key)
            railSource = .live
            railLoadedFor = stamp
        } catch is CancellationError {
            return
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            rail = preview
            railSource = .failed(error.localizedDescription)
            railLoadedFor = stamp
        }
    }

    /// 하차 알림용: 이 열차가 중간 역에 닿는 시각을 시간표에서 찾는다.
    func railArrival(of train: RailTrain, at stop: String) async -> RailScheduleService.StopLookup {
        guard settings.railLive else { return .unknown }
        var key: String?
        if case .key(let k) = settings.railRoute { key = k }
        return await RailScheduleService.arrival(of: train, at: stop, key: key)
    }

    func placed(_ line: SubwayLine) -> [PlacedTrain] {
        (subway[line.id] ?? []).compactMap { line.place($0) }
    }

    func line(_ id: String) -> SubwayLine? {
        catalog.lines.first { $0.id == id }
    }

    func spot(lineID: String, name: String) -> StationSpot? {
        guard let line = line(lineID) else { return nil }
        for (si, stations) in line.segments.enumerated() {
            if let i = stations.firstIndex(of: name) { return StationSpot(line: line, segment: si, index: i) }
        }
        return nil
    }

    /// 역으로 들어오는 열차를 가까운 순서로. `towardStart`는 역 목록 앞쪽으로 가는 방향.
    func arrivals(at spot: StationSpot, towardStart: Bool, limit: Int = 3) -> [Arrival] {
        let n = Double(spot.stations.count)
        let loopMain = spot.line.loop && spot.segment == 0
        let hop = RouteFinder.hopMinutes(spot.line.id)
        var out: [Arrival] = []
        for placed in placed(spot.line) where placed.segment == spot.segment && placed.towardStart == towardStart {
            var d = towardStart ? placed.row - Double(spot.index) : Double(spot.index) - placed.row
            if loopMain && d < -0.05 { d += n }
            guard d >= -0.05 else { continue }
            let stops = max(d, 0)
            out.append(Arrival(train: placed.train, stops: stops, minutes: Int((stops * hop).rounded())))
        }
        return Array(out.sorted { $0.stops < $1.stops }.prefix(limit))
    }

    /// 교통수단 탭의 길찾기로 넘어간다. 출발이 비어 있으면 내 위치에서 출발한다.
    func request(from: String, to: String) {
        routeRequest = RouteRequest(from: from, to: to)
        transportMode = .routes
        tab = .transport
    }

    func openLine(_ id: String) {
        selectedLineID = id
        transportMode = .subway
        tab = .transport
    }

    func openRail(_ id: String) {
        focusedRailID = id
        transportMode = .rail
        tab = .transport
    }
}
