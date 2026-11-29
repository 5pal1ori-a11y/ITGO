import SwiftUI

/// 빠른하차: 내리거나 갈아탈 때 계단·에스컬레이터·엘리베이터에 가장 가까운 문(칸-문 번호).
/// 국가철도공단 빠른하차 정보를 잇고 서버(/itgo/exit)로 받는다. 서버가 없으면 보여 주지 않는다.
struct FastExit: Decodable, Hashable {
    let line: String
    let station: String
    let dir: String
    let toward: String
    let door: String
    let facility: String
    let place: String
    let floor: String

    /// "엘리베이터" 처럼 짧은 설명. 위치 이름이 "역삼 방면8-1" 처럼 방면·문 번호만 되풀이하면 뺀다.
    var label: String {
        let extra = place.contains("방면") || place.contains(door) ? "" : place
        return [facility, extra].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

@MainActor
final class FastExitStore: ObservableObject {
    static let shared = FastExitStore()

    @Published private(set) var byStation: [String: [FastExit]] = [:]
    private var asked = Set<String>()

    private struct Reply: Decodable { let items: [FastExit] }

    /// 역의 빠른하차 정보를 한 번만 받는다(앱을 켜 둔 동안 기억).
    func load(_ station: String) async {
        guard !station.isEmpty, !asked.contains(station),
              let url = Backend.url("exit", [URLQueryItem(name: "station", value: station)]) else { return }
        asked.insert(station)
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { asked.remove(station); return }
            byStation[station] = try JSONDecoder().decode(Reply.self, from: data).items
        } catch {
            asked.remove(station)
        }
    }

    /// `previous`역에서 `line`을 타고 와서 `station`에 내릴 때 쓸 빠른하차(최대 2개).
    /// 열차가 가는 방향(방면)이 맞는 것만 고른다. 방향을 알 수 없으면 아무것도 보여 주지 않는다.
    func best(at station: String, line: SubwayLine, previous: String, nextLine: SubwayLine?) -> [FastExit] {
        guard let items = byStation[station], !items.isEmpty else { return [] }
        let ahead = Self.ahead(line: line, from: previous, to: station)
        guard !ahead.isEmpty else { return [] }

        let matched = items.filter { item in
            guard Self.sameLine(item.line, line) else { return false }
            let toward = item.toward.replacingOccurrences(of: "방면", with: "").replacingOccurrences(of: "방향", with: "")
            return !toward.isEmpty && ahead.contains { toward.contains($0) }
        }

        func score(_ item: FastExit) -> Int {
            let text = item.facility + item.place
            if let nextLine {
                if text.contains(nextLine.name) || text.contains(nextLine.short) { return 0 }
                if text.contains("환승") { return 1 }
                return 3
            }
            if text.contains("출구") || text.contains("에스컬레이터") { return 0 }
            if text.contains("계단") || text.contains("엘리베이터") { return 1 }
            return 2
        }

        var seen = Set<String>()
        return matched.sorted { score($0) < score($1) }.filter { seen.insert($0.door).inserted }.prefix(2).map { $0 }
    }

    private static func sameLine(_ name: String, _ line: SubwayLine) -> Bool {
        let n = name.replacingOccurrences(of: " ", with: "")
        if n.isEmpty { return true }
        return n.contains(line.name) || line.name.contains(n)
    }

    /// 열차가 `station`을 지나 계속 가는 쪽의 역 이름들(방면 이름과 맞춰 보는 데 쓴다).
    private static func ahead(line: SubwayLine, from previous: String, to station: String) -> [String] {
        for seg in line.segments {
            guard let a = seg.firstIndex(of: previous), let b = seg.firstIndex(of: station), a != b else { continue }
            let step = b > a ? 1 : -1
            var out: [String] = []
            var i = b + step
            while out.count < seg.count - 1 {
                if i < 0 || i >= seg.count {
                    guard line.loop else { break }
                    i = (i + seg.count) % seg.count
                }
                if seg[i] == station { break }
                out.append(seg[i])
                i += step
            }
            // 순환선이 아니면 마지막 역(종점)도 방면 이름으로 쓴다.
            if !line.loop, let end = step > 0 ? seg.last : seg.first, !out.contains(end), end != station { out.append(end) }
            if line.loop { out.append(step > 0 ? "외선" : "내선") }
            return out
        }
        return []
    }
}

/// "빠른하차 3-2 · 환승 계단" 한 줄
struct FastExitLine: View {
    @ObservedObject private var exits = FastExitStore.shared
    let station: String
    let line: SubwayLine
    let previous: String
    var nextLine: SubwayLine? = nil
    var onDark = false
    /// 앞에 붙일 짧은 제목(정보가 있을 때만 보인다)
    var title: String? = nil

    var body: some View {
        let list = exits.best(at: station, line: line, previous: previous, nextLine: nextLine)
        Group {
            if !list.isEmpty {
                HStack(spacing: 6) {
                    if let title {
                        Text(title)
                            .font(.caption13)
                            .foregroundStyle(onDark ? .white.opacity(0.7) : Palette.sub)
                            .lineLimit(1)
                            .frame(width: 104, alignment: .leading)
                    }
                    Image(systemName: "door.left.hand.open")
                        .font(.system(size: 11, weight: .bold))
                    Text("빠른하차")
                        .font(.micro)
                    ForEach(list, id: \.self) { item in
                        HStack(spacing: 4) {
                            // 승강장 안전문 번호판: 짙은 바탕에 노란 숫자
                            Text(item.door)
                                .font(.num(12.5, .bold))
                                .foregroundStyle(Color(hex: "#FFD400"))
                                .padding(.horizontal, 5)
                                .frame(height: 18)
                                .background(Color(hex: "#26272A"), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            if !item.label.isEmpty {
                                Text(item.label)
                                    .font(.caption13)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.trailing, 4)
                    }
                }
                .foregroundStyle(onDark ? .white : Palette.ink)
            }
        }
        .task(id: station) { await exits.load(station) }
    }
}
