import SwiftUI

// MARK: - 역 안내

struct StationSheet: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    let line: SubwayLine
    let segment: Int
    let index: Int
    /// (역 이름, 출발역으로 쓸지)
    let onRoute: (String, Bool) -> Void

    var body: some View {
        let spot = StationSpot(line: line, segment: segment, index: index)
        let others = (RouteFinder.shared.stationLines[spot.name] ?? []).filter { $0.id != line.id }
        let source = store.subwaySource[line.id] ?? .preview
        let favorite = settings.isFavorite(lineID: line.id, name: spot.name)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    LineBadge(line: line, size: 26)
                    ForEach(others) { other in
                        LineBadge(line: other, size: 26)
                    }
                    Spacer()
                    SourcePill(source: source)
                    CircleButton(
                        icon: favorite ? "star.fill" : "star",
                        tint: favorite ? Palette.star : Palette.sub,
                        fill: Palette.surface,
                        label: favorite ? "즐겨찾기 해제" : "즐겨찾기 추가"
                    ) {
                        settings.toggleStation(lineID: line.id, name: spot.name)
                    }
                }
                .padding(.top, 26)

                StationSign(line: line, name: spot.name, before: spot.upNext, after: spot.downNext)
                    .padding(.top, 20)
                    .padding(.bottom, 24)

                VStack(spacing: 12) {
                    if let up = spot.upNext {
                        DirectionCard(title: "\(up) 쪽으로 가는 열차", icon: "arrow.left", arrivals: store.arrivals(at: spot, towardStart: true))
                    }
                    if let down = spot.downNext {
                        DirectionCard(title: "\(down) 쪽으로 가는 열차", icon: "arrow.right", arrivals: store.arrivals(at: spot, towardStart: false))
                    }
                }

                HStack(spacing: 10) {
                    SecondaryButton(title: "이 역에서 타기") { onRoute(spot.name, true) }
                    PrimaryButton(title: "이 역까지 가기") { onRoute(spot.name, false) }
                }
                .padding(.top, 20)

                Text(source.isLive
                     ? "남은 시간은 열차 위치에 역 사이 평균 시간을 곱한 추정값이에요."
                     : "미리보기 데이터라 실제 열차 위치와 달라요.")
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 16)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
        .background(Palette.background.ignoresSafeArea())
        .task(id: line.id) {
            while !Task.isCancelled {
                await store.refreshSubway(line, minInterval: 15)
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }
}

/// 승강장 역명판처럼 이전 역과 다음 역 사이에 지금 역을 크게 둔다.
struct StationSign: View {
    let line: SubwayLine
    let name: String
    let before: String?
    let after: String?

    var body: some View {
        let tint = Color(hex: line.color)
        let ink = Color.onColor(hex: line.color)
        ZStack {
            HStack(spacing: 4) {
                if let before {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .heavy))
                    Text(before).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 150)
                if let after {
                    Text(after).lineLimit(1).minimumScaleFactor(0.6)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy))
                }
            }
            .font(.pre(13.5, .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(tint, in: Capsule())

            Text(name)
                .font(.pre(24, .bold))
                .foregroundStyle(Color(hex: "#14161A"))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 20)
                .frame(minWidth: 130, maxWidth: 180)
                .frame(height: 66)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().stroke(tint, lineWidth: 6))
        }
    }
}

private struct DirectionCard: View {
    let title: String
    let icon: String
    let arrivals: [Arrival]

    var body: some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: icon).font(.system(size: 11, weight: .heavy))
                    Text(title).font(.pre(14.5, .bold))
                }
                .foregroundStyle(Palette.sub)
                .padding(.bottom, 6)

                if arrivals.isEmpty {
                    Text("지금은 이쪽으로 들어오는 열차가 없어요")
                        .font(.pre(15))
                        .foregroundStyle(Palette.faint)
                        .padding(.vertical, 10)
                }
                ForEach(Array(arrivals.enumerated()), id: \.offset) { order, item in
                    if order > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.whereText)
                                .font(.pre(order == 0 ? 17 : 15, order == 0 ? .bold : .semibold))
                                .foregroundStyle(order == 0 ? Palette.ink : Palette.sub)
                            Text(detail(item))
                                .font(.pre(12.5))
                                .foregroundStyle(Palette.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(item.whenText)
                            .font(.pre(order == 0 ? 22 : 16, .bold))
                            .foregroundStyle(order == 0 ? Palette.accent : Palette.sub)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 11)
                }
            }
        }
    }

    private func detail(_ item: Arrival) -> String {
        var parts: [String] = []
        if !item.destinationText.isEmpty { parts.append(item.destinationText) }
        if item.train.express { parts.append("급행") }
        if item.train.lastCar { parts.append("막차") }
        parts.append("지금 \(SubwayLine.normalize(item.train.station))")
        return parts.joined(separator: " · ")
    }
}

