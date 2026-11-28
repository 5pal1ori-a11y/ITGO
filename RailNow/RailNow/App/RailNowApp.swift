import SwiftUI

@main
struct RailNowApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var store: TrainStore
    @StateObject private var guide: RideGuide
    @StateObject private var location = LocationService()
    @StateObject private var router = WalkRouter()

    @MainActor
    init() {
        let settings = AppSettings()
        let store = TrainStore(settings: settings)
        let guide = RideGuide()
        guide.store = store
        _settings = StateObject(wrappedValue: settings)
        _store = StateObject(wrappedValue: store)
        _guide = StateObject(wrappedValue: guide)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(guide)
                .environmentObject(location)
                .environmentObject(router)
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
        TabView(selection: $store.tab) {
            HomeView()
                .tabItem { Label("홈", systemImage: "map.fill") }
                .tag(AppTab.home)
            SubwayView()
                .guidanceBar()
                .tabItem { Label("지하철", systemImage: "tram.fill") }
                .tag(AppTab.subway)
            RailView()
                .guidanceBar()
                .tabItem { Label("기차", systemImage: "train.side.front.car") }
                .tag(AppTab.rail)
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
        .sheet(isPresented: $store.showGuide) {
            GuidanceView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $store.showSettings) {
            SettingsView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        #if DEBUG
        .onAppear {
            // 시뮬레이터 스크린샷용: -screenshotSheet guide | guidewait | guidebar
            let mode = UserDefaults.standard.string(forKey: "screenshotSheet") ?? ""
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
            if mode != "guidewait" { guide.setCurrent(5) }
            store.showGuide = mode != "guidebar"
        }
        #endif
    }
}
