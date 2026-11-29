import SwiftUI

enum WatchRoute: Hashable {
    case board(String)
    case guide
}

@main
struct ItgoWatchApp: App {
    @StateObject private var model = WatchModel()
    @StateObject private var location = WatchLocation()
    @State private var path: [WatchRoute] = {
        switch WatchModel.demo {
        case "board": return [.board("2|강남")]
        case "guide": return [.guide]
        default: return []
        }
    }()

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                HomeList()
                    .navigationDestination(for: WatchRoute.self) { route in
                        switch route {
                        case .board(let key): BoardScreen(key: key)
                        case .guide: GuideScreen()
                        }
                    }
            }
            .environmentObject(model)
            .environmentObject(location)
        }
    }
}

/// 첫 화면: 진행 중인 안내·알림, 가까운 역, 즐겨찾는 역
struct HomeList: View {
    @EnvironmentObject private var model: WatchModel
    @EnvironmentObject private var location: WatchLocation
    @Environment(\.scenePhase) private var scenePhase

    /// 가까운 역 가운데 즐겨찾기에 없는 것만 따로 보여 준다.
    private var nearOnly: [NextTrains.Near] {
        location.nearby.filter { !model.state.favorites.contains($0.key) }
    }

    private var keys: [String] {
        var out = location.nearby.map(\.key)
        for key in model.state.favorites where !out.contains(key) { out.append(key) }
        return Array(out.prefix(8))
    }

    var body: some View {
        List {
            if let guide = model.state.guide {
                NavigationLink(value: WatchRoute.guide) {
                    GuideCard(guide: guide)
                }
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.hexString(guide.colorHex).opacity(0.34))
                )
            }
            if let rail = model.state.rail {
                RailCard(rail: rail)
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.hexString(rail.colorHex).opacity(0.4))
                    )
            }
            if !location.nearby.isEmpty {
                Section("가까운 역") {
                    ForEach(location.nearby, id: \.self) { near in
                        StationRow(key: near.key, board: model.boards[near.key], distance: near.distanceText)
                    }
                }
            }
            Section("즐겨찾는 역") {
                if model.state.favorites.isEmpty {
                    Text("아이폰 잇고에서 역에 별표를 하면 여기에 보여요.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.state.favorites, id: \.self) { key in
                    StationRow(key: key, board: model.boards[key], distance: nil)
                }
            }
            if !model.synced {
                Text("아이폰에서 잇고를 한 번 열면 즐겨찾는 역을 가져와요.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("잇고")
        .onAppear { location.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.refresh() }
        }
        .task(id: keys) {
            // 보고 있는 동안 45초마다 새로 받는다.
            while !Task.isCancelled {
                await model.refresh(keys)
                try? await Task.sleep(nanoseconds: 45_000_000_000)
            }
        }
    }
}

/// 역 한 줄: 노선 표시, 역 이름, 방향별 다음 열차 요약, 가장 먼저 오는 열차
struct StationRow: View {
    let key: String
    let board: StationBoard?
    let distance: String?

    /// 둘째 줄: 가장 먼저 오는 열차의 방향(없으면 노선 이름)
    private func detail(_ line: SubwayLine) -> String {
        var text = line.name
        if let board {
            if let toward = board.soonestToward { text = "\(toward) 방면" } else if let message = board.message { text = message }
        }
        return text
    }