// MARK: - 경로 찾기

struct RouteSheet: View {
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State var from: String
    @State var to: String
    var askDestinationFirst = false
    @State private var picking: Slot?
    @State private var query = ""
    @FocusState private var searching: Bool

    private enum Slot {
        case from, to
    }

    private let finder = RouteFinder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeader(title: "어디서 어디까지 가세요?") { dismiss() }
            fields

            if picking != nil {
                picker
            } else if from.isEmpty || to.isEmpty {
                hint("타는 역과 내리는 역을 골라 주시면\n가는 길을 알려 드릴게요")
            } else if let plan = finder.plan(from: from, to: to) {
                result(plan)
            } else {
                hint(from == to ? "타는 역과 내리는 역이 같아요" : "두 역을 잇는 길을 찾지 못했어요")
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.background.ignoresSafeArea())
        .onAppear {
            if askDestinationFirst && to.isEmpty {
                pick(.to)
            } else if from.isEmpty {
                pick(.from)
            } else if to.isEmpty {
                pick(.to)
            }
        }
        .onChange(of: picking == nil) { _, closed in
            if closed { settings.remember(from: from, to: to) }
        }
    }

    private func pick(_ slot: Slot) {
        picking = slot
        query = ""
        searching = true
    }

    private var fields: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                field(label: "타는 역", value: from, tint: Palette.live, active: picking == .from) { pick(.from) }
                Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 46)
                field(label: "내리는 역", value: to, tint: Palette.accent, active: picking == .to) { pick(.to) }
            }
            Button {
                let old = from
                from = to
                to = old
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Palette.sub)
                    .frame(width: 40, height: 40)
                    .background(Palette.raised, in: Circle())
            }
            .buttonStyle(PressStyle(scale: 0.9))
            .padding(.trailing, 12)
            .accessibilityLabel("출발역과 도착역 바꾸기")
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func field(label: String, value: String, tint: Color, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle().stroke(tint, lineWidth: 3.5).frame(width: 12, height: 12)
                    .padding(.leading, 4)
                Text(label)
                    .font(.pre(14, .semibold))
                    .foregroundStyle(Palette.sub)
                Text(value.isEmpty ? "눌러서 고르기" : value)
                    .font(.pre(17, .bold))
                    .foregroundStyle(value.isEmpty ? Palette.faint : Palette.ink)
                Spacer()
                if active {
                    Capsule().fill(Palette.accent).frame(width: 4, height: 18)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var picker: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Palette.sub)
                TextField(picking == .from ? "어느 역에서 타세요?" : "어느 역에서 내리세요?", text: $query)
                    .font(.pre(16, .medium))
                    .foregroundStyle(Palette.ink)
                    .autocorrectionDisabled()
                    .focused($searching)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 14)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(finder.search(query).prefix(60)), id: \.self) { name in
                        Button {
                            if picking == .from { from = name } else { to = name }
                            searching = false
                            if from.isEmpty { pick(.from) } else if to.isEmpty { pick(.to) } else { picking = nil }
                        } label: {
                            StationListRow(name: name)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.pre(15))
            .foregroundStyle(Palette.sub)
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
    }

    /// 지금 출발한다고 볼 때 구간마다 타는 시각과 내리는 시각(추정).
    private func legTimes(_ plan: RoutePlan, start: Date) -> [(Date, Date)] {
        var out: [(Date, Date)] = []
        var clock = start
        for leg in plan.legs {
            let arrive = clock.addingTimeInterval(Double(leg.minutes) * 60)
            out.append((clock, arrive))
            clock = arrive.addingTimeInterval(RouteFinder.transferMinutes * 60)
        }
        return out
    }

    private func barWidth(_ leg: RouteLeg, plan: RoutePlan, total: CGFloat) -> CGFloat {
        let riding = plan.legs.reduce(0) { $0 + $1.minutes }
        let usable = total - CGFloat(plan.legs.count - 1) * 3
        let share = CGFloat(leg.minutes) / CGFloat(max(riding, 1))
        return max(10, usable * share)
    }

    private func result(_ plan: RoutePlan) -> some View {
        let now = Date()
        let times = legTimes(plan, start: now)
        let arrive = now.addingTimeInterval(Double(plan.totalMinutes) * 60)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(plan.totalMinutes)")
                                .font(.pre(40, .bold))
                                .foregroundStyle(Palette.ink)
                                .monospacedDigit()
                            Text("분")
                                .font(.pre(20, .bold))
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(KST.hm(arrive))에 도착해요")
                                    .font(.pre(16, .bold))
                                    .foregroundStyle(Palette.accent)
                                    .monospacedDigit()
                                Text(plan.transfers == 0 ? "갈아타지 않고 \(plan.hops)개 역" : "\(plan.transfers)번 갈아타고 \(plan.hops)개 역")
                                    .font(.pre(13, .medium))
                                    .foregroundStyle(Palette.sub)
                            }
                        }
                        GeometryReader { geo in
                            HStack(spacing: 3) {
                                ForEach(plan.legs) { leg in
                                    Capsule()
                                        .fill(Color(hex: leg.line.color))
                                        .frame(width: barWidth(leg, plan: plan, total: geo.size.width))
                                }
                            }
                        }
                        .frame(height: 8)
                        PrimaryButton(title: "이 길로 안내받기", icon: "location.north.line.fill") {
                            settings.remember(from: from, to: to)
                            guide.start(plan)
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.showGuide = true }
                        }
                    }
                }
                .padding(.top, 16)

                Card {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(plan.legs) { leg in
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
                .padding(.top, 12)

                Text("걸리는 시간은 역 사이 평균 시간과 갈아타는 시간 4분으로 어림한 값이에요. 실제 시간표, 급행 여부, 갈아타는 거리에 따라 달라질 수 있어요.")
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
                    .lineSpacing(3)
                    .padding(.top, 16)
                    .padding(.bottom, 30)
            }
        }
    }
}

