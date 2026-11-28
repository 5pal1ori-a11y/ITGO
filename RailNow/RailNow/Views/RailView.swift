import MapKit
import SwiftUI

struct ActiveRail: Identifiable {
    let train: RailTrain
    let position: RailPosition

    var id: String { train.id }
}

extension TrainStore {
    /// 지금 달리고 있는 열차와 추정 위치. 다음 역에 빨리 닿는 순서.
    func activeRail(at now: Date, kind: RailKind? = nil) -> [ActiveRail] {
        var out: [ActiveRail] = []
        for train in rail {
            if let kind, train.kind != kind { continue }
            if let position = train.position(at: now) {
                out.append(ActiveRail(train: train, position: position))
            }
        }
        return out.sorted { $0.position.nextTime < $1.position.nextTime }
    }
}

struct RailView: View {
    @EnvironmentObject private var store: TrainStore
    @State private var filter: RailKind?
    @State private var camera: MapCameraPosition = .region(RailCatalog.koreaRegion)
    @State private var selected: RailTrain?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            content(now: context.date)
        }
        .background(Palette.background.ignoresSafeArea())
        .task { await store.loadRail() }
        .onAppear { openFocused() }
        .onChange(of: store.focusedRailID) { _, _ in openFocused() }
        .sheet(item: $selected) { train in
            RailTrainSheet(train: train, source: store.railSource)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func openFocused() {
        guard let id = store.focusedRailID else { return }
        store.focusedRailID = nil
        if let train = store.rail.first(where: { $0.id == id }) {
            selected = train
        }
    }

    private func content(now: Date) -> some View {
        let active = store.activeRail(at: now, kind: filter)
        let routes = RailCatalog.routes.filter { filter == nil || $0.kind == filter }

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: "기차") {
                    SourcePill(source: store.railSource, liveLabel: "오늘 시간표")
                }
                .padding(.horizontal, -20)

                map(active: active, routes: routes)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(title: "전체", selected: filter == nil) { filter = nil }
                        ForEach(RailKind.allCases) { kind in
                            Chip(title: kind.rawValue, dot: kind.color, selected: filter == kind) { filter = kind }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.horizontal, -20)
                .padding(.top, 16)

                SectionTitle(title: "지금 달리고 있는 기차", trailing: "\(active.count)대")
                    .padding(.top, 26)
                    .padding(.bottom, 12)

                if active.isEmpty {
                    Card {
                        Text("지금은 달리고 있는 기차가 없어요")
                            .font(.pre(15))
                            .foregroundStyle(Palette.sub)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                }
                LazyVStack(spacing: 10) {
                    ForEach(active) { item in
                        Button {
                            selected = item.train
                        } label: {
                            RailRow(item: item, now: now)
                        }
                        .buttonStyle(PressStyle(scale: 0.98))
                    }
                }

                Text("KTX·SRT·ITX-새마을·무궁화호는 열차 좌표가 공개되지 않아 시간표로 위치를 계산해요. 지연은 반영되지 않아요.")
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
                    .lineSpacing(3)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 36)
        }
    }

    private func map(active: [ActiveRail], routes: [RailRoute]) -> some View {
        Map(position: $camera) {
            ForEach(routes) { route in
                MapPolyline(coordinates: route.coordinates)
                    .stroke(route.kind.color.opacity(0.8), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(active) { item in
                Annotation(item.train.title, coordinate: item.position.coordinate, anchor: .center) {
                    Button {
                        selected = item.train
                    } label: {
                        Circle()
                            .fill(item.train.kind.color)
                            .frame(width: 13, height: 13)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                            .shadow(color: item.train.kind.color.opacity(0.6), radius: 5)
                            .padding(8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            Text("위치는 시간표로 계산한 추정값")
                .font(.pre(12, .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .padding(12)
        }
    }
}

/// 달리는 열차 카드.
struct RailRow: View {
    let item: ActiveRail
    let now: Date

    var body: some View {
        let train = item.train
        let pos = item.position
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    KindBadge(kind: train.kind, text: train.kindName)
                    if !train.number.isEmpty {
                        Text(train.number)
                            .font(.pre(13.5, .semibold))
                            .foregroundStyle(Palette.sub)
                            .monospacedDigit()
                    }
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(pos.next)까지")
                            .font(.pre(13, .semibold))
                            .foregroundStyle(Palette.sub)
                            .lineLimit(1)
                        Text(pos.nextTime.timeIntervalSince(now) < 60 ? "곧 도착" : minutesText(pos.nextTime.timeIntervalSince(now)))
                            .font(.pre(16, .bold))
                            .foregroundStyle(Palette.accent)
                            .monospacedDigit()
                    }
                }
                HStack(spacing: 8) {
                    Text(train.origin)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(Palette.faint)
                    Text(train.destination)
                    Spacer()
                }
                .font(.pre(19, .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)

                VStack(spacing: 6) {
                    ProgressBar(value: pos.progress, tint: train.kind.color)
                    HStack {
                        Text("\(pos.previous)와 \(pos.next) 사이를 달리는 중")
                        Spacer()
                        Text("\(KST.hm(train.arrive)) 종착")
                            .monospacedDigit()
                    }
                    .font(.pre(12.5, .medium))
                    .foregroundStyle(Palette.sub)
                }
            }
        }
    }
}

struct RailTrainSheet: View {
    let train: RailTrain
    let source: DataSource

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            content(now: context.date)
        }
        .background(Palette.background.ignoresSafeArea())
    }

    private func content(now: Date) -> some View {
        let position = train.position(at: now)
        let stops = train.stopTimes

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text(train.kindName)
                            .font(.pre(13, .bold))
                            .foregroundStyle(train.kind.color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.white, in: Capsule())
                        if !train.number.isEmpty {
                            Text("\(train.number) 열차")
                                .font(.pre(14, .semibold))
                                .foregroundStyle(.white.opacity(0.8))
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(train.route.name)
                            .font(.pre(13, .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    HStack(spacing: 10) {
                        Text(train.origin)
                        Image(systemName: "arrow.right").font(.system(size: 18, weight: .heavy))
                        Text(train.destination)
                    }
                    .font(.pre(30, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 16)

                    Group {
                        if let position {
                            Text("\(position.next)까지 \(minutesText(position.nextTime.timeIntervalSince(now))) · \(KST.hm(position.nextTime)) 도착 예정")
                        } else if now < train.depart {
                            Text("\(KST.hm(train.depart)) 출발 예정")
                        } else {
                            Text("\(KST.hm(train.arrive)) 운행 종료")
                        }
                    }
                    .font(.pre(15.5, .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .monospacedDigit()
                    .padding(.top, 8)

                    ProgressBar(value: position?.progress ?? (now < train.depart ? 0 : 1), tint: .white, track: .white.opacity(0.25), height: 5)
                        .padding(.top, 18)
                }
                .padding(22)
                .background(train.kind.color, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .padding(.top, 28)

                Card(padding: 18) {
                    VStack(spacing: 0) {
                        ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                            StopRow(
                                stop: stop,
                                tint: train.kind.color,
                                passed: stop.time <= now,
                                first: index == 0,
                                last: index == stops.count - 1
                            )
                        }
                    }
                }
                .padding(.top, 14)

                Text(note)
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
                    .lineSpacing(3)
                    .padding(.top, 16)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
    }

    private var note: String {
        if train.scheduled {
            return "출발·종착 시각은 공공데이터포털(국토교통부 TAGO) 시간표이고, 중간 역 시각과 현재 위치는 구간 비율로 계산한 추정값이에요. 지연은 반영되지 않으니 타기 전에 운영사 안내를 확인하세요."
        }
        return "인증키가 없어 배차 간격으로 만든 미리보기 열차예요. 실제 시간표와 달라요."
    }
}

private struct StopRow: View {
    let stop: RailStopTime
    let tint: Color
    let passed: Bool
    let first: Bool
    let last: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(first ? Color.clear : tint.opacity(passed ? 1 : 0.3)).frame(width: 4)
                    Rectangle().fill(last ? Color.clear : tint.opacity(passed ? 1 : 0.3)).frame(width: 4)
                }
                Circle()
                    .fill(passed ? tint : Palette.surface)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(tint, lineWidth: 3))
            }
            .frame(width: 16)

            Text(stop.name)
                .font(.pre(16, first || last ? .bold : .medium))
                .foregroundStyle(passed ? Palette.sub : Palette.ink)
            Spacer()
            Text(KST.hm(stop.time))
                .font(.pre(15, .semibold))
                .foregroundStyle(passed ? Palette.faint : Palette.ink)
                .monospacedDigit()
        }
        .frame(height: 46)
    }
}
