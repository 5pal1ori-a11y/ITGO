import AppIntents
import SwiftUI
import WidgetKit

// 홈 화면·잠금화면 위젯: 고른 역의 다음 열차.
// 위젯은 자주 새로 받을 수 없어서(시스템이 횟수를 제한한다) 받은 지 4분이 지나면 흐리게 하고 새로 고침을 권한다.

struct StationEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "역"
    static var defaultQuery = StationQuery()

    /// "노선ID|역 이름"
    var id: String
    var name: String
    var lineName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(lineName)")
    }

    static func make(_ item: (lineID: String, station: String, lineName: String)) -> StationEntity {
        StationEntity(id: NextTrains.key(lineID: item.lineID, station: item.station), name: item.station, lineName: item.lineName)
    }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        identifiers.compactMap { id in
            guard let parts = NextTrains.split(id), let line = NextTrains.line(parts.lineID),
                  line.spot(named: parts.station) != nil else { return nil }
            return StationEntity(id: id, name: parts.station, lineName: line.name)
        }
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        NextTrains.stations(matching: string).map(StationEntity.make)
    }

    /// 처음 고를 때 보여 주는 역: 타는 사람이 많은 역 몇 곳
    func suggestedEntities() async throws -> [StationEntity] {
        let picks = ["2|강남", "1|서울", "2|홍대입구", "2|잠실", "2|사당", "3|고속터미널", "5|여의도", "shinbundang|판교", "2|신도림", "1|용산"]
        return try await entities(for: picks)
    }

    func defaultResult() async -> StationEntity? {
        try? await entities(for: ["2|강남"]).first
    }
}

struct StationBoardIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "역 고르기"
    static var description = IntentDescription("다음 열차를 볼 역을 골라요.")

    @Parameter(title: "역")
    var station: StationEntity?
}

/// 위젯의 새로 고침 단추. 실행이 끝나면 시스템이 위젯을 다시 그린다.
struct RefreshBoardIntent: AppIntent {
    static var title: LocalizedStringResource = "새로 고침"

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: NextTrainsWidget.kind)
        return .result()
    }
}

struct BoardEntry: TimelineEntry {
    let date: Date
    let board: StationBoard
    let stale: Bool
}

struct BoardProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BoardEntry {
        BoardEntry(date: Date(), board: NextTrains.sample, stale: false)
    }

    func snapshot(for configuration: StationBoardIntent, in context: Context) async -> BoardEntry {
        if context.isPreview { return placeholder(in: context) }
        return BoardEntry(date: Date(), board: await load(configuration), stale: false)
    }

    func timeline(for configuration: StationBoardIntent, in context: Context) async -> Timeline<BoardEntry> {
        let board = await load(configuration)
        let now = Date()
        let entries = [
            BoardEntry(date: now, board: board, stale: false),
            BoardEntry(date: now.addingTimeInterval(4 * 60), board: board, stale: board.state == .live),
        ]
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60)))
    }

    private func load(_ configuration: StationBoardIntent) async -> StationBoard {
        let key = configuration.station?.id ?? "2|강남"
        let parts = NextTrains.split(key) ?? ("2", "강남")
        return await NextTrains.board(lineID: parts.0, station: parts.1)
    }
}

private struct RefreshButton: View {
    var body: some View {
        Button(intent: RefreshBoardIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .background(.quaternary, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("새로 고침")
    }
}

private struct BoardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoardEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                BoardMediumView(board: entry.board, stale: entry.stale) { RefreshButton() }
            case .accessoryRectangular:
                BoardLockView(board: entry.board, stale: entry.stale)
            case .accessoryInline:
                Text(entry.stale ? "\(entry.board.station) 새로 고침 필요" : entry.board.inlineText)
            default:
                BoardSmallView(board: entry.board, stale: entry.stale) { RefreshButton() }
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
        .widgetURL(URL(string: "itgo://line?id=\(entry.board.lineID)"))
    }
}

struct NextTrainsWidget: Widget {
    static let kind = "NextTrains"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: StationBoardIntent.self, provider: BoardProvider()) { entry in
            BoardWidgetView(entry: entry)
        }
        .configurationDisplayName("다음 열차")
        .description("고른 역으로 들어오는 열차를 방향별로 보여 줘요.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