struct StationListRow: View {
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Palette.faint)
            Text(name)
                .font(.pre(16, .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 4)
            Spacer()
            ForEach(RouteFinder.shared.stationLines[name] ?? []) { line in
                LineBadge(line: line, size: 22)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 46)
        }
    }
}

private struct LegView: View {
    let leg: RouteLeg
    let depart: Date
    let arrive: Date
    @State private var expanded = false

    var body: some View {
        let tint = Color(hex: leg.line.color)
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                LineBadge(line: leg.line, size: 28)
                Rectangle().fill(tint).frame(width: 5)
                Circle()
                    .fill(Palette.surface)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().stroke(tint, lineWidth: 4))
            }
            .frame(width: 40)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(leg.from)
                        .font(.pre(18, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(depart))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                .frame(height: 28)
                Text("\(leg.line.name) \(leg.heading)으로 타세요")
                    .font(.pre(13.5, .medium))
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 2)

                Button {
                    withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(leg.hops)개 역을 지나요 · 약 \(leg.minutes)분")
                            .font(.pre(13, .bold))
                        if leg.hops > 1 {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .heavy))
                        }
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(tint.opacity(0.12), in: Capsule())
                }
                .buttonStyle(PressStyle(scale: 0.95))
                .disabled(leg.hops <= 1)
                .padding(.top, 10)

                if expanded {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(leg.stations.dropFirst().dropLast()), id: \.self) { name in
                            Text(name)
                                .font(.pre(14))
                                .foregroundStyle(Palette.sub)
                        }
                    }
                    .padding(.top, 10)
                }

                HStack {
                    Text(leg.to)
                        .font(.pre(18, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(KST.hm(arrive))
                        .font(.pre(14, .semibold))
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                .padding(.top, 16)
            }
        }
    }
}
