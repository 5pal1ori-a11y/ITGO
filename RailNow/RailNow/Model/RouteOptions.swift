import CoreLocation
import Foundation

/// 추천 경로 하나: 걷는 길 + 지하철 경로 + 예상 요금.
struct RouteOption: Identifiable {
    enum Tag: String {
        case fastest = "최단 시간"
        case fewestTransfers = "최소 환승"
        case cheapest = "최저 요금"
        case leastWalk = "최소 도보"
    }

    let id: String
    let plan: RoutePlan
    let walk: NearStation?
    let walkMinutes: Int
    let fare: Int
    let km: Double
    var tags: [Tag] = []

    var start: String { plan.legs.first?.from ?? "" }
    var totalMinutes: Int { plan.totalMinutes + walkMinutes }
    /// 요금 계산은 수도권 기준이라, 다른 도시 노선이 끼면 금액을 보여 주지 않는다.
    var fareText: String {
        plan.legs.allSatisfy({ $0.line.cityName == "서울" }) ? "\(fare.formatted())원" : "도시 요금"
    }

}

/// 출발역 후보(내 위치 근처 역들)와 찾는 방식(빠르게·덜 갈아타게·비싼 노선 피하기)을 바꿔 가며 경로를 만들고,
/// 시간·요금·환승·걷는 시간을 비교해 쓸 만한 것만 추린다. 외부 서비스 없이 기기 안에서 계산한다.
enum RoutePlanner {
    /// 기본 운임보다 따로 더 받는 노선(대략값). 신분당선·GTX-A는 별도 운임이 붙는다.
    private static let surcharge: [String: Int] = ["shinbundang": 1000, "gtx-a": 2000]

    /// directWalk: 내 위치에서 도착역까지 그냥 걸어가는 시간(분). 주면 그보다 느리거나,
    /// 타는 역까지 걷는 시간이 그보다 긴 길은 뺀다(걸어가는 편이 나으므로).
    static func options(starts: [(name: String, walk: NearStation?, walkMinutes: Int)], to: String, directWalk: Int? = nil) -> [RouteOption] {
        let finder = RouteFinder.shared
        let variants: [(cost: Double, avoid: Set<String>)] = [
            (RouteFinder.transferMinutes, []),          // 가장 빠르게
            (14, []),                                    // 갈아타기를 많이 싫어하게
            (RouteFinder.transferMinutes, ["shinbundang", "gtx-a"]),  // 비싼 노선 피하기
        ]
        var seen = Set<String>()
        var list: [RouteOption] = []
        for start in starts where start.name != to {
            for variant in variants {
                guard let plan = finder.plan(from: start.name, to: to, transferCost: variant.cost, avoid: variant.avoid) else { continue }
                let key = start.name + "|" + plan.legs.map { "\($0.line.id)>\($0.to)" }.joined(separator: ",")
                guard seen.insert(key).inserted else { continue }
                let km = distanceKm(plan)
                list.append(RouteOption(
                    id: key, plan: plan, walk: start.walk, walkMinutes: start.walkMinutes,
                    fare: fare(km: km, plan: plan), km: km
                ))
            }
        }
        guard !list.isEmpty else { return [] }

        // 그냥 걸어가는 것보다 빠르지 않은 길, 타는 역까지가 도착역보다 먼 길은 뺀다.
        if let directWalk {
            list.removeAll { $0.totalMinutes >= directWalk - 2 || $0.walkMinutes >= directWalk }
            guard !list.isEmpty else { return [] }
        }

        func best(_ better: (RouteOption, RouteOption) -> Bool) -> String? {
            list.min(by: better)?.id
        }
        let fastest = best { $0.totalMinutes < $1.totalMinutes }
        let fewest = best { ($0.plan.transfers, $0.totalMinutes) < ($1.plan.transfers, $1.totalMinutes) }
        let cheapest = best { ($0.fare, $0.totalMinutes) < ($1.fare, $1.totalMinutes) }
        let leastWalk = starts.count > 1 ? best { ($0.walkMinutes, $0.totalMinutes) < ($1.walkMinutes, $1.totalMinutes) } : nil

        for i in list.indices {
            if list[i].id == fastest { list[i].tags.append(.fastest) }
            if list[i].id == fewest, list[fastIndex(list, fastest)].plan.transfers > list[i].plan.transfers || list[i].id == fastest {
                list[i].tags.append(.fewestTransfers)
            }
            if list[i].id == cheapest, list[fastIndex(list, fastest)].fare > list[i].fare || list[i].id == fastest {
                list[i].tags.append(.cheapest)
            }
            if let leastWalk, list[i].id == leastWalk, list[fastIndex(list, fastest)].walkMinutes > list[i].walkMinutes {
                list[i].tags.append(.leastWalk)
            }
        }

        // 가장 빠른 길보다 20분 넘게 더 걸리는 길은 요금이 싸도 추천하지 않는다.
        let fastestMinutes = list.map(\.totalMinutes).min() ?? 0
        list.removeAll { $0.totalMinutes > fastestMinutes + 20 }
        // 걸어서 25분 넘게 가야 하는 역에서 타는 길은 빼되, 그것밖에 없으면 남긴다.
        if list.contains(where: { $0.walkMinutes <= 25 }) {
            list.removeAll { $0.walkMinutes > 25 }
        }

        // 다른 길보다 모든 면에서 못한 길은 뺀다(추천 이유가 붙은 길은 남긴다).
        let kept = list.filter { option in
            if !option.tags.isEmpty { return true }
            return !list.contains { other in
                other.id != option.id
                    && other.totalMinutes <= option.totalMinutes && other.fare <= option.fare
                    && other.plan.transfers <= option.plan.transfers && other.walkMinutes <= option.walkMinutes
            }
        }
        return Array(kept.sorted { ($0.tags.isEmpty ? 1 : 0, $0.totalMinutes) < ($1.tags.isEmpty ? 1 : 0, $1.totalMinutes) }.prefix(4))
    }

    private static func fastIndex(_ list: [RouteOption], _ id: String?) -> Int {
        list.firstIndex { $0.id == id } ?? 0
    }

    /// 역 좌표를 이은 거리(km). 실제 선로 길이보다 조금 짧게 나온다.
    static func distanceKm(_ plan: RoutePlan) -> Double {
        var meters = 0.0
        for leg in plan.legs {
            var previous: CLLocation?
            for name in leg.stations {
                guard let c = leg.line.coords[name], c.count == 2 else { continue }
                let here = CLLocation(latitude: c[0], longitude: c[1])
                if let previous { meters += previous.distance(from: here) }
                previous = here
            }
        }
        return meters * 1.1 / 1000   // 선로가 굽은 만큼 10% 더한다
    }

    /// 수도권 전철 교통카드 성인 운임(대략): 10km까지 1,550원, 50km까지 5km마다 100원, 그 뒤로 8km마다 100원.
    static func fare(km: Double, plan: RoutePlan) -> Int {
        var fare = 1550
        if km > 10 {
            let mid = min(km, 50) - 10
            fare += Int((mid / 5).rounded(.up)) * 100
        }
        if km > 50 {
            fare += Int(((km - 50) / 8).rounded(.up)) * 100
        }
        var lines = Set<String>()
        for leg in plan.legs { lines.insert(leg.line.id) }
        for id in lines { fare += surcharge[id] ?? 0 }
        return fare
    }
}
