import MapKit
import SwiftUI

/// 탑승 안내 화면: 지도를 화면 가득 깔고, 위쪽에 지금 상태, 아래쪽에 남은 정거장과 시간을 둔다.
/// 지도에는 갈 길(노선색), 지나온 길(회색), 내 위치, 역까지 걷는 길, 지금 구간의 열차가 보인다.
struct GuidanceView: View {
    @EnvironmentObject private var guide: RideGuide
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .automatic
    @State private var showList = false
    /// 전체 경로 보기: 위·아래 띠를 줄여 지도를 넓게 쓴다
    @State private var overview = false

    private let geometry = NetworkGeometry.shared

    var body: some View {
        Group {
            if guide.current != nil {
                TimelineView(.periodic(from: .now, by: 5)) { _ in
                    map
                }
                .ignoresSafeArea()
                .overlay(alignment: .top) { topCard }
                .overlay(alignment: .bottom) { bottomPanel }
            } else {
                VStack(spacing: 16) {
                    Text("진행 중인 안내가 없어요")
                        .font(.pre(16, .semibold))
                        .foregroundStyle(Palette.sub)
                    SecondaryButton(title: "닫기") { dismiss() }
                        .frame(width: 160)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.background.ignoresSafeArea())
            }
        }
        .onAppear {
            location.start()
            // 역까지 걸어가는 중이면 내 위치를 따라가고, 아니면 다음에 내릴 역까지 보여 준다.
            if guide.walkMinutesLeft != nil && location.location != nil {
                camera = .userLocation(followsHeading: true, fallback: .automatic)
            } else {
                focusAhead(animated: false)
            }
        }
        .onChange(of: guide.index) { _, _ in focusAhead(animated: true) }
        .sheet(isPresented: $showList) {
            GuidanceListView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: 지도

    private struct Piece: Identifiable {
        let id: String
        let coordinates: [CLLocationCoordinate2D]
        let color: Color
    }

    /// 구간마다 노선색으로, 이미 지나온 부분은 회색으로.
    private var pieces: [Piece] {
        var out: [Piece] = []
        for (k, leg) in guide.legs.enumerated() {
            let ids = Array(leg.firstStop...leg.lastStop)
            let passedIDs = ids.filter { $0 <= guide.index }
            let aheadIDs = ids.filter { $0 >= guide.index }
            let passed = passedIDs.compactMap { guide.stops[$0].coordinate }
            let ahead = aheadIDs.compactMap { guide.stops[$0].coordinate }
            if passed.count >= 2 {
                out.append(Piece(id: "p\(k)", coordinates: passed, color: Color.gray.opacity(0.55)))
            }
            if ahead.count >= 2 {
                out.append(Piece(id: "a\(k)", coordinates: ahead, color: Color.line(leg.line.color)))
            }
        }
        return out
    }

    private struct TrainPin: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let color: Color
        let mine: Bool
        let label: String
    }

    /// 지금 타거나 탈 구간 방향으로 달리는 열차.
    private var trains: [TrainPin] {
        guard let leg = guide.currentLeg, let seg = leg.segment,
              let low = leg.segIndex.min(), let high = leg.segIndex.max() else { return [] }
        let color = Color.line(leg.line.color)
        var out: [TrainPin] = []
        for p in store.placed(leg.line) where p.segment == seg && p.towardStart == leg.towardStart {
            guard p.row >= Double(low) - 3, p.row <= Double(high) + 1,
                  let c = geometry.coordinate(lineID: leg.line.id, segment: seg, row: p.row) else { continue }
            let dest = SubwayLine.normalize(p.train.destination)
            out.append(TrainPin(id: p.id, coordinate: c, color: color, mine: p.id == guide.trainNumber,
                                label: dest.isEmpty ? "" : (dest.hasSuffix("순환") ? dest : "\(dest)행")))
        }
        return out
    }

    private struct Walk {
        let points: [CLLocationCoordinate2D]
        let real: Bool
    }

    private var walk: Walk? {
        guard guide.phase == .waiting, guide.walkMinutesLeft != nil, let current = guide.current,
              let here = location.location?.coordinate, let station = current.coordinate else { return nil }
        if let route = router.walk(to: current.name), route.points.count >= 2 {
            return Walk(points: route.points, real: true)
        }
        return Walk(points: [here, station], real: false)
    }

    private var map: some View {
        Map(position: $camera) {
            ForEach(pieces) { piece in
                MapPolyline(coordinates: piece.coordinates)
                    .stroke(Palette.surface, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: piece.coordinates)
                    .stroke(piece.color, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if let walk {
                MapPolyline(coordinates: walk.points)
                    .stroke(Palette.surface, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: walk.points)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: walk.real ? [] : [0.5, 10]))
            }
            ForEach(guide.stops) { stop in
                if let c = stop.coordinate {
                    Annotation(stop.name, coordinate: c, anchor: .center) {
                        StopDot(stop: stop, current: stop.id == guide.index, passed: stop.id < guide.index)
                    }
                    .annotationTitles(showsTitle(stop) ? .visible : .hidden)
                }
            }
            ForEach(trains) { pin in
                Annotation("", coordinate: pin.coordinate, anchor: .center) {
                    VStack(spacing: 2) {
                        if pin.mine {
                            Text("내 열차")
                                .font(.pre(11, .medium))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        Image(systemName: "tram.fill")
                            .font(.system(size: pin.mine ? 13 : 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: pin.mine ? 26 : 20, height: pin.mine ? 26 : 20)
                            .background(pin.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Palette.surface, lineWidth: 1.5))
                    }
                    .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
    }

    private func showsTitle(_ stop: RideStop) -> Bool {
        stop.id == guide.index || stop.kind != .pass || stop.id == guide.target?.id
    }

    /// 지금 역부터 다음에 내릴 역까지(걷는 중이면 내 위치 포함)가 한 화면에 들어오게 한다.
    private func focusAhead(animated: Bool) {
        let endID = guide.target?.id ?? guide.stops.count - 1
        var points = guide.stops.filter { $0.id >= guide.index && $0.id <= endID }.compactMap(\.coordinate)
        if guide.phase == .waiting, let here = location.location?.coordinate { points.append(here) }
        guard let region = Self.region(around: points) else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.6)) { camera = .region(region) }
        } else {
            camera = .region(region)
        }
    }

    private func showWhole() {
        withAnimation(.easeInOut(duration: 0.25)) { overview.toggle() }
        guard overview else { focusAhead(animated: true); return }
        var points = guide.stops.compactMap(\.coordinate)
        if let here = location.location?.coordinate { points.append(here) }
        guard let region = Self.region(around: points) else { return }
        withAnimation(.easeInOut(duration: 0.6)) { camera = .region(region) }
    }

    /// 내 위치와 바라보는 방향을 계속 따라간다. 지도를 손으로 움직이면 따라가기가 풀린다.
    private func showMe() {
        overview = false
        withAnimation(.easeInOut(duration: 0.5)) {
            camera = .userLocation(followsHeading: true, fallback: camera)
        }
    }

    /// 점들이 위아래 카드에 가리지 않도록 넉넉하게, 가운데를 조금 아래로 둔다.
    private static func region(around points: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        guard let first = points.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for p in points {
            minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
        }
        let latSpan = max((maxLat - minLat) * 2.2, 0.012)
        let lonSpan = max((maxLon - minLon) * 1.5, 0.012)
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 + latSpan * 0.06, longitude: (minLon + maxLon) / 2)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: lonSpan))
    }

    // MARK: 위쪽 안내 띠

    /// 화면 위에 붙은 내비게이션 띠: 지금 역(크게) / 할 일 / 다음 역과 남은 정거장. 둥근 카드로 띄우지 않는다.
    @ViewBuilder
    private var topCard: some View {
        if let current = guide.current {
            let line = guide.phase == .waiting ? (guide.currentLeg?.line ?? current.line) : current.line
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("안내 화면 내리기")
                    Text("\(guide.origin) → \(guide.destination)")
                        .font(.pre(13, .regular))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        guide.stop()
                        dismiss()
                    } label: {
                        Text(guide.phase == .finished ? "완료" : "종료")
                            .font(.pre(15, .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 8)
                            .frame(height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, -8)

                HStack(alignment: .top, spacing: 12) {
                    LineBadge(line: line, size: 30)
                        .padding(.top, 22)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if guide.phase != .finished { LiveDot(color: Color.line(line.color)) }
                            Text(guide.statusLabel)
                                .font(.pre(13, .regular))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Text(current.name)
                            .font(.pre(28, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .contentTransition(.opacity)
                        if !overview {
                            Text(detail(current))
                                .font(.pre(15, .regular))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 4)

                if !overview, guide.phase == .riding || guide.phase == .waiting, let next = guide.next, guide.walkMinutesLeft == nil {
                    Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5).padding(.top, 14)
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.line(line.color))
                        Text("다음")
                            .font(.pre(13, .regular))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(next.name)
                            .font(.pre(15, .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if let target = guide.target {
                            Text("\(target.name) \(target.kind == .transfer ? "환승" : "하차")까지 \(guide.stopsToTarget)정거장")
                                .font(.pre(13, .regular))
                                .foregroundStyle(.white.opacity(0.6))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .padding(.top, 10)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.night.ignoresSafeArea(edges: .top))
            .animation(.easeOut(duration: 0.25), value: guide.index)
        }
    }

    private func detail(_ current: RideStop) -> String {
        switch guide.phase {
        case .finished:
            return "도착했어요"
        case .waiting:
            if let walk = guide.walkMinutesLeft {
                return "역까지 \(router.walk(to: current.name)?.minutes ?? walk)분 걸어가요"
            }
            if current.kind == .transfer, let line = guide.currentLeg?.line {
                if let incoming = guide.incoming {
                    return "\(line.name)으로 갈아타요 · \(whenText(incoming))"
                }
                return "\(line.name)으로 갈아타요"
            }
            if let incoming = guide.incoming {
                return "\(incoming.destination.isEmpty ? "다음 열차" : incoming.destination) · \(whenText(incoming))"
            }
            return "열차를 찾고 있어요"
        default:
            if let target = guide.target {
                if target.kind == .transfer, let next = target.nextLine {
                    return "\(target.name)에서 \(next.name)으로 갈아타요"
                }
                return "\(target.name)에서 내려요"
            }
            return ""
        }
    }

    private func whenText(_ incoming: RideGuide.Incoming) -> String {
        if incoming.stops < 0.15 { return "도착" }
        if incoming.minutes <= 1 { return "곧 도착" }
        return "\(incoming.minutes)분 후"
    }

    // MARK: 아래쪽 패널

    /// 아래 정보 띠: 남은 시간·남은 정거장·도착 시각을 세 칸으로, 그 아래 진행 막대와 위치 확인 방법, 맨 아래 동작 세 개.
    @ViewBuilder
    private var bottomPanel: some View {
        if guide.phase == .finished {
            finishedPanel
        } else {
            ridingPanel
        }
    }

    /// 도착 상태: 도착 시각과 안내 끝내기만
    private var finishedPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(guide.destination)에 도착했어요")
                    .font(.pre(20, .semibold))
                    .foregroundStyle(Palette.ink)
                Text("\(guide.origin)에서 출발 · \(KST.hm(Date())) 도착")
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
            }
            PrimaryButton(title: "안내 끝내기") {
                guide.stop()
                dismiss()
            }
        }
        .padding(16)
        .background(
            Palette.surface
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 10, y: -1)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var ridingPanel: some View {
        let target = guide.target
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                stat(value: "\(guide.minutesLeft)", unit: "분", label: "남은 시간")
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 34)
                stat(value: "\(guide.stopsToTarget)", unit: "정거장", label: "\(target?.name ?? "") \(target?.kind == .transfer ? "환승" : "하차")")
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 34)
                stat(value: guide.phase == .finished ? "도착" : KST.hm(guide.arrivalTime), unit: "", label: "도착 예정")
            }
            .padding(.top, 14)

            ProgressBar(value: guide.progress, tint: Color.line(guide.current?.line.color ?? "#1F5FE0"), height: 3)
                .padding(.horizontal, 16)
                .padding(.top, 14)

            if !overview {
            VStack(alignment: .leading, spacing: 8) {
                if let target, guide.stops.indices.contains(target.id - 1), guide.phase != .finished {
                    FastExitLine(station: target.name, line: target.line,
                                 previous: guide.stops[target.id - 1].name, nextLine: target.nextLine)
                }
                HStack(spacing: 6) {
                    Image(systemName: trackingIcon)
                        .font(.system(size: 11, weight: .regular))
                    Text(trackingText)
                        .font(.caption13)
                        .lineLimit(2)
                }
                .foregroundStyle(Palette.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            } else {
                Spacer().frame(height: 12)
            }

            Rectangle().fill(Palette.hairline).frame(height: 0.5)
            HStack(spacing: 0) {
                panelButton(icon: "list.bullet", title: "역 목록") { showList = true }
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 22)
                panelButton(icon: overview ? "location.north.line" : "map", title: overview ? "안내 보기" : "전체 경로") { showWhole() }
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 22)
                panelButton(icon: "location", title: "내 위치") { showMe() }
            }
        }
        .background(
            Palette.surface
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 10, y: -1)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func stat(value: String, unit: String, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.num(26, .medium))
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                if !unit.isEmpty {
                    Text(unit)
                        .font(.pre(13, .regular))
                        .foregroundStyle(Palette.sub)
                }
            }
            Text(label)
                .font(.caption13)
                .foregroundStyle(Palette.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func panelButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14, weight: .regular))
                Text(title).font(.pre(14.5, .medium))
            }
            .foregroundStyle(Palette.accent)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    private var trackingIcon: String {
        switch guide.phase {
        case .waiting: return guide.walkMinutesLeft != nil ? "figure.walk" : "sparkles"
        case .finished: return "checkmark.circle.fill"
        default:
            switch guide.source {
            case .train: return "tram.fill"
            case .gps: return "location.fill"
            case .manual: return "hand.tap.fill"
            case .time: return "clock.fill"
            }
        }
    }

    private var trackingText: String {
        switch guide.phase {
        case .waiting:
            return guide.walkMinutesLeft != nil
                ? "역으로 걸어가세요"
                : "타시면 자동으로 알아채요"
        case .finished:
            return "안내가 끝났어요"
        default:
            switch guide.source {
            case .train: return "\(guide.trainNumber.map { "\($0) 열차" } ?? "탄 열차")를 따라가고 있어요"
            case .gps: return "GPS로 위치를 확인했어요"
            case .manual: return "직접 고른 역부터 안내해요"
            case .time: return "시간으로 어림하고 있어요"
            }
        }
    }
}

