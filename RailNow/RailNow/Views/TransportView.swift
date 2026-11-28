import SwiftUI

/// 교통수단 탭: 위쪽에서 길찾기 · 지하철 · 기차를 고른다.
struct TransportView: View {
    @EnvironmentObject private var store: TrainStore

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                mode("길찾기", icon: "arrow.triangle.turn.up.right.diamond.fill", .routes)
                mode("지하철", icon: "tram.fill", .subway)
                mode("기차", icon: "train.side.front.car", .rail)
            }
            .padding(4)
            .background(Palette.raised, in: Capsule())
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(Palette.background)

            switch store.transportMode {
            case .routes: RoutesPane()
            case .subway: SubwayView()
            case .rail: RailView()
            }
        }
        .background(Palette.background.ignoresSafeArea())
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
            .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 4, y: 1)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(to.isEmpty ? "어디로 가세요?" : "\(to)까지 가는 길")
                    .font(.pre(28, .bold))
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 6)
                Text(to.isEmpty ? "내리는 역만 고르면 시간, 요금, 갈아타는 횟수를 따져 길을 골라 드려요." : "시간, 요금, 갈아타는 횟수, 걷는 시간을 비교해서 골랐어요.")
                    .font(.pre(14.5))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 6)

                fields
                    .padding(.top, 18)

                if to.isEmpty {
                    suggestions
                } else {
                    results
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .background(Palette.background)
        .onAppear {
            location.start()
            consumeRequest()
        }
        .onChange(of: store.routeRequest) { _, _ in consumeRequest() }
        .sheet(item: $picking) { slot in
            StationSearchSheet(title: slot == .from ? "어느 역에서 타세요?" : "어느 역에서 내리세요?") { name in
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
                fieldRow(dot: Palette.live, label: "타는 곳", value: fromLabel, isHere: from.isEmpty) { picking = .from }
                Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 46)
                fieldRow(dot: Palette.accent, label: "내리는 역", value: to.isEmpty ? "눌러서 고르기" : to, isHere: false, empty: to.isEmpty) { picking = .to }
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
                    .frame(width: 58, alignment: .leading)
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
            SectionTitle(title: "이런 곳은 어때요?")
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
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            Card {
                Text("홈 화면에서 집과 회사 역을 정해 두면 여기에서 바로 고를 수 있어요.")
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
                    Text(location.denied ? "위치를 쓸 수 없어요" : "지금 계신 곳을 찾고 있어요")
                        .font(.pre(16, .bold))
                        .foregroundStyle(Palette.ink)
                    Text(location.denied ? "타는 곳을 눌러 타는 역을 직접 골라 주세요." : "잠시만 기다리시거나, 타는 곳을 눌러 역을 직접 골라 주세요.")
                        .font(.pre(14))
                        .foregroundStyle(Palette.sub)
                }
            }
            .padding(.top, 20)
        } else if list.isEmpty {
            Card {
                Text("두 곳을 잇는 길을 찾지 못했어요. 다른 역을 골라 주세요.")
                    .font(.pre(15))
                    .foregroundStyle(Palette.sub)
            }
            .padding(.top, 20)
        } else {
            SectionTitle(title: "추천하는 길 \(list.count)가지")
                .padding(.top, 28)
                .padding(.bottom, 12)
            VStack(spacing: 12) {
                ForEach(list) { option in
                    RouteOptionCard(option: option) { detail = option } onStart: { start(option) }
                }
            }
            Text("시간은 역 사이 평균 시간과 갈아타는 시간(4분)으로, 요금은 교통카드 성인 기준 거리 요금으로 어림한 값이에요. 실제 시간표와 요금은 다를 수 있어요. 걷는 시간은 Apple 지도 도보 길을 받으면 그 값을 쓰고, 못 받으면 직선 거리로 계산해요.")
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
                        Text("약 \(option.fareText) · 갈아타기 \(option.plan.transfers)번")
                            .font(.pre(12.5, .semibold))
                            .foregroundStyle(Palette.sub)
                    }
                }
                TimeBar(option: option)
                steps
                Text(option.reason)
                    .font(.pre(13, .medium))
                    .foregroundStyle(Palette.sub)
                HStack(spacing: 10) {
                    Button(action: onDetail) {
                        Text("자세히 보기")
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
                            Text("이 길로 안내받기").font(.pre(15, .bold))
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
                        Text("\(leg.from)에서 \(leg.hops)역")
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

/// 걷기와 노선별 시간을 길이로 보여 주는 막대.
private struct TimeBar: View {
    let option: RouteOption

    var body: some View {
        GeometryReader { geo in
            let total = CGFloat(max(option.totalMinutes, 1))
            let gaps = CGFloat(option.plan.legs.count + (option.walkMinutes > 0 ? 1 : 0) - 1) * 3
            let usable = max(geo.size.width - gaps, 10)
            HStack(spacing: 3) {
                if option.walkMinutes > 0 {
                    Capsule()
                        .fill(Palette.faint.opacity(0.6))
                        .frame(width: max(8, usable * CGFloat(option.walkMinutes) / total))
                }
                ForEach(option.plan.legs) { leg in
                    Capsule()
                        .fill(Color(hex: leg.line.color))
                        .frame(width: max(8, usable * CGFloat(leg.minutes + 4) / total))
                }
            }
        }
        .frame(height: 8)
    }
}

/// 추천 경로를 역별로 자세히.
struct RouteDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let option: RouteOption
    let from: String
    let to: String
    let onStart: () -> Void

    var body: some View {
        let now = Date()
        var clock = now.addingTimeInterval(Double(option.walkMinutes) * 60)
        var times: [(Date, Date)] = []
        for leg in option.plan.legs {
            let end = clock.addingTimeInterval(Double(leg.minutes) * 60)
            times.append((clock, end))
            clock = end.addingTimeInterval(RouteFinder.transferMinutes * 60)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: "\(from == RouteSheet.here ? "여기" : from)에서 \(to)까지") { dismiss() }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(option.totalMinutes)분")
                        .font(.pre(30, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("약 \(option.fareText) · 갈아타기 \(option.plan.transfers)번 · 약 \(String(format: "%.1f", option.km))km")
                        .font(.pre(13.5, .semibold))
                        .foregroundStyle(Palette.sub)
                }
                .padding(.bottom, 14)

                Card {
                    VStack(alignment: .leading, spacing: 0) {
                        if let walk = option.walk {
                            WalkRow(name: walk.name, minutes: option.walkMinutes, distance: walk.distanceText, start: now)
                        }
                        ForEach(option.plan.legs) { leg in
                            if leg.id > 0 {
                                HStack(spacing: 12) {
                                    VStack(spacing: 3) {
                                        ForEach(0..<3, id: \.self) { _ in
                                            Circle().fill(Palette.faint).frame(width: 3, height: 3)
                                        }
                                    }
                                    .frame(width: 40)
                                    Image(systemName: "figure.walk")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(Palette.sub)
                                    Text("걸어서 갈아타요 · 약 \(Int(RouteFinder.transferMinutes))분")
                                        .font(.pre(13, .semibold))
                                        .foregroundStyle(Palette.sub)
                                }
                                .frame(height: 38)
                            }
                            LegView(leg: leg, depart: times[leg.id].0, arrive: times[leg.id].1)
                        }
                    }
                }

                PrimaryButton(title: "이 길로 안내받기", icon: "location.north.line.fill", action: onStart)
                    .padding(.top, 18)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
        .background(Palette.background.ignoresSafeArea())
    }
}

extension RouteOption: Hashable {
    static func == (a: RouteOption, b: RouteOption) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