    var body: some View {
        if let parts = NextTrains.split(key), let line = NextTrains.line(parts.lineID) {
            NavigationLink(value: WatchRoute.board(key)) {
                HStack(spacing: 8) {
                    BoardLineTag(short: line.short, colorHex: line.color, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(parts.station)
                                .font(.system(size: 16, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if let distance {
                                Text(distance)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                        Text(detail(line))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 2)
                    if let train = board?.soonest {
                        BoardWhen(train: train, size: 19)
                    }
                }
            }
        }
    }
}

private func guideSummary(_ guide: WatchState.Guide) -> String {
    if guide.finished { return "\(guide.target)에 도착했어요" }
    if guide.remaining <= 0 { return "\(guide.target) \(guide.action)" }
    if guide.remaining == 1 { return "다음 역에서 \(guide.action)" }
    return "\(guide.target) \(guide.action)까지 \(guide.remaining)정거장"
}

/// 아이폰에서 진행 중인 지하철 탑승 안내(첫 화면의 카드)
struct GuideCard: View {
    let guide: WatchState.Guide

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    BoardLineTag(short: guide.lineShort, colorHex: guide.colorHex, size: 19)
                    Text(guide.label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(guide.station)
                    .font(.system(size: 21, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(guideSummary(guide))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(guide.remaining <= 1 && !guide.finished ? Color.yellow : Color.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if !guide.finished {
                RemainingBadge(count: guide.remaining, colorHex: guide.colorHex, size: 40)
            }
        }
        .padding(.vertical, 4)
    }
}

/// 남은 정거장 수를 노선색 고리 안에 쓴다.
struct RemainingBadge: View {
    let count: Int
    let colorHex: String
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: size * 0.1)
            Circle().stroke(Color.hexString(colorHex), lineWidth: size * 0.1).brightness(0.15)
            VStack(spacing: -2) {
                Text("\(max(count, 0))")
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                if size > 60 {
                    Text("정거장").font(.system(size: size * 0.15, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// 탑승 안내 큰 화면
struct GuideScreen: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        ScrollView {
            if let guide = model.state.guide {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        BoardLineTag(short: guide.lineShort, colorHex: guide.colorHex, size: 20)
                        Text(guide.label)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(guide.station)
                        .font(.system(size: 28, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !guide.finished {
                        RemainingBadge(count: guide.remaining, colorHex: guide.colorHex, size: 78)
                            .padding(.vertical, 2)
                    }
                    Text(guideSummary(guide))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(guide.remaining <= 1 && !guide.finished ? Color.yellow : Color.primary)
                        .multilineTextAlignment(.center)
                    if !guide.finished {
                        VStack(spacing: 1) {
                            if let next = guide.next { Text("다음 역 \(next)") }
                            if let arrival = guide.arrival { Text("\(KST.hm(arrival)) 도착 예정").monospacedDigit() }
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .containerBackground(Color.hexString(guide.colorHex).gradient.opacity(0.45), for: .navigation)
            } else {
                Text("아이폰에서 안내를 시작하면 여기에 보여요.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 20)
            }
        }
        .navigationTitle("탑승 안내")
    }
}

/// 아이폰에서 켜 둔 기차 하차 알림
struct RailCard: View {
    let rail: WatchState.Rail

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: "bell.fill").font(.system(size: 11, weight: .semibold))
                Text("\(rail.title) 하차 알림")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(rail.stop)역")
                    .font(.system(size: 21, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Text(KST.hm(rail.eta))
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            Text("도착 \(rail.lead)분 전 · 3분 전에 알림")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 4)
    }
}

/// 역 하나의 다음 열차. 보고 있는 동안 30초마다 새로 받는다.
struct BoardScreen: View {
    let key: String
    @EnvironmentObject private var model: WatchModel

    private var parts: (lineID: String, station: String)? { NextTrains.split(key) }
    private var line: SubwayLine? { parts.flatMap { NextTrains.line($0.lineID) } }
    private var board: StationBoard? { model.boards[key] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let board {
                    if let message = board.message {
                        Text(message)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(board.sides.enumerated()), id: \.offset) { _, side in
                        SidePanel(side: side)
                    }
                    HStack {
                        Text("\(KST.hm(board.updated)) 기준")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        Button {
                            Task { await model.refresh([key], limit: 3) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 30, height: 30)
                                .background(Color.white.opacity(0.14), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 4)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                }
            }
        }
        .navigationTitle(parts?.station ?? "")
        .containerBackground(Color.hexString(line?.color ?? "#1A5FE0").gradient.opacity(0.4), for: .navigation)
        .task {
            while !Task.isCancelled {
                await model.refresh([key], limit: 3)
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }
}

/// 한 방향의 열차들
private struct SidePanel: View {
    let side: StationBoard.Side

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(side.toward) 방면")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.secondary)
            if let first = side.trains.first {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    BoardWhen(train: first, size: 28)
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(first.destination).font(.system(size: 13, weight: .semibold))
                        if !first.place.isEmpty {
                            Text(first.place).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                }
                ForEach(Array(side.trains.dropFirst().enumerated()), id: \.offset) { _, train in
                    HStack(spacing: 6) {
                        Text(train.when)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(train.number == nil ? Color.boardUrgent : Color.primary)
                        Spacer(minLength: 2)
                        Text(train.destination)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
            } else {
                Text("열차 없음")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
