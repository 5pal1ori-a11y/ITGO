import SwiftUI

/// 지하철 화면에서 띄우는 시트 종류.
enum SubwaySheet: Identifiable {
    case lines
    case search
    case train(SubwayTrain)
    case station(segment: Int, index: Int)

    var id: String {
        switch self {
        case .lines: return "lines"
        case .search: return "search"
        case .train(let train): return "train-\(train.id)"
        case .station(let segment, let index): return "station-\(segment)-\(index)"
        }
    }
}

struct SubwayView: View {
    @EnvironmentObject private var store: TrainStore
    @State private var segment = 0
    @State private var sheet: SubwaySheet?

    private var line: SubwayLine? { store.catalog.line(store.selectedLineID) }

    var body: some View {
        VStack(spacing: 0) {
            if let line {
                header(line)
                diagram(line)
            } else {
                Spacer()
                Text("노선 자료를 불러오지 못했어요")
                    .font(.pre(15))
                    .foregroundStyle(Palette.sub)
                Spacer()
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .task(id: store.selectedLineID) {
            while !Task.isCancelled {
                if let line = store.catalog.line(store.selectedLineID) {
                    await store.refreshSubway(line, minInterval: 15)
                }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
        .onChange(of: store.selectedLineID) { _, _ in segment = 0 }
        .sheet(item: $sheet) { item in
            if let line { sheetView(item, line: line) }
        }
        #if DEBUG
        .onAppear {
            // 시뮬레이터 스크린샷용: -screenshotSheet station|route|lines
            switch UserDefaults.standard.string(forKey: "screenshotSheet") {
            case "station": sheet = .station(segment: 0, index: 21)
            case "lines": sheet = .lines
            default: break
            }
        }
        #endif
    }

    @ViewBuilder
    private func sheetView(_ item: SubwaySheet, line: SubwayLine) -> some View {
        switch item {
        case .search:
            StationSearchSheet { name in openStation(name, current: line) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .lines:
            LinePickerSheet { id in
                if let picked = store.catalog.lines.first(where: { $0.id == id }) { store.city = picked.cityName }
                store.selectedLineID = id
                sheet = nil
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        case .train(let train):
            SubwayTrainSheet(line: line, train: train)
                .presentationDetents([.height(380)])
                .presentationDragIndicator(.visible)
        case .station(let si, let index):
            if si < line.segments.count, index < line.segments[si].count {
                StationSheet(line: line, segment: si, index: index) { name, asOrigin in
                    sheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        store.request(from: asOrigin ? name : "", to: asOrigin ? "" : name)
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    /// 검색한 역이 지금 노선에 있으면 그 노선에서, 없으면 그 역을 지나는 첫 노선에서 역 안내를 연다.
    private func openStation(_ name: String, current: SubwayLine) {
        let passing = RouteFinder.shared.stationLines[name] ?? []
        guard let target = passing.first(where: { $0.id == current.id }) ?? passing.first,
              let spot = store.spot(lineID: target.id, name: name) else {
            sheet = nil
            return
        }
        store.city = target.cityName
        store.selectedLineID = target.id
        segment = spot.segment
        sheet = .station(segment: spot.segment, index: spot.index)
    }

    /// 머리 영역: 노선 고르기 줄, 지금 노선 이름과 작은 상태 표시, 지선 고르기.
    private func header(_ line: SubwayLine) -> some View {
        let source = store.subwaySource[line.id] ?? .preview
        let count = store.subway[line.id]?.count ?? 0

        return VStack(alignment: .leading, spacing: 12) {
            // 도시 고르기: 서울 · 부산 · 대구 · 대전 · 광주
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(store.catalog.cities, id: \.self) { c in
                        Chip(title: c, selected: c == line.cityName) {
                            withAnimation(.easeOut(duration: 0.2)) { store.city = c }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, -6)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(store.catalog.lines(in: line.cityName)) { item in
                            lineChip(item, on: item.id == line.id)
                                .id(item.id)
                        }
                        Button {
                            sheet = .lines
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(Palette.sub)
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("전체 노선 보기")
                    }
                    .padding(.horizontal, 16)
                }
                .onAppear { proxy.scrollTo(line.id, anchor: .center) }
                .onChange(of: line.id) { _, id in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                }
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(line.name)
                        .font(.pre(22, .bold))
                        .foregroundStyle(Palette.ink)
                    HStack(spacing: 6) {
                        switch source {
                        case .live:
                            LiveDot()
                            Text("실시간").foregroundStyle(Palette.sub)
                        case .preview:
                            Circle().fill(Palette.faint).frame(width: 6, height: 6)
                            Text("미리보기").foregroundStyle(Palette.sub)
                        case .timetable:
                            Image(systemName: "clock").font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.sub)
                            Text("시간표").foregroundStyle(Palette.sub)
                        case .failed:
                            Circle().fill(Palette.error).frame(width: 6, height: 6)
                            Text("연결이 끊겼어요").foregroundStyle(Palette.error)
                        }
                        if let updated = store.subwayUpdated[line.id] {
                            Text("\(KST.hm(updated)) 기준 · 열차 \(count)대")
                                .foregroundStyle(Palette.sub)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    }
                    .font(.caption13)
                }
                Spacer()
                CircleButton(icon: "magnifyingglass", tint: Palette.ink, fill: .clear, label: "역 찾기") {
                    sheet = .search
                }
                CircleButton(icon: "arrow.triangle.turn.up.right.diamond", tint: Palette.ink, fill: .clear, label: "가는 길 알아보기") {
                    store.request(from: "", to: "")
                }
            }
            .padding(.horizontal, 16)

            if line.segments.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(0..<line.segments.count, id: \.self) { i in
                            Chip(title: line.segmentTitle(i), selected: i == min(segment, line.segments.count - 1)) {
                                segment = i
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, line.segments.count > 1 ? 0 : 12)
        .background(Palette.background)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
    }

    /// 노선 칩: 노선 배지만 나란히 두고, 고른 노선은 아래 짧은 막대로 표시한다(이름은 아래 제목에)
    private func lineChip(_ item: SubwayLine, on: Bool) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { store.selectedLineID = item.id }
        } label: {
            // 모든 노선은 같은 크기·원래 색. 고른 노선만 바탕색 틈을 둔 바깥 고리로 표시
            LineBadge(line: item, size: 26)
                .padding(2.5)
                .overlay(
                    Capsule()
                        .stroke(on ? Color.line(item.color) : Color.clear, lineWidth: 2)
                )
                .frame(minWidth: 36, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func diagram(_ line: SubwayLine) -> some View {
        let si = min(segment, line.segments.count - 1)
        let stations = line.segments[si]
        let trains = store.placed(line).filter { $0.segment == si }
        let up = trains.filter(\.towardStart).count
        let loopMain = line.loop && si == 0

        return ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    LineDiagram(
                        line: line, stations: stations, trains: trains, selected: selectedIndex(si),
                        onStation: { sheet = .station(segment: si, index: $0) },
                        onSelect: { sheet = .train($0) }
                    )
                    .padding(.top, 6)
                    footer(line)
                } header: {
                    DiagramHeader(
                        tint: Color.line(line.color),
                        loop: loopMain,
                        upTitle: loopMain ? "외선순환" : "\(stations.first ?? "") 방면",
                        downTitle: loopMain ? "내선순환" : "\(stations.last ?? "") 방면",
                        upCount: up,
                        downCount: trains.count - up
                    )
                }
            }
        }
    }

    /// 지금 열려 있는 역 안내의 역(같은 지선일 때만)
    private func selectedIndex(_ si: Int) -> Int? {
        if case .station(let segment, let index) = sheet, segment == si { return index }
        return nil
    }

    private func footer(_ line: SubwayLine) -> some View {
        let source = store.subwaySource[line.id] ?? .preview
        let text: String
        switch source {
        case .live:
            text = "역을 누르면 도착 정보가 나와요"
        case .preview:
            text = "미리보기 · 실제 위치와 달라요"
        case .timetable:
            text = "운영기관 시간표로 계산한 위치예요 · 지연은 반영되지 않아요"
        case .failed(let message):
            text = "연결 실패 · 미리보기 (\(message))"
        }
        return Text(text)
            .font(.pre(13))
            .foregroundStyle(Palette.sub)
            .lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 32)
    }
}

// 노선도 치수: 왼쪽 위로 가는 열차 · 선로 · 역 이름 · 오른쪽 아래로 가는 열차
private let sideColumn: CGFloat = 94
private let trackWidth: CGFloat = 30
private let sidePadding: CGFloat = 10
private let rowHeight: CGFloat = 52

/// 두 방향 머리: 왼쪽 줄(짙은 선로)은 위로, 오른쪽 줄(옅은 선로)은 아래로 가는 열차
private struct DiagramHeader: View {
    let tint: Color
    /// 순환선이면 화살표 대신 시계·반시계 방향 표시(외선=시계 방향, 내선=반시계 방향)
    var loop = false
    let upTitle: String
    let downTitle: String
    let upCount: Int
    let downCount: Int

    var body: some View {
        HStack(spacing: 8) {
            side(icon: loop ? "arrow.clockwise" : "arrow.up", title: upTitle, count: upCount, strong: true)
            Spacer(minLength: 4)
            side(icon: loop ? "arrow.counterclockwise" : "arrow.down", title: downTitle, count: downCount, strong: false)
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .background(Palette.background)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
        }
    }

    private func side(icon: String, title: String, count: Int, strong: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint.opacity(strong ? 1 : 0.6))
            Text(title)
                .font(.pre(13, .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("\(count)대")
                .font(.num(12.5, .regular))
                .foregroundStyle(Palette.sub)
                .contentTransition(.numericText())
        }
    }
}

private struct LineDiagram: View {
    let line: SubwayLine
    let stations: [String]
    let trains: [PlacedTrain]
    var selected: Int? = nil
    let onStation: (Int) -> Void
    let onSelect: (SubwayTrain) -> Void

    var body: some View {
        let tint = Color.line(line.color)
        VStack(spacing: 0) {
            ForEach(Array(stations.enumerated()), id: \.offset) { index, name in
                StationRow(
                    line: line, name: name, tint: tint,
                    first: index == 0, last: index == stations.count - 1, selected: selected == index
                ) { onStation(index) }
            }
        }
        .padding(.horizontal, sidePadding)
        .overlay {
            GeometryReader { geo in
                let center = sidePadding + sideColumn + trackWidth / 2
                ForEach(trains) { placed in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(tint)
                        .frame(width: 9, height: 14)
                        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Palette.background, lineWidth: 1.5))
                        .position(x: center + (placed.towardStart ? -4 : 4),
                                  y: (CGFloat(placed.row) + 0.5) * rowHeight + (placed.towardStart ? -12 : 12))
                        .animation(.easeInOut(duration: 0.6), value: placed.row)
                        .allowsHitTesting(false)
                }
                ForEach(trains) { placed in
                    Button {
                        onSelect(placed.train)
                    } label: {
                        TrainChip(line: line, placed: placed)
                    }
                    .buttonStyle(PressStyle(scale: 0.92))
                    .position(
                        x: placed.towardStart
                            ? sidePadding + sideColumn / 2
                            : geo.size.width - sidePadding - sideColumn / 2,
                        y: (CGFloat(placed.row) + 0.5) * rowHeight
                    )
                    .animation(.easeInOut(duration: 0.6), value: placed.row)
                }
            }
        }
    }
}

/// 역 한 줄: 가운데 복선(왼쪽 짙은 선로=위로, 오른쪽 옅은 선로=아래로)과 역 표시, 역 이름과 환승 배지
private struct StationRow: View {
    let line: SubwayLine
    let name: String
    let tint: Color
    let first: Bool
    let last: Bool
    var selected = false
    let action: () -> Void

    private var transfers: [SubwayLine] {
        (RouteFinder.shared.stationLines[name] ?? []).filter { $0.id != line.id }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Color.clear.frame(width: sideColumn)
                ZStack {
                    HStack(spacing: 4) {
                        lane(strong: true)
                        lane(strong: false)
                    }
                    // 일반역: 선로를 가로지르는 흰 막대. 환승역: 만나는 노선 색을 나란히 넣은 알약(차콜 테두리).
                    if transfers.isEmpty {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(selected ? tint : Palette.background)
                            .frame(width: 18, height: 8)
                            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(tint, lineWidth: 2))
                    } else {
                        let colors = ([line] + transfers.prefix(3)).map { Color.line($0.color) }
                        HStack(spacing: 0) {
                            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                                Rectangle().fill(c)
                            }
                        }
                        .frame(width: 26, height: 14)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Palette.background, lineWidth: 1.5).padding(1.5))
                        .overlay(Capsule().stroke(selected ? Palette.accent : Palette.ink, lineWidth: 2))
                    }
                }
                .frame(width: trackWidth)
                HStack(spacing: 6) {
                    Text(name)
                        .font(.pre(16, selected ? .semibold : (transfers.isEmpty ? .regular : .medium)))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                    if !transfers.isEmpty {
                        HStack(spacing: 2) {
                            ForEach(Array(transfers.prefix(3))) { other in
                                LineBadge(line: other, size: 15)
                            }
                            if transfers.count > 3 {
                                Text("+\(transfers.count - 3)")
                                    .font(.pre(10.5, .semibold))
                                    .foregroundStyle(Palette.sub)
                            }
                        }
                    }
                }
                .padding(.leading, 10)
                Spacer(minLength: sideColumn)
            }
            .frame(height: rowHeight)
            .background(selected ? Palette.raised : Color.clear)
            .animation(.easeOut(duration: 0.15), value: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(transfers.isEmpty ? "\(name)역" : "\(name)역, 환승 \(transfers.map(\.name).joined(separator: ", "))")
    }

    private func lane(strong: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(first ? Color.clear : tint.opacity(strong ? 1 : 0.45)).frame(width: 4)
            Rectangle().fill(last ? Color.clear : tint.opacity(strong ? 1 : 0.45)).frame(width: 4)
        }
    }
}

