import SwiftUI

@main
struct ItgoWatchApp: App {
    @StateObject private var model = WatchModel()
    @State private var path: [String] = {
        #if DEBUG
        // 시뮬레이터 스크린샷용: -watchDemoBoard 1 이면 역 화면부터 연다
        if UserDefaults.standard.bool(forKey: "watchDemoBoard") { return ["2|강남"] }
        #endif
        return []
    }()

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                HomeList()
                    .navigationDestination(for: String.self) { key in
                        BoardScreen(key: key)
                    }
            }
            .environmentObject(model)
        }
    }
}

/// 첫 화면: 진행 중인 안내·알림과 즐겨찾는 역
struct HomeList: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        List {
            if let guide = model.state.guide {
                GuideCard(guide: guide)
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.hexString(guide.colorHex).opacity(0.28))
                    )
            }
            if let rail = model.state.rail {
                RailCard(rail: rail)
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.hexString(rail.colorHex).opacity(0.32))
                    )
            }
            Section("즐겨찾는 역") {
                if model.state.favorites.isEmpty {
                    Text("아이폰 잇고에서 역에 별표를 하면 여기에 보여요.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.state.favorites, id: \.self) { key in
                    if let parts = NextTrains.split(key), let line = NextTrains.line(parts.lineID) {
                        NavigationLink(value: key) {
                            HStack(spacing: 8) {
                                LineTag(short: line.short, colorHex: line.color, size: 22)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(parts.station)
                                        .font(.system(size: 16, weight: .semibold))
                                        .lineLimit(1)
                                    Text(line.name)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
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
    }
}

struct LineTag: View {
    let short: String
    let colorHex: String
    var size: CGFloat = 22

    var body: some View {
        Text(short)
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(Color.textOn(hex: colorHex))
            .lineLimit(1)
            .padding(.horizontal, short.count > 1 ? size * 0.26 : 0)
            .frame(minWidth: size, minHeight: size)
            .background(Color.hexString(colorHex), in: Capsule())
    }
}

/// 아이폰에서 진행 중인 지하철 탑승 안내
struct GuideCard: View {
    let guide: WatchState.Guide

    private var summary: String {
        if guide.finished { return "\(guide.target)에 도착했어요" }
        if guide.remaining <= 0 { return "\(guide.target) \(guide.action)" }
        if guide.remaining == 1 { return "다음 역에서 \(guide.action)" }
        return "\(guide.target) \(guide.action)까지 \(guide.remaining)정거장"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                LineTag(short: guide.lineShort, colorHex: guide.colorHex, size: 20)
                Text(guide.label)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(guide.station)
                .font(.system(size: 22, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(summary)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(guide.remaining <= 1 && !guide.finished ? Color.yellow : Color.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            HStack(spacing: 4) {
                if let next = guide.next, !guide.finished { Text("다음 \(next)") }
                if let arrival = guide.arrival, !guide.finished {
                    Text("· \(KST.hm(arrival)) 도착").monospacedDigit()
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

/// 아이폰에서 켜 둔 기차 하차 알림
struct RailCard: View {
    let rail: WatchState.Rail

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "bell.fill").font(.system(size: 12, weight: .semibold))
                Text("\(rail.title) 하차 알림")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)
            Text("\(rail.stop)역")
                .font(.system(size: 22, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(KST.hm(rail.eta)) 도착 예정")
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
            Text("\(rail.lead)분 전과 3분 전에 알려 드려요")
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
    @State private var board: StationBoard?
    @State private var loading = false

    private var title: String { NextTrains.split(key)?.station ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let board {
                    if let message = board.message {
                        Text(message)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(board.sides.enumerated()), id: \.offset) { _, side in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(side.toward) 방면")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.hexString(board.colorHex))
                                .brightness(0.25)
                            if side.trains.isEmpty {
                                Text("열차 없음")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(Array(side.trains.enumerated()), id: \.offset) { index, train in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(train.when)
                                        .font(.system(size: index == 0 ? 22 : 16, weight: .bold, design: .rounded))
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(train.destination).font(.system(size: 12.5, weight: .medium))
                                        if index == 0 {
                                            Text(train.place).font(.system(size: 11.5)).foregroundStyle(.secondary)
                                        }
                                    }
                                    .lineLimit(1)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    HStack {
                        Text("\(KST.hm(board.updated)) 기준")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        Button {
                            Task { await load() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .disabled(loading)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle(title)
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    private func load() async {
        guard !loading, let parts = NextTrains.split(key) else { return }
        #if DEBUG
        if WatchModel.demo {
            board = NextTrains.sample
            return
        }
        #endif
        loading = true
        let result = await NextTrains.board(lineID: parts.lineID, station: parts.station)
        // 새로 받지 못했으면 앞서 받은 것을 그대로 둔다.
        if result.state != .failed || board == nil { board = result }
        loading = false
    }
}