/// 경로 위 역 표시. 지금 역은 크게, 갈아타는 역·내릴 역은 테두리를 굵게.
private struct StopDot: View {
    let stop: RideStop
    let current: Bool
    let passed: Bool

    var body: some View {
        let color = Color.line((stop.kind == .transfer ? (stop.nextLine ?? stop.line) : stop.line).color)
        if current {
            Circle()
                .fill(color)
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(Palette.surface, lineWidth: 3.5))
        } else if stop.kind == .pass {
            Circle()
                .fill(Palette.surface)
                .frame(width: 9, height: 9)
                .overlay(Circle().stroke(passed ? Palette.faint : color, lineWidth: 2))
        } else if stop.kind == .arrive {
            // 도착: 차콜 사각 깃발
            Image(systemName: "flag.fill")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Palette.night, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Palette.surface, lineWidth: 1.5))
        } else if stop.kind == .transfer {
            // 환승: 갈아탈 노선 색 테두리
            Circle()
                .fill(Palette.surface)
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(passed ? Palette.faint : color, lineWidth: 4))
        } else {
            // 출발
            Circle()
                .fill(Palette.surface)
                .frame(width: 15, height: 15)
                .overlay(Circle().stroke(passed ? Palette.faint : Palette.ink, lineWidth: 3))
        }
    }
}
