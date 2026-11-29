import SwiftUI

@main
struct RailNowApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var store: TrainStore
    @StateObject private var guide: RideGuide
    @StateObject private var location = LocationService()
    @StateObject private var router = WalkRouter()
    @StateObject private var railAlarm: RailAlarm
    @StateObject private var watch: WatchLink

    @MainActor
    init() {
        let settings = AppSettings()
        let store = TrainStore(settings: settings)
        let guide = RideGuide()
        guide.store = store
        _settings = StateObject(wrappedValue: settings)
        _store = StateObject(wrappedValue: store)
        _guide = StateObject(wrappedValue: guide)
        let alarm = RailAlarm()
        _railAlarm = StateObject(wrappedValue: alarm)
        _watch = StateObject(wrappedValue: WatchLink(settings: settings, guide: guide, alarm: alarm))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(guide)
                .environmentObject(location)
                .environmentObject(router)
                .environmentObject(railAlarm)
                .tint(Palette.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter

    var body: some View {
        // 시스템 탭바는 숨기고(유리 효과가 크고 화면을 가린다), 가벼운 탭바를 아래에 끼운다.
        TabView(selection: $store.tab) {
            HomeView()
                .toolbar(.hidden, for: .tabBar)
                .tag(AppTab.home)
            TransportView()
                .guidanceBar()
                .toolbar(.hidden, for: .tabBar)
                .tag(AppTab.transport)
            SettingsView(inTab: true)
                .toolbar(.hidden, for: .tabBar)
                .tag(AppTab.settings)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AppTabBar(selection: $store.tab)
        }
        .onReceive(location.$location) { here in
            guard let here else { return }
            for near in location.nearestStations(limit: 3) {
                router.update(from: here, to: near.name, coordinate: near.coordinate)
            }
            if guide.phase == .waiting, let current = guide.current, let c = current.coordinate {
                router.update(from: here, to: current.name, coordinate: c)
            }
        }
        .onReceive(guide.$phase) { phase in
            // 안내를 막 시작했을 때도 타는 역까지의 길을 바로 구한다.
            guard phase == .waiting, let here = location.location, let current = guide.current, let c = current.coordinate else { return }
            router.update(from: here, to: current.name, coordinate: c)
        }
        .fullScreenCover(isPresented: $store.showGuide) {
            GuidanceView()
        }
        .onOpenURL { url in
            // 위젯을 누르면 그 노선을 연다: itgo://line?id=2
            guard url.scheme == "itgo", url.host == "line",
                  let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "id" })?.value,
                  store.line(id) != nil else { return }
            store.openLine(id)
        }
        #if DEBUG
        .overlay {
            // 시뮬레이터 스크린샷용: -screenshotSheet widgets
            let shot = UserDefaults.standard.string(forKey: "screenshotSheet") ?? ""
            if shot == "widgets" { WidgetGallery() }
            if shot == "widgets2" { WidgetGallery(second: true) }
        }
        #endif
        #if DEBUG
        .onAppear {
            // 시뮬레이터 스크린샷용: -screenshotSheet guide | guidewait | guidebar
            let mode = UserDefaults.standard.string(forKey: "screenshotSheet") ?? ""
            if mode == "guidesim" {
                // GPS 이동 재생 시험: 성수 → 잠실(2호선 지상 구간). 위치는 시뮬레이터가 움직인다.
                if let plan = RouteFinder.shared.plan(from: "성수", to: "잠실") {
                    guide.start(plan)
                    store.showGuide = true
                }
                return
            }
                        if mode == "guidewalk" {
                // 위치가 잡힌 뒤 가장 가까운 역에서 판교까지 안내를 시작한다(걷는 길이 지도에 보이게).
                location.start()
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    guard let near = location.nearestStations(limit: 1).first,
                          let plan = RouteFinder.shared.plan(from: near.name, to: "판교") else { return }
                    guide.start(plan, walk: near, quiet: true)
                }
                return
            }
            guard mode.hasPrefix("guide"), let plan = RouteFinder.shared.plan(from: "서울", to: "판교") else { return }
            guide.start(plan, quiet: true)
            if mode == "guidedone" {
                guide.setCurrent(guide.stops.count - 1)
            } else if mode != "guidewait" {
                guide.setCurrent(5)
            }
            store.showGuide = mode != "guidebar"
        }
        #endif
    }
}
