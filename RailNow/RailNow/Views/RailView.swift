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
                // 지도: 위치 표시만. 열차 정보는 아래 목록에서 비교한다.
                map(active: active, routes: routes)

                // 종류 거르기
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        let all = store.activeRail(at: now)
                        Chip(title: "전체 \(all.count)", selected: filter == nil) { filter = nil }
                        ForEach(RailKind.allCases) { kind in
                            let n = all.filter { $0.train.kind == kind }.count
                            if n > 0 || filter == kind {
                                Chip(title: "\(kind.rawValue) \(n)", dot: kind.color, selected: filter == kind) { filter = kind }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 4)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("운행 중 \(active.count)대")
                        .font(.pre(15, .semibold))
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Spacer()
                    SourcePill(source: store.railSource, liveLabel: "오늘 시간표")
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 10)

                // 열 머리: 열차 | 구간 | 다음 역
                HStack(spacing: 0) {
                    Text("열차").frame(width: RailRow.firstColumn, alignment: .leading)
                    Text("구간 · 지금 위치")
                    Spacer()
                    Text("다음 역")
                }
                .font(.micro)
                .foregroundStyle(Palette.faint)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                Rectangle().fill(Palette.hairline).frame(height: 0.5)

                VStack(spacing: 0) {
                    if active.isEmpty {
                        Text("지금 운행 중인 기차가 없어요")
                            .font(.body15)
                            .foregroundStyle(Palette.sub)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(Array(active.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { RowDivider(inset: 16) }
                            Button {
                                selected = item.train
                            } label: {
                                RailRow(item: item, now: now)
                            }
                            .buttonStyle(RowPressStyle())
                        }
                    }
                }
            }
            .padding(.bottom, 28)
        }
    }

    private func map(active: [ActiveRail], routes: [RailRoute]) -> some View {
        Map(position: $camera) {
            ForEach(routes) { route in
                MapPolyline(coordinates: route.coordinates)
                    .stroke(route.kind.color.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(active) { item in
                Annotation(item.train.title, coordinate: item.position.coordinate, anchor: .center) {
                    Button {
                        selected = item.train
                    } label: {
                        Circle()
                            .fill(item.train.kind.color)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Palette.surface, lineWidth: 2))
                            .padding(10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: 240)
        .overlay(alignment: .bottomLeading) {
            Text("시간표로 어림한 위치")
                .font(.micro)
                .foregroundStyle(Palette.sub)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Palette.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                .padding(10)
        }
    }
}

/// 운행 정보판 한 줄: 열차(종류·번호) | 구간(출발→도착, 지금 구간) | 다음 역(남은 시간·역 이름)
struct RailRow: View {
    static let firstColumn: CGFloat = 92
    let item: ActiveRail
    let now: Date

    var body: some View {
        let train = item.train
        let pos = item.position
        let left = pos.nextTime.timeIntervalSince(now)

        HStack(alignment: .firstTextBaseline, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                KindBadge(kind: train.kind, text: train.kindName)
                Text(train.number.isEmpty ? " " : train.number)
                    .font(.num(12.5, .regular))
                    .foregroundStyle(Palette.sub)
            }
            .frame(width: Self.firstColumn, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(train.origin)
                    Text("→").foregroundStyle(Palette.faint)
                    Text(train.destination)
                }
                .font(.pre(16, .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Text("\(pos.previous) – \(pos.next) · \(KST.hm(train.arrive)) 종착")
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .lineLimit(1)
                    .monospacedDigit()
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 4) {
                Text(left < 60 ? "곧" : minutesText(left))
                    .font(.num(17, .medium))
                    .foregroundStyle(left < 120 ? Palette.accent : Palette.ink)
                Text("\(pos.next) \(KST.hm(pos.nextTime))")
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct RailTrainSheet: View {
    let train: RailTrain
    let source: DataSource

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            content(now: context.date)
        }
        .background(Palette.surface.ignoresSafeArea())
    }

    private func content(now: Date) -> some View {
        let position = train.position(at: now)
        let stops = train.stopTimes

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        KindBadge(kind: train.kind, text: train.kindName)
                        if !train.number.isEmpty {
                            Text("\(train.number) 열차")
                                .font(.pre(14, .semibold))
                                .foregroundStyle(Palette.sub)
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(train.route.name)
                            .font(.caption13)
                            .foregroundStyle(Palette.sub)
                    }
                    HStack(spacing: 10) {
                        Text(train.origin)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.faint)
                        Text(train.destination)
                    }
                    .font(.titleL)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 10)

                    Group {
                        if let position {
                            Text("\(position.next)까지 \(minutesText(position.nextTime.timeIntervalSince(now))) · \(KST.hm(position.nextTime)) 도착 예정")
                        } else if now < train.depart {
                            Text("\(KST.hm(train.depart)) 출발 예정")
                        } else {
                            Text("\(KST.hm(train.arrive)) 운행 종료")
                        }
                    }
                    .font(.body15)
                    .foregroundStyle(Palette.ink)
                    .monospacedDigit()
                    .padding(.top, 6)

                    ProgressBar(value: position?.progress ?? (now < train.depart ? 0 : 1), tint: train.kind.color, height: 3)
                        .padding(.top, 14)
                }
                .padding(.top, 28)
                .padding(.bottom, 8)

                Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.top, 16)
                VStack(spacing: 0) {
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
            return "중간 역 시각과 위치는 예상값이에요. 지연은 반영되지 않아요."
        }
        return "미리보기 열차예요"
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
                    Rectangle().fill(first ? Color.clear : tint.opacity(passed ? 1 : 0.3)).frame(width: 3)
                    Rectangle().fill(last ? Color.clear : tint.opacity(passed ? 1 : 0.3)).frame(width: 3)
                }
                Circle()
                    .fill(passed ? tint : Palette.surface)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(tint, lineWidth: 2.5))
            }
            .frame(width: 16)

            Text(stop.name)
                .font(.pre(16, first || last ? .semibold : .regular))
                .foregroundStyle(passed ? Palette.sub : Palette.ink)
            Spacer()
            Text(KST.hm(stop.time))
                .font(.num(15, .regular))
                .foregroundStyle(passed ? Palette.faint : Palette.ink)
                .monospacedDigit()
        }
        .frame(height: 44)
    }
}