private struct TrainChip: View {
    let line: SubwayLine
    let placed: PlacedTrain

    /// 노선색 열차 기호와 진행 방향 화살표
    private func tramMark(tint: Color, up: Bool) -> some View {
        VStack(spacing: 1) {
            Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(size: 6))
                .foregroundStyle(tint)
            Image(systemName: "tram.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.onColor(hex: line.color))
                .frame(width: 16, height: 16)
                .background(tint, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var label: String {
        let d = SubwayLine.normalize(placed.train.destination)
        if d.isEmpty { return placed.train.number }
        return d.hasSuffix("순환") ? String(d.prefix(2)) : d
    }

    var body: some View {
        let tint = Color.line(line.color)
        let up = placed.towardStart
        // 이번정거장 모티브: 노선색 테두리의 작은 열차 카드(행선지 + 열차 번호), 옆에 열차 기호와 진행 방향
        HStack(spacing: 4) {
            if !up { Spacer(minLength: 0) }
            if !up { tramMark(tint: tint, up: up) }
            VStack(spacing: 0) {
                HStack(spacing: 2) {
                    Text(label)
                        .font(.pre(11.5, .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if placed.train.express {
                        Text("급").font(.pre(9.5, .bold)).foregroundStyle(Palette.error)
                    }
                }
                if !placed.train.number.isEmpty {
                    Text(placed.train.number)
                        .font(.num(9.5, .regular))
                        .foregroundStyle(Palette.sub)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 5)
            .frame(minWidth: 40, minHeight: 30)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(tint, lineWidth: 1.5))
            if up { tramMark(tint: tint, up: up) }
            if up { Spacer(minLength: 0) }
        }
        .padding(.horizontal, 3)
        .frame(width: sideColumn - 2, height: 40)
        .opacity(placed.train.estimated ? 0.6 : 1)
        .contentShape(Rectangle())
        .accessibilityLabel("\(label)행 열차, \(placed.train.statusText)")
    }
}

/// 전체 노선 목록.
struct LinePickerSheet: View {
    @EnvironmentObject private var store: TrainStore
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void
    @State private var query = ""
    @State private var pickerCity = "서울"

    private func matches(_ line: SubwayLine) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        return line.name.contains(q) || line.short.contains(q)
            || line.segments.contains { $0.contains { $0.contains(q) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Text("노선 선택")
                        .font(.pre(17, .semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                }
                .overlay(alignment: .trailing) {
                    CircleButton(icon: "xmark", tint: Palette.sub, fill: Palette.raised, label: "닫기") { dismiss() }
                        .scaleEffect(0.85)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Palette.sub)
                    TextField("노선이나 역 이름", text: $query)
                        .font(.pre(15, .regular))
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Palette.raised, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .padding(.horizontal, 16)

                // 도시 고르기
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(store.catalog.cities, id: \.self) { c in
                            Chip(title: c, selected: c == pickerCity) { pickerCity = c }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.top, 4)

                // 검색어가 있으면 모든 도시에서 찾는다
                let pool = query.trimmingCharacters(in: .whitespaces).isEmpty ? store.catalog.lines(in: pickerCity) : store.catalog.lines
                if pickerCity == "서울" && query.trimmingCharacters(in: .whitespaces).isEmpty {
                    let numbered = pool.filter { $0.short.count == 1 && $0.short.first?.isNumber == true && matches($0) }
                    let others = pool.filter { !($0.short.count == 1 && $0.short.first?.isNumber == true) && matches($0) }
                    if !numbered.isEmpty { pickerSection("수도권 전철", numbered) }
                    if !others.isEmpty { pickerSection("광역·경전철", others) }
                } else {
                    let found = pool.filter { matches($0) }
                    ForEach(store.catalog.cities.filter { c in found.contains { $0.cityName == c } }, id: \.self) { c in
                        pickerSection(c == "서울" ? "서울·수도권" : "\(c) 도시철도", found.filter { $0.cityName == c })
                    }
                }
                Color.clear.frame(height: 30)
            }
        }
        .background(Palette.surface.ignoresSafeArea())
        .onAppear { pickerCity = store.city }
    }

    /// 노선 설명: 처음–끝 역, 실시간이 없으면 덧붙인다
    private func subtitle(_ line: SubwayLine) -> String {
        let main = line.segments.first ?? []
        let range = line.loop ? "순환" : "\(main.first ?? "") – \(main.last ?? "")"
        return line.live == nil ? "\(range) · 실시간 없음" : range
    }

    private func pickerSection(_ title: String, _ lines: [SubwayLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.section)
                .foregroundStyle(Palette.sub)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 4)
            ForEach(Array(lines.enumerated()), id: \.element.id) { order, line in
                let on = line.id == store.selectedLineID
                if order > 0 { RowDivider(inset: 64) }
                Button {
                    onPick(line.id)
                } label: {
                    HStack(spacing: 12) {
                        LineBadge(line: line, size: 28)
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.name)
                                .font(.pre(16, on ? .semibold : .regular))
                                .foregroundStyle(Palette.ink)
                            Text(subtitle(line))
                                .font(.caption13)
                                .foregroundStyle(Palette.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        // 고른 노선: 채운 원에 체크, 나머지: 빈 원(iOS 선택 목록처럼)
                        ZStack {
                            Circle()
                                .stroke(on ? Palette.accent : Palette.hairline, lineWidth: 1.5)
                                .frame(width: 22, height: 22)
                            if on {
                                Circle().fill(Palette.accent).frame(width: 22, height: 22)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct SubwayTrainSheet: View {
    let line: SubwayLine
    let train: SubwayTrain

    var body: some View {
        let dest = SubwayLine.normalize(train.destination)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    LineBadge(line: line, size: 22)
                    Text(train.estimated ? "\(line.name) · 미리보기 열차" : "\(line.name) · 열차 \(train.number)")
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                        .monospacedDigit()
                }
                Text(dest.isEmpty ? line.name : (dest.hasSuffix("순환") ? dest : "\(dest)행"))
                    .font(.titleL)
                    .foregroundStyle(Palette.ink)
                Text(train.statusText)
                    .font(.body15)
                    .foregroundStyle(Palette.sub)
            }
            .padding(.top, 28)
            .padding(.bottom, 12)

            // 칸 그림: 약냉방칸(서울교통공사 안내 기준)과 칸별 혼잡도
            CarStrip(line: line)
                .padding(.vertical, 12)

            VStack(spacing: 0) {
                DetailRow(label: "행선지", value: dest.isEmpty ? "-" : (dest.hasSuffix("순환") ? dest : "\(dest)행"))
                Divider().overlay(Palette.hairline)
                DetailRow(label: "운행", value: train.express ? "급행" : "일반")
                Divider().overlay(Palette.hairline)
                DetailRow(label: "막차", value: train.lastCar ? "막차예요" : "아니에요")
                Divider().overlay(Palette.hairline)
                DetailRow(label: "위치 받은 시각", value: train.receivedAt.map { KST.hms($0) } ?? "없음 (미리보기)")
            }
            .padding(.horizontal, 4)
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.background.ignoresSafeArea())
    }
}


/// 열차 칸 그림: 칸 수만큼 그리고 약냉방칸을 표시. 칸별 혼잡도는 데이터가 연결되면 색으로 칠한다.
private struct CarStrip: View {
    let line: SubwayLine

    /// 서울교통공사 안내(2024년 보도 기준): 1·3·4호선 4·7번째, 5·6·7호선 4·5번째, 8호선 3·4번째. 2호선은 운영하지 않음.
    private var weakCooling: [Int]? {
        switch line.id {
        case "1", "3", "4": return [4, 7]
        case "5", "6", "7": return [4, 5]
        case "8": return [3, 4]
        default: return nil
        }
    }

    private var cars: Int {
        switch line.id {
        case "1", "2", "3", "4": return 10
        case "5", "6", "7": return 8
        case "8", "9": return 6
        default: return 6
        }
    }

    var body: some View {
        let tint = Color.line(line.color)
        VStack(alignment: .leading, spacing: 8) {
            Text("칸 안내")
                .font(.section)
                .foregroundStyle(Palette.sub)
            HStack(spacing: 3) {
                ForEach(1...cars, id: \.self) { k in
                    let weak = weakCooling?.contains(k) == true
                    VStack(spacing: 2) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(weak ? Color(hex: "#DCEBFA") : Palette.raised)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(tint.opacity(0.6), lineWidth: 1)
                            if weak {
                                Image(systemName: "snowflake").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(hex: "#3B82C4"))
                            }
                        }
                        .frame(height: 22)
                        Text("\(k)").font(.num(10, .regular)).foregroundStyle(Palette.faint)
                    }
                }
            }
            Group {
                if let weak = weakCooling {
                    Text("❄︎ 약냉방칸: \(weak.map { "\($0)번째" }.joined(separator: "·")) 칸 (서울교통공사 안내 기준)")
                } else if line.id == "2" {
                    Text("2호선은 약냉방칸을 따로 운영하지 않아요")
                } else {
                    Text("이 노선의 약냉방칸 정보는 아직 없어요")
                }
            }
            .font(.caption13)
            .foregroundStyle(Palette.sub)
            Text("칸별 혼잡도는 혼잡도 데이터(SK Open API)를 연결하면 칸마다 여유·보통·혼잡 색으로 보여 드려요")
                .font(.caption13)
                .foregroundStyle(Palette.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
