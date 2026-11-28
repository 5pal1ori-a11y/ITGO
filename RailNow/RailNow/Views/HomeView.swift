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

struct HomeView: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var guide: RideGuide
    @State private var sheet: HomeSheet?

    private var favoriteSpots: [StationSpot] {
        settings.favoriteStations.compactMap { key in
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return store.spot(lineID: parts[0], name: parts[1])
        }
    }

    private var needsKey: Bool {
        settings.effectiveSeoulKey.isEmpty || settings.effectiveRailKey.isEmpty
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            content(now: context.date)
        }
        .background(Palette.background.ignoresSafeArea())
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

    private func content(now: Date) -> some View {
        let active = store.activeRail(at: now)

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topBar(now)
                Text("어디로 갈까요?")
                    .font(.pre(30, .bold))
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 22)
                searchBar
                    .padding(.top, 16)
                if !settings.recentRoutes.isEmpty {
                    recents
                        .padding(.top, 12)
                }

                if guide.isActive {
                    GuideCard { store.showGuide = true }
                        .padding(.top, 24)
                }

                SectionTitle(title: "즐겨찾는 역")
                    .padding(.top, 34)
                    .padding(.bottom, 14)
                if favoriteSpots.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("자주 타는 역을 모아 보세요")
                                .font(.pre(16, .semibold))
                                .foregroundStyle(Palette.ink)
                            Text("역 안내 화면에서 별을 누르면 여기에 열차 도착 정보가 나와요.")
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

                SectionTitle(title: "달리는 기차", trailing: "전체 보기") { store.tab = .rail }
                    .padding(.top, 36)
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
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
    }

    private func topBar(_ now: Date) -> some View {
        HStack(spacing: 8) {
            Image("LogoMark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 17)
                .foregroundStyle(Palette.accent)
            Text("잇고")
                .font(.pre(19, .bold))
                .foregroundStyle(Palette.ink)
            Spacer()
            Text(KST.day(now))
                .font(.pre(13, .medium))
                .foregroundStyle(Palette.sub)
            CircleButton(icon: "gearshape.fill", tint: Palette.sub, label: "설정") {
                store.showSettings = true
            }
        }
        .padding(.top, 8)
    }

    private var searchBar: some View {
        Button {
            sheet = .route(from: "", to: "", askDestination: true)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Palette.accent)
                Text("도착역 검색")
                    .font(.pre(17, .semibold))
                    .foregroundStyle(Palette.faint)
                Spacer()
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.horizontal, 20)
            .frame(height: 62)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 16, y: 6)
        }
        .buttonStyle(PressStyle(scale: 0.98))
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
                                Text("\(parts[0]) → \(parts[1])")
                                    .font(.pre(14, .semibold))
                                    .foregroundStyle(Palette.ink)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 38)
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
                        Text(kind.rawValue)
                            .font(.pre(13.5, .semibold))
                            .foregroundStyle(Palette.sub)
                        Text("\(count)")
                            .font(.pre(13.5, .bold))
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
                    Text(settings.effectiveSeoulKey.isEmpty ? "지금은 미리보기 데이터예요" : "기차는 미리보기 데이터예요")
                        .font(.pre(14.5, .semibold))
                        .foregroundStyle(Palette.ink)
                    Text("설정에서 공공데이터 인증키를 넣으면 실제 정보로 바뀌어요.")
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
                    DirectionLine(title: "\(upNext) 방면", arrivals: up, loading: source == nil)
                }
                if spot.upNext != nil && spot.downNext != nil {
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 2)
                }
                if let downNext = spot.downNext {
                    DirectionLine(title: "\(downNext) 방면", arrivals: down, loading: source == nil)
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
                Text(loading ? "불러오는 중" : "운행 정보 없음")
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
