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
    @EnvironmentObject private var alarm: RailAlarm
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
                .presentationDetents(sheetDetents)
                .presentationDragIndicator(.visible)
        }
    }

    private var sheetDetents: Set<PresentationDetent> {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "screenshotSheet") == "railalarm" { return [.large] }
        #endif
        return [.medium, .large]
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

                if let plan = alarm.plan {
                    alarmBar(plan)
                }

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

    /// 켜 둔 하차 알림. 누르면 그 열차를 연다.
    private func alarmBar(_ plan: RailAlarm.Plan) -> some View {
        Button {
            if let train = store.rail.first(where: { $0.id == plan.trainID }) { selected = train }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(plan.stop)역 하차 알림")
                        .font(.pre(15, .semibold))
                        .foregroundStyle(Palette.ink)
                    Text("\(plan.title) · \(KST.hm(plan.eta)) 도착 예정")
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.stop)역 하차 알림 켜짐, \(plan.title)")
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

    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var alarm: RailAlarm
    @Environment(\.scenePhase) private var scenePhase
    /// 시간표에서 도착 시각을 찾는 중인 역
    @State private var busy: String?
    /// 이 열차가 서지 않는 것으로 보이는 역(그래도 켤지 묻는다)
    @State private var doubt: RailStopTime?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            content(now: context.date)
        }
        .background(Palette.surface.ignoresSafeArea())
        .onAppear {
            alarm.refreshPermissions()
            #if DEBUG
            // 시뮬레이터 스크린샷용: -screenshotSheet railalarm
            if UserDefaults.standard.string(forKey: "screenshotSheet") == "railalarm",
               let stop = train.stopTimes.first(where: { $0.time > Date().addingTimeInterval(600) }) {
                alarm.showPreview(train: train, stop: stop)
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { alarm.refreshPermissions() }
        }
        .alert(
            "\(doubt?.name ?? "")역에 서지 않는 열차 같아요",
            isPresented: Binding(get: { doubt != nil }, set: { if !$0 { doubt = nil } })
        ) {
            Button("그래도 켜기") {
                if let stop = doubt { alarm.start(train: train, stop: stop, scheduled: stop.time, exact: false) }
                doubt = nil
            }
            Button("취소", role: .cancel) { doubt = nil }
        } message: {
            Text("오늘 시간표에서 이 열차의 정차 기록을 찾지 못했어요. 승차권의 도착역을 확인해 주세요.")
        }
    }

    /// 하차 알림을 걸 수 있는 열차인지. 미리보기 열차는 실제 시간표가 아니라서 걸지 않는다.
    private var canAlarm: Bool {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "screenshotSheet") == "railalarm" { return true }
        #endif
        return train.scheduled
    }

    private func toggle(_ stop: RailStopTime, last: Bool) {
        if alarm.isOn(train, stop: stop.name) {
            alarm.stop()
            return
        }
        guard busy == nil else { return }
        if last {
            alarm.start(train: train, stop: stop, scheduled: train.arrive, exact: true)
            return
        }
        busy = stop.name
        Task {
            let found = await store.railArrival(of: train, at: stop.name)
            busy = nil
            switch found {
            case .time(let time):
                alarm.start(train: train, stop: stop, scheduled: time, exact: true)
            case .notStopping:
                doubt = stop
            case .unknown:
                alarm.start(train: train, stop: stop, scheduled: stop.time, exact: false)
            }
        }
    }

    private func bell(for stop: RailStopTime, index: Int, now: Date) -> StopRow.Bell? {
        guard canAlarm, index > 0, stop.time > now else { return nil }
        if busy == stop.name { return .busy }
        return alarm.isOn(train, stop: stop.name) ? .on : .off
    }

    /// 하차 알림 안내·상태
    @ViewBuilder
    private var alarmSection: some View {
        if let plan = alarm.plan, plan.trainID == train.id {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(plan.stop)역 하차 알림")
                            .font(.pre(16, .semibold))
                            .foregroundStyle(Palette.ink)
                        Text("\(KST.hm(plan.eta)) 도착 예정 · \(basisText(plan))")
                            .font(.caption13)
                            .foregroundStyle(Palette.sub)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    Button("끄기") { alarm.stop() }
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.accent)
                }

                HStack(spacing: 6) {
                    ForEach(RailAlarm.leads, id: \.self) { minutes in
                        let on = alarm.lead == minutes
                        Button {
                            alarm.lead = minutes
                        } label: {
                            Text("\(minutes)분 전")
                                .font(.pre(13.5, on ? .semibold : .regular))
                                .foregroundStyle(on ? Palette.background : Palette.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(on ? Palette.ink : Palette.surface, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sensoryFeedback(.selection, trigger: alarm.lead)

                Text("도착 \(alarm.lead)분 전과 3분 전에 알려 드려요. 화면을 꺼도 울려요.")
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)

                if alarm.notificationsOff {
                    warning("알림이 꺼져 있어 울리지 않아요.", action: "설정 열기")
                } else if alarm.locationOff {
                    warning("위치를 쓸 수 없어 시간표 시각으로만 알려 드려요. 열차가 늦으면 일찍 울릴 수 있어요.", action: "설정 열기")
                }
            }
            .padding(14)
            .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        } else if canAlarm {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "bell")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.sub)
                Text(alarm.isActive
                     ? "다른 열차에 하차 알림이 켜져 있어요. 여기서 내릴 역의 종을 누르면 이 열차로 바뀌어요."
                     : "내릴 역의 종을 누르면 도착하기 전에 알려 드려요.")
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .lineSpacing(2)
            }
        }
    }

    private func basisText(_ plan: RailAlarm.Plan) -> String {
        if alarm.basis == .gps { return "지금 위치로 고친 시각" }
        return plan.exact ? "시간표 기준" : "어림한 시각"
    }

    private func warning(_ text: String, action: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.error)
            Text(text)
                .font(.caption13)
                .foregroundStyle(Palette.ink)
                .lineSpacing(2)
            Spacer(minLength: 6)
            Button(action) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.pre(13, .semibold))
            .foregroundStyle(Palette.accent)
        }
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
                            .font(.system(size: 16, weight: .medium))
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

                alarmSection
                    .padding(.top, 14)

                Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.top, 16)
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                            let isLast = index == stops.count - 1
                            StopRow(
                                stop: stop,
                                tint: train.kind.color,
                                passed: stop.time <= now,
                                first: index == 0,
                                last: isLast,
                                bell: bell(for: stop, index: index, now: now),
                                reserveBell: canAlarm,
                                action: { toggle(stop, last: isLast) }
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
            return "중간 역 시각과 위치는 예상값이에요. 지연은 반영되지 않아요. 하차 알림은 참고용이니 안내 방송도 함께 확인해 주세요."
        }
        return "미리보기 열차예요. 실제 시간표가 아니라서 하차 알림은 쓸 수 없어요."
    }
}

private struct StopRow: View {
    enum Bell {
        case off, on, busy
    }

    let stop: RailStopTime
    let tint: Color
    let passed: Bool
    let first: Bool
    let last: Bool
    /// 하차 알림 종. nil이면 종을 보이지 않는다(출발역, 이미 지난 역).
    var bell: Bell? = nil
    /// 종이 없는 줄도 시각이 같은 자리에 오도록 칸을 비워 둔다.
    var reserveBell = false
    var action: () -> Void = {}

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
            if let bell {
                Button(action: action) {
                    Group {
                        if bell == .busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: bell == .on ? "bell.fill" : "bell")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(bell == .on ? Palette.accent : Palette.faint)
                        }
                    }
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .light), trigger: bell == .on)
                .accessibilityLabel(bell == .on ? "\(stop.name)역 하차 알림 끄기" : "\(stop.name)역 하차 알림 켜기")
            } else if reserveBell {
                Color.clear.frame(width: 40, height: 44)
            }
        }
        .frame(height: 44)
    }
}
