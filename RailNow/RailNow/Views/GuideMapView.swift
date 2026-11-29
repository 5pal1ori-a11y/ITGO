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
    @State private var confirmStop = false
    /// 승강장·열차 안 그림 대신 지도를 볼지(오른쪽 버튼)
    @State private var showMap = false

    private let geometry = NetworkGeometry.shared

    /// 그림을 보여 줄 단계: 승강장에서 기다릴 때와 타고 가는 중. 걷는 중·도착·전체 경로는 지도.
    private var useScene: Bool {
        guard !showMap, !overview else { return false }
        switch guide.step {
        case .waiting, .transfer, .riding, .alightSoon: return true
        default: return false
        }
    }

    var body: some View {
        Group {
            if guide.current != nil {
                ZStack {
                    if useScene {
                        scene
                            .ignoresSafeArea()
                            .transition(.opacity)
                    } else {
                        TimelineView(.periodic(from: .now, by: 5)) { _ in
                            map
                        }
                        .ignoresSafeArea()
                        .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.35), value: useScene)
                .overlay(alignment: .top) { topCard }
                .overlay(alignment: .bottom) { bottomPanel }
                .overlay(alignment: .trailing) { viewToggle }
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
            #if DEBUG
            if UserDefaults.standard.string(forKey: "screenshotSheet") == "guidelist" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { showList = true }
            }
            #endif
            location.start()
            // 역까지 걸어가는 중이면 내 위치를 따라가고, 아니면 다음에 내릴 역까지 보여 준다.
            if guide.walkMinutesLeft != nil && location.location != nil {
                camera = .userLocation(followsHeading: true, fallback: .automatic)
            } else {
                focusAhead(animated: false)
            }
        }
        .onChange(of: guide.index) { _, _ in focusAhead(animated: true) }
        // 종료: "안내를 종료할까요?" 한 번 묻고 바로 끝낸다(화면이 자주 다시 그려져도 사라지지 않게 화면 맨 바깥에 붙인다)
        .alert("안내를 종료할까요?", isPresented: $confirmStop) {
            Button("취소", role: .cancel) {}
            Button("종료", role: .destructive) { guide.stop(); dismiss() }
        }
        .sheet(isPresented: $showList) {
            GuidanceListView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: 승강장·열차 안 그림

    @ViewBuilder
    private var scene: some View {
        if let current = guide.current {
            let line = (guide.phase == .waiting ? guide.currentLeg?.line : nil) ?? current.line
            switch guide.step {
            case .riding, .alightSoon:
                TrainFullScene(line: line, current: current.name, next: guide.next?.name,
                               motion: rideMotion,
                               aboveGround: AboveGround.contains(lineID: line.id, from: current.name, to: guide.next?.name))
            default:
                PlatformFullScene(
                    line: line, station: current.name, next: guide.next?.name,
                    arriving: guide.incoming.map { $0.stops < 1 ? 1 - $0.stops : 0 } ?? 0,
                    destination: guide.incoming?.destination ?? "",
                    boardTime: guide.incoming.map { $0.stops < 0.15 ? "도착" : ($0.minutes <= 1 ? "곧 도착" : "\($0.minutes)분") } ?? ""
                )
            }
        }
    }

    /// 열차 움직임: 역에 닿고 20초 안은 정차, 다음 역까지 80% 넘게 왔으면 감속, 그 밖에는 달리는 중
    private var rideMotion: RideMotion {
        if Date().timeIntervalSince(guide.arrivedAt) < 20 { return .stopped }
        let p = guide.segmentProgress
        if p > 0.8 { return .slowing((p - 0.8) / 0.2) }
        return .moving
    }

    /// 오른쪽 가운데 버튼: 그림 ↔ 지도
    @ViewBuilder
    private var viewToggle: some View {
        if guide.step != .walking && guide.step != .finished && !overview {
            Button {
                withAnimation(.easeInOut(duration: 0.3)) { showMap.toggle() }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: showMap ? "tram" : "map")
                        .font(.system(size: 17, weight: .medium))
                    Text(showMap ? (guide.phase == .riding ? "열차" : "승강장") : "지도")
                        .font(.pre(10.5, .semibold))
                }
                .foregroundStyle(Palette.ink)
                .frame(width: 56, height: 56)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
            }
            .buttonStyle(PressStyle(scale: 0.94))
            .padding(.trailing, 14)
            .accessibilityLabel(showMap ? "그림으로 보기" : "지도로 보기")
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
                                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.tiny, style: .continuous))
                        }
                        Image(systemName: "tram.fill")
                            .font(.system(size: pin.mine ? 13 : 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: pin.mine ? 26 : 20, height: pin.mine ? 26 : 20)
                            .background(pin.color, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).stroke(Palette.surface, lineWidth: 1.5))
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

    /// 화면 위에 붙은 내비게이션 띠.
    /// ① 경로 요약(출발→도착, 종료) ② 단계(기호·글자·진행률) ③ 지금 할 일(크게)과 남은 정거장/열차 도착 ④ 다음 역
    @ViewBuilder
    private var topCard: some View {
        if let current = guide.current {
            let line = guide.phase == .waiting ? (guide.currentLeg?.line ?? current.line) : current.line
            VStack(alignment: .leading, spacing: 0) {
                // ① 경로 요약
                HStack(spacing: 4) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("안내 화면 내리기")
                    Text("\(guide.origin) → \(guide.destination)")
                        .font(.pre(13, .regular))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    Spacer()
                    if guide.phase != .finished {
                        Button {
                            guide.alightAlerts.toggle()
                        } label: {
                            Image(systemName: guide.alightAlerts ? "bell.fill" : "bell.slash")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(guide.alightAlerts ? Color(hex: "#FFD400") : .white.opacity(0.6))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: guide.alightAlerts)
                        .accessibilityLabel(guide.alightAlerts ? "하차 알림 끄기" : "하차 알림 켜기")
                    }
                    Button {
                        if guide.phase == .finished { guide.stop(); dismiss() } else { confirmStop = true }
                    } label: {
                        Text(guide.phase == .finished ? "완료" : "종료")
                            .font(.pre(15, .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 8)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, -10)

                // ② 단계: 기호 + 글자 + 진행률(색에 기대지 않음)
                HStack(spacing: 6) {
                    Image(systemName: guide.stepIcon)
                        .font(.system(size: 12, weight: .semibold))
                    Text(guide.stepTitle)
                        .font(.pre(13, .semibold))
                    Text("·").opacity(0.5)
                    Text(guide.stopProgressText)
                        .font(.num(13, .regular))
                        .opacity(0.7)
                    Spacer()
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.top, 2)

                // ③ 지금 할 일 + 오른쪽 큰 숫자
                HStack(alignment: .center, spacing: 12) {
                    LineBadge(line: line, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        // 타고 가는 중: 안내 방송처럼 "이번 정거장은 ○○ 입니다", 할 일은 그 아래
                        if guide.step == .riding || guide.step == .alightSoon {
                            (Text("이번 정거장은 ").foregroundColor(.white)
                             + Text(current.name).foregroundColor(Color.lineOnDark(line.color))
                             + Text(" 입니다").foregroundColor(.white))
                                .font(.pre(21, .bold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                                .contentTransition(.opacity)
                            if !overview {
                                Text("\(guide.headline) · \(guide.minutesLeft)분 남음")
                                    .font(.pre(14, .regular))
                                    .foregroundStyle(.white.opacity(0.8))
                                    .lineLimit(1)
                            }
                        } else {
                            Text(guide.headline)
                                .font(.pre(21, .bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                                .contentTransition(.opacity)
                            if !overview {
                                Text(detail(current))
                                    .font(.pre(14, .regular))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    bigCount
                }
                .padding(.top, 8)

                // ④ 역명판(◀ 이전 역 · 이번 역 · 다음 역 ▶): 지하철역 표지처럼 지금 위치와 진행 방향을 보여 준다
                if !overview, guide.phase == .riding || guide.phase == .waiting, guide.walkMinutesLeft == nil {
                    let previous = guide.stops.indices.contains(guide.index - 1) && guide.phase == .riding ? guide.stops[guide.index - 1].name : nil
                    StationSign(line: line, name: current.name, before: previous, after: guide.next?.name, compact: true)
                        .padding(.top, 14)
                        .animation(.easeInOut(duration: 0.3), value: current.name)
                }

                // 진행률 막대: 환승역·목적지 1정거장 전에는 은은하게 깜빡이고 가볍게 진동
                PulsingBar(progress: guide.progress, pulse: guide.step == .alightSoon,
                           tint: Color.lineOnDark(line.color))
                    .padding(.top, 12)
                    .sensoryFeedback(.impact(weight: .light), trigger: guide.step == .alightSoon) { _, now in now }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.night.ignoresSafeArea(edges: .top))
            .animation(.easeOut(duration: 0.25), value: guide.index)
            .animation(.easeOut(duration: 0.25), value: guide.step)
            .sensoryFeedback(.impact(weight: .medium), trigger: guide.step)

        }
    }

    /// 오른쪽 큰 숫자: 기다릴 때는 열차 도착까지 분, 타고 있을 때는 내릴 역까지 정거장
    @ViewBuilder
    private var bigCount: some View {
        switch guide.step {
        case .riding, .alightSoon:
            countView(value: "\(guide.stopsToTarget)", unit: "정거장")
        case .waiting, .transfer:
            if let incoming = guide.incoming {
                countView(value: incoming.stops < 0.15 ? "도착" : "\(max(incoming.minutes, 0))", unit: incoming.stops < 0.15 ? "열차" : "분 후")
            }
        case .walking:
            if let walk = guide.walkMinutesLeft {
                countView(value: "\(router.walk(to: guide.current?.name ?? "")?.minutes ?? walk)", unit: "분 걷기")
            }
        case .finished:
            EmptyView()
        }
    }

    private func countView(value: String, unit: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value)
                .font(.num(28, .semibold))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(unit)
                .font(.pre(12, .regular))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    /// 지금 할 일 아래 보조 한 줄
    private func detail(_ current: RideStop) -> String {
        switch guide.step {
        case .finished:
            return "\(KST.hm(Date())) 도착"
        case .walking:
            return "\(router.walk(to: current.name)?.distanceText ?? "") 남았어요"
        case .waiting, .transfer:
            if let incoming = guide.incoming {
                return "\(incoming.destination.isEmpty ? "다음 열차" : incoming.destination) · \(whenText(incoming))"
            }
            return "들어오는 열차를 찾고 있어요"
        case .riding, .alightSoon:
            if let target = guide.target, target.kind == .transfer, let next = target.nextLine {
                return "\(next.name)으로 환승 · \(guide.minutesLeft)분 남음"
            }
            return "\(guide.minutesLeft)분 남음 · \(KST.hm(guide.arrivalTime)) 도착"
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
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.large, topTrailingRadius: Radius.large, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 6, y: -1)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var ridingPanel: some View {
        let target = guide.target
        return VStack(spacing: 0) {

            HStack(spacing: 0) {
                stat(value: "\(guide.minutesLeft)", unit: "분", label: "남은 시간")
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 34)
                stat(value: guide.transfersLeft == 0 ? "없음" : "\(guide.transfersLeft)", unit: guide.transfersLeft == 0 ? "" : "회", label: "남은 환승")
                Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 34)
                stat(value: guide.phase == .finished ? "도착" : KST.hm(guide.arrivalTime), unit: "", label: "도착 예정")
            }
            .padding(.top, 14)


            if !overview {
            VStack(alignment: .leading, spacing: 8) {
                // 열차를 기다릴 때: 승강장 전광판처럼 다음 열차
                if (guide.step == .waiting || guide.step == .transfer), let incoming = guide.incoming,
                   let line = guide.currentLeg?.line {
                    DepartureBoard(
                        title: "\(line.name) · \(guide.next?.name ?? "") 방면",
                        leading: false,
                        rows: [(incoming.destination.isEmpty ? "다음 열차" : incoming.destination,
                                incoming.stops < 0.15 ? "승강장" : "\(Int(incoming.stops.rounded(.up)))정거장 전",
                                incoming.stops < 0.15 ? "도착" : (incoming.minutes <= 1 ? "곧 도착" : "\(incoming.minutes)분"),
                                incoming.minutes <= 1)]
                    )
                }
                if let target, guide.stops.indices.contains(target.id - 1), guide.phase != .finished {
                    ExitBadge(station: target.name, line: target.line,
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
                // 예외: 위치 권한이 꺼짐 → 설정으로 바로 가기
                if guide.locationDenied {
                    HStack(spacing: 6) {
                        Image(systemName: "location.slash")
                            .font(.system(size: 11, weight: .regular))
                        Text("위치 권한이 꺼져 있어 시간으로 어림해요")
                            .font(.caption13)
                        Spacer(minLength: 4)
                        Button("설정 열기") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .font(.pre(13, .semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 32)
                    }
                    .foregroundStyle(Palette.star)
                }
                // 예외: 지금 노선의 실시간 정보가 끊김
                if let lineID = guide.currentLeg?.line.id, case .failed = store.subwaySource[lineID] ?? .preview {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 11, weight: .regular))
                        Text("실시간 열차 정보가 늦어요. 시간표로 어림하고 있어요")
                            .font(.caption13)
                    }
                    .foregroundStyle(Palette.star)
                }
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
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.large, topTrailingRadius: Radius.large, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 6, y: -1)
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
            case .motion: return "waveform.path"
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
            case .motion: return "열차 정차를 감지해 역을 세고 있어요"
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
                .background(Palette.night, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).stroke(Palette.surface, lineWidth: 1.5))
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


/// 진행 막대: pulse가 켜지면 노선색으로 은은하게 깜빡인다
private struct PulsingBar: View {
    let progress: Double
    let pulse: Bool
    let tint: Color
    @State private var glow = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(pulse ? tint : .white.opacity(0.9))
                    .frame(width: max(3, geo.size.width * min(max(progress, 0), 1)))
                    .opacity(pulse ? (glow ? 1 : 0.45) : 1)
                    .shadow(color: pulse ? tint.opacity(glow ? 0.9 : 0) : .clear, radius: 6)
            }
        }
        .frame(height: pulse ? 4 : 3)
        .onAppear { glow = true }
        .animation(pulse ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: glow)
        .onChange(of: pulse) { _, _ in glow.toggle() }
    }
}

/// "빠른 환승 4-2 · 계단" 작은 배지(정보가 있을 때만)
private struct ExitBadge: View {
    @ObservedObject private var exits = FastExitStore.shared
    let station: String
    let line: SubwayLine
    let previous: String
    let nextLine: SubwayLine?

    var body: some View {
        let list = exits.best(at: station, line: line, previous: previous, nextLine: nextLine)
        Group {
            if let first = list.first {
                HStack(spacing: 6) {
                    Text(nextLine == nil ? "빠른 하차" : "빠른 환승")
                        .font(.pre(12, .semibold))
                        .foregroundStyle(Palette.sub)
                    Text(first.door)
                        .font(.num(13, .bold))
                        .foregroundStyle(Color(hex: "#FFD400"))
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(Color(hex: "#26272A"), in: RoundedRectangle(cornerRadius: Radius.tiny, style: .continuous))
                    if !first.label.isEmpty {
                        Text(first.label).font(.caption13).foregroundStyle(Palette.sub).lineLimit(1)
                    }
                    Text("· \(station)")
                        .font(.caption13).foregroundStyle(Palette.faint).lineLimit(1)
                }
            }
        }
        .task(id: station) { await exits.load(station) }
    }
}
