import SwiftUI

/// 지하철 화면에서 띄우는 시트 종류.
enum SubwaySheet: Identifiable {
    case lines
    case search
    case train(SubwayTrain)
    case station(segment: Int, index: Int)
    case route(from: String, to: String)

    var id: String {
        switch self {
        case .lines: return "lines"
        case .search: return "search"
        case .train(let train): return "train-\(train.id)"
        case .station(let segment, let index): return "station-\(segment)-\(index)"
        case .route(let from, let to): return "route-\(from)-\(to)"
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
            case "route": sheet = .route(from: "서울", to: "판교")
            case "lines": sheet = .lines
            case "routehere": sheet = .route(from: "", to: "판교")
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
                    sheet = .route(from: asOrigin ? name : "", to: asOrigin ? "" : name)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        case .route(let from, let to):
            RouteSheet(from: from, to: to, askDestinationFirst: !from.isEmpty && to.isEmpty)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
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
        store.selectedLineID = target.id
        segment = spot.segment
        sheet = .station(segment: spot.segment, index: spot.index)
    }

    /// 노선색으로 칠한 머리. 역 안 노선 표지판처럼 보이게 한다.
    private func header(_ line: SubwayLine) -> some View {
        let tint = Color(hex: line.color)
        let ink = Color.onColor(hex: line.color)
        let source = store.subwaySource[line.id] ?? .preview
        let count = store.subway[line.id]?.count ?? 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button {
                    sheet = .lines
                } label: {
                    HStack(spacing: 8) {
                        Text(line.name)
                            .font(.pre(30, .bold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .heavy))
                            .foregroundStyle(ink.opacity(0.7))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("노선 바꾸기, 지금 \(line.name)")

                Spacer(minLength: 4)
                CircleButton(icon: "magnifyingglass", tint: ink, fill: ink.opacity(0.18), label: "역 찾기") {
                    sheet = .search
                }
                CircleButton(icon: "arrow.triangle.turn.up.right.diamond.fill", tint: ink, fill: ink.opacity(0.18), label: "가는 길 알아보기") {
                    sheet = .route(from: "", to: "")
                }
            }

            HStack(spacing: 7) {
                switch source {
                case .live:
                    LiveDot(color: ink)
                    Text("실시간")
                case .preview:
                    Text("미리보기")
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                    Text("연결 실패 · 미리보기")
                }
                if let updated = store.subwayUpdated[line.id] {
                    Text("· \(KST.hm(updated)) 기준 · \(count)대 운행 중")
                        .monospacedDigit()
                }
            }
            .font(.pre(13.5, .semibold))
            .foregroundStyle(ink.opacity(0.85))

            if line.segments.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(0..<line.segments.count, id: \.self) { i in
                            let on = i == min(segment, line.segments.count - 1)
                            Button {
                                segment = i
                            } label: {
                                Text(line.segmentTitle(i))
                                    .font(.pre(13.5, on ? .bold : .semibold))
                                    .foregroundStyle(on ? tint : ink)
                                    .padding(.horizontal, 13)
                                    .frame(height: 32)
                                    .background(on ? ink : ink.opacity(0.18), in: Capsule())
                            }
                            .buttonStyle(PressStyle(scale: 0.95))
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.horizontal, -20)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.ignoresSafeArea(edges: .top))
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
                        line: line, stations: stations, trains: trains,
                        onStation: { sheet = .station(segment: si, index: $0) },
                        onSelect: { sheet = .train($0) }
                    )
                    .padding(.top, 6)
                    footer(line)
                } header: {
                    DiagramHeader(
                        upTitle: loopMain ? "외선순환" : "\(stations.first ?? "") 방면",
                        downTitle: loopMain ? "내선순환" : "\(stations.last ?? "") 방면",
                        upCount: up,
                        downCount: trains.count - up
                    )
                }
            }
        }
    }

    private func footer(_ line: SubwayLine) -> some View {
        let source = store.subwaySource[line.id] ?? .preview
        let text: String
        switch source {
        case .live:
            text = "서울 열린데이터광장 실시간 열차 위치예요. 20초마다 새로 받아요. 역을 누르면 도착 정보가 나와요."
        case .preview:
            text = line.live == nil
                ? "이 노선은 실시간 위치가 공개되지 않아 운행 간격으로 만든 미리보기를 보여 줘요. 실제 열차 위치와 달라요."
                : "인증키가 없어 운행 간격으로 만든 미리보기를 보여 주고 있어요. 실제 열차 위치와 달라요."
        case .failed(let message):
            text = "실시간 정보를 받지 못해 미리보기를 보여 주고 있어요. (\(message))"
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
private let trackWidth: CGFloat = 26
private let sidePadding: CGFloat = 10
private let rowHeight: CGFloat = 58

private struct DiagramHeader: View {
    let upTitle: String
    let downTitle: String
    let upCount: Int
    let downCount: Int

    var body: some View {
        HStack(spacing: 0) {
            side(icon: "arrow.up", title: upTitle, count: upCount)
            Spacer(minLength: 8)
            side(icon: "arrow.down", title: downTitle, count: downCount)
        }
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(Palette.background)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
    }

    private func side(icon: String, title: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .heavy))
            Text(title)
                .font(.pre(13, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("\(count)대")
                .font(.pre(13, .semibold))
                .foregroundStyle(Palette.sub)
                .monospacedDigit()
        }
        .foregroundStyle(Palette.ink)
    }
}

private struct LineDiagram: View {
    let line: SubwayLine
    let stations: [String]
    let trains: [PlacedTrain]
    let onStation: (Int) -> Void
    let onSelect: (SubwayTrain) -> Void

    var body: some View {
        let tint = Color(hex: line.color)
        VStack(spacing: 0) {
            ForEach(Array(stations.enumerated()), id: \.offset) { index, name in
                StationRow(
                    line: line, name: name, tint: tint,
                    first: index == 0, last: index == stations.count - 1
                ) { onStation(index) }
            }
        }
        .padding(.horizontal, sidePadding)
        .overlay {
            GeometryReader { geo in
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

private struct StationRow: View {
    let line: SubwayLine
    let name: String
    let tint: Color
    let first: Bool
    let last: Bool
    let action: () -> Void

    private var transfers: [SubwayLine] {
        (RouteFinder.shared.stationLines[name] ?? []).filter { $0.id != line.id }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Color.clear.frame(width: sideColumn)
                ZStack {
                    VStack(spacing: 0) {
                        Rectangle().fill(first ? Color.clear : tint).frame(width: 6)
                        Rectangle().fill(last ? Color.clear : tint).frame(width: 6)
                    }
                    Circle()
                        .fill(Palette.surface)
                        .frame(width: transfers.isEmpty ? 12 : 16, height: transfers.isEmpty ? 12 : 16)
                        .overlay(Circle().stroke(transfers.isEmpty ? tint : Palette.ink, lineWidth: 3))
                }
                .frame(width: trackWidth)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.pre(16, .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !transfers.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(Array(transfers.prefix(4))) { other in
                                LineBadge(line: other, size: 15)
                            }
                        }
                    }
                }
                .padding(.leading, 10)
                Spacer(minLength: sideColumn)
            }
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct TrainChip: View {
    let line: SubwayLine
    let placed: PlacedTrain

    private var label: String {
        let d = SubwayLine.normalize(placed.train.destination)
        if d.isEmpty { return placed.train.number }
        return d.hasSuffix("순환") ? String(d.prefix(2)) : d
    }

    var body: some View {
        let tint = Color(hex: line.color)
        let ink = Color.onColor(hex: line.color)
        HStack(spacing: 4) {
            Image(systemName: "tram.fill")
                .font(.system(size: 11, weight: .semibold))
            Text(label)
                .font(.pre(12.5, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if placed.train.express {
                Text("급")
                    .font(.pre(10, .bold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 3)
                    .background(ink, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            }
            Image(systemName: placed.towardStart ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(size: 7))
                .opacity(0.8)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 9)
        .frame(height: 28)
        .frame(maxWidth: sideColumn - 6)
        .fixedSize(horizontal: true, vertical: false)
        .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: tint.opacity(placed.train.estimated ? 0.15 : 0.45), radius: 6, y: 2)
        .opacity(placed.train.estimated ? 0.88 : 1)
        .contentShape(Rectangle())
        .accessibilityLabel("\(label)행 열차, \(placed.train.statusText)")
    }
}

/// 전체 노선 목록.
struct LinePickerSheet: View {
    @EnvironmentObject private var store: TrainStore
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void

    var body: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: "어느 노선을 볼까요?") { dismiss() }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(store.catalog.lines) { line in
                        let on = line.id == store.selectedLineID
                        Button {
                            onPick(line.id)
                        } label: {
                            HStack(spacing: 10) {
                                LineBadge(line: line, size: 30)
                                Text(line.name)
                                    .font(.pre(15.5, .semibold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Spacer(minLength: 0)
                                if line.live == nil {
                                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Palette.faint)
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 60)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(on ? Color(hex: line.color) : Color.clear, lineWidth: 2.5)
                            )
                        }
                        .buttonStyle(PressStyle(scale: 0.96))
                    }
                }
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 11))
                    Text("이 표시가 붙은 노선은 실시간 위치가 공개되지 않아서 운행 간격으로 만든 미리보기로만 보여 드려요.")
                }
                .font(.pre(13))
                .foregroundStyle(Palette.sub)
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
        .background(Palette.background.ignoresSafeArea())
    }
}

struct SubwayTrainSheet: View {
    let line: SubwayLine
    let train: SubwayTrain

    var body: some View {
        let tint = Color(hex: line.color)
        let ink = Color.onColor(hex: line.color)
        let dest = SubwayLine.normalize(train.destination)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(line.name)
                        .font(.pre(13, .bold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(ink, in: Capsule())
                    Text(train.estimated ? "미리보기 열차" : "열차 \(train.number)")
                        .font(.pre(14, .semibold))
                        .foregroundStyle(ink.opacity(0.8))
                    Spacer()
                }
                Text(dest.isEmpty ? line.name : (dest.hasSuffix("순환") ? dest : "\(dest)행"))
                    .font(.pre(30, .bold))
                    .foregroundStyle(ink)
                Text(train.statusText)
                    .font(.pre(16, .semibold))
                    .foregroundStyle(ink.opacity(0.85))
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.top, 28)

            VStack(spacing: 0) {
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
