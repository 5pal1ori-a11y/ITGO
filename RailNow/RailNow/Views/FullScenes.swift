import SwiftUI

// 안내 화면 전체를 채우는 지하철역 그림(잇고가 직접 그린 벡터 그림).
// 위 25%쯤은 안내 띠에, 아래 35%쯤은 정보 띠에 가려지므로 중요한 그림은 가운데(30~70%)에 둔다.

private enum P {
    static let amber = Color(hex: "#FFB400")
    static let ledGreen = Color(hex: "#7CFF8A")
    static let ledRed = Color(hex: "#FF5A4E")
    static let yellow = Color(hex: "#F5C518")
    static let steel = Color(hex: "#8E959E")
    static let steelDark = Color(hex: "#5C636C")
}

/// 저녁 7시~아침 6시는 밤 승강장
private func isNight(_ date: Date) -> Bool {
    let hour = KST.calendar.component(.hour, from: date)
    return hour >= 19 || hour < 6
}

/// 화면 전체 승강장: 천장·형광등 · 타일 벽과 노선색 띠 · 기둥과 벽등 · 전광판 · 역명판 · 의자 · 점자 블록 · 선로.
/// arriving(0~1)이 1에 가까울수록 열차가 선로로 들어와 선다.
struct PlatformFullScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    var arriving: Double = 0
    var destination: String = ""
    var boardTime: String = ""

    var body: some View {
        let tint = Color.line(line.color)
        let a = min(max(arriving, 0), 1)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let night = isNight(context.date)
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let ceilingY = h * 0.22, floorY = h * 0.60, edgeY = h * 0.64, trackTop = h * 0.66, trackBottom = h * 0.82
                ZStack(alignment: .topLeading) {
                    // 벽(낮: 밝은 타일, 밤: 따뜻한 조명)
                    Canvas { ctx, size in
                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(night ? Color(hex: "#1B1E2E") : Color(hex: "#2E3138")))
                        let wall = CGRect(x: 0, y: ceilingY, width: size.width, height: floorY - ceilingY)
                        ctx.fill(Path(wall), with: .linearGradient(
                            Gradient(colors: night ? [Color(hex: "#5A4632"), Color(hex: "#3E3226")] : [Color(hex: "#F5F1E7"), Color(hex: "#E2DCCD")]),
                            startPoint: CGPoint(x: 0, y: wall.minY), endPoint: CGPoint(x: 0, y: wall.maxY)))
                        var grid = Path()
                        let tile: CGFloat = 18
                        var y = wall.minY
                        while y < wall.maxY { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += tile }
                        var x: CGFloat = 0
                        while x < size.width { grid.move(to: CGPoint(x: x, y: wall.minY)); grid.addLine(to: CGPoint(x: x, y: wall.maxY)); x += tile }
                        ctx.stroke(grid, with: .color(night ? .black.opacity(0.18) : .black.opacity(0.07)), lineWidth: 0.6)
                        // 천장 테두리
                        ctx.fill(Path(CGRect(x: 0, y: ceilingY - 10, width: size.width, height: 10)), with: .color(night ? Color(hex: "#2A2C38") : Color(hex: "#8C9098")))
                    }

                    // 형광등(밤에는 따뜻하게 빛남)
                    HStack(spacing: w * 0.12) {
                        ForEach(0..<2, id: \.self) { _ in
                            VStack(spacing: 0) {
                                Rectangle().fill(P.steelDark).frame(width: 2, height: 12)
                                Capsule().fill(night ? Color(hex: "#FFE3A3") : .white).frame(width: w * 0.2, height: 6)
                                    .shadow(color: (night ? Color(hex: "#FFC76B") : .white).opacity(0.9), radius: night ? 14 : 6)
                            }
                        }
                    }
                    .frame(width: w).offset(y: ceilingY)

                    // 노선색 띠
                    Rectangle().fill(tint).frame(width: w, height: 8).offset(y: h * 0.50)

                    // 기둥과 벽등
                    ForEach([0.0, 1.0], id: \.self) { side in
                        let x = side == 0 ? w * 0.04 : w * 0.96 - w * 0.13
                        ZStack(alignment: .top) {
                            Canvas { ctx, size in
                                ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4), with: .linearGradient(
                                    Gradient(colors: night ? [Color(hex: "#6B5640"), Color(hex: "#4A3B2C")] : [Color(hex: "#FFFFFF"), Color(hex: "#E3E1DA")]),
                                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
                                var g = Path()
                                var y: CGFloat = 0
                                while y < size.height { g.move(to: CGPoint(x: 0, y: y)); g.addLine(to: CGPoint(x: size.width, y: y)); y += 12 }
                                ctx.stroke(g, with: .color(.black.opacity(0.08)), lineWidth: 0.6)
                            }
                            Circle().fill(night ? Color(hex: "#FFD98A") : Color(hex: "#FFF6DC"))
                                .frame(width: 10, height: 10)
                                .shadow(color: Color(hex: "#FFC76B").opacity(night ? 1 : 0.4), radius: night ? 16 : 4)
                                .offset(y: h * 0.06)
                        }
                        .frame(width: w * 0.13, height: floorY - ceilingY)
                        .offset(x: x, y: ceilingY)
                    }

                    // 전광판
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(destination.isEmpty ? "다음 열차" : destination)
                                .foregroundStyle(P.ledGreen)
                            Spacer()
                            Text(boardTime.isEmpty ? "--:--" : boardTime)
                                .foregroundStyle(a > 0.6 ? P.ledRed : P.amber)
                                .opacity(a > 0.02 && a < 0.6 ? (sin(t * 5) > -0.4 ? 1 : 0.4) : 1)
                        }
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        if let next {
                            Text("\(station) ▸ \(next)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(width: w * 0.48)
                    .background(Color(hex: "#0E0F11"), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color(hex: "#3A3D42"), lineWidth: 3))
                    .offset(x: w * 0.26, y: h * 0.31)

                    // 역명판(노선 배지 + 역 이름)
                    HStack(spacing: 6) {
                        LineBadge(line: line, size: 20)
                        Text(station).font(.pre(16, .bold)).foregroundStyle(Color(hex: "#14161A"))
                    }
                    .padding(.leading, 4).padding(.trailing, 12)
                    .frame(height: 30)
                    .background(Color.white, in: Capsule())
                    .overlay(Capsule().stroke(tint, lineWidth: 3))
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    .frame(width: w)
                    .offset(y: h * 0.43)

                    // 의자(노선색 셋, 주황 하나)
                    HStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { k in
                            VStack(spacing: 1) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(k == 3 ? Color(hex: "#E8642C") : tint)
                                    .frame(width: 22, height: 20)
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill((k == 3 ? Color(hex: "#C44E1E") : tint).opacity(0.8))
                                    .frame(width: 24, height: 6)
                            }
                        }
                    }
                    .overlay(alignment: .bottom) { Rectangle().fill(P.steelDark).frame(height: 3).offset(y: 6) }
                    .frame(width: w)
                    .offset(y: floorY - 34)

                    // 승강장 바닥과 노란 점자 블록
                    Rectangle().fill(night ? Color(hex: "#55504A") : Color(hex: "#C9CCD1")).frame(width: w, height: edgeY - floorY).offset(y: floorY)
                    Canvas { ctx, size in
                        let y = edgeY - 9
                        ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 8)), with: .color(P.yellow))
                        var x: CGFloat = 2
                        while x < size.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y + 2, width: 4, height: 4)), with: .color(Color(hex: "#D9A800")))
                            x += 8
                        }
                        // 승강장 끝 모서리
                        ctx.fill(Path(CGRect(x: 0, y: edgeY, width: size.width, height: trackTop - edgeY)), with: .color(Color(hex: "#9DA2A8")))
                        // 선로: 자갈 · 침목 · 레일
                        let bed = CGRect(x: 0, y: trackTop, width: size.width, height: trackBottom - trackTop)
                        ctx.fill(Path(bed), with: .color(night ? Color(hex: "#26262A") : Color(hex: "#5A5A5E")))
                        var gx: CGFloat = 0
                        var seed: UInt64 = 7
                        while gx < size.width {
                            seed = seed &* 6364136223846793005 &+ 1442695040888963407
                            let gy = bed.minY + CGFloat(seed % UInt64(max(bed.height, 1)))
                            ctx.fill(Path(ellipseIn: CGRect(x: gx, y: gy, width: 3, height: 2)), with: .color(.white.opacity(0.12)))
                            gx += 5
                        }
                        var sx: CGFloat = 0
                        while sx < size.width {
                            ctx.fill(Path(CGRect(x: sx, y: bed.minY + bed.height * 0.22, width: 10, height: bed.height * 0.56)), with: .color(Color(hex: "#6E5A44")))
                            sx += 22
                        }
                        for fy in [0.32, 0.68] {
                            ctx.fill(Path(CGRect(x: 0, y: bed.minY + bed.height * fy - 2, width: size.width, height: 4)), with: .color(Color(hex: "#B8BCC2")))
                        }
                    }

                    // 들어오는 열차: 선로 위로 미끄러져 들어와 선다
                    trainBody(width: w, height: trackBottom - h * 0.40, tint: tint)
                        .offset(x: w * (1 - a) * 1.3 - w * 0.15, y: h * 0.40)
                        .opacity(a > 0.02 ? 1 : 0)
                }
            }
        }
        .animation(.easeInOut(duration: 1.6), value: arriving)
        .accessibilityHidden(true)
    }

    private func trainBody(width w: CGFloat, height h: CGFloat, tint: Color) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { _ in
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#EEF0F3"), Color(hex: "#B7BCC3")], startPoint: .top, endPoint: .bottom))
                    VStack(spacing: 0) {
                        Spacer()
                        Rectangle().fill(tint).frame(height: 9)
                        Spacer().frame(height: h * 0.14)
                    }
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { k in
                            if k == 1 {
                                // 출입문
                                HStack(spacing: 1) {
                                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: "#D5D9DE")).frame(width: 18)
                                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: "#D5D9DE")).frame(width: 18)
                                }
                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(P.steelDark, lineWidth: 1))
                                .frame(height: h * 0.7)
                            } else {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(LinearGradient(colors: [Color(hex: "#FFF4D6"), Color(hex: "#E2CF97")], startPoint: .top, endPoint: .bottom))
                                    .frame(width: 30, height: h * 0.32)
                                    .offset(y: -h * 0.1)
                            }
                        }
                    }
                }
                .frame(width: w * 0.62, height: h)
            }
        }
    }
}

/// 열차 움직임 상태: 달리는 중 · 감속(0~1, 1이면 거의 멈춤) · 정차
enum RideMotion: Equatable {
    case moving
    case slowing(Double)
    case stopped

    /// 창밖 불빛 속도(1 = 최고)
    var speed: Double {
        switch self {
        case .moving: return 1
        case .slowing(let f): return max(0, 1 - f * f)
        case .stopped: return 0
        }
    }

    /// 창밖이 승강장으로 바뀐 정도(0~1)
    var platform: Double {
        switch self {
        case .moving: return 0
        case .slowing(let f): return max(0, (f - 0.7) / 0.3)
        case .stopped: return 1
        }
    }
}

/// 지상으로 달리는 구간(일부 노선의 확인된 지상·고가역). 이 역에 닿거나 떠나는 구간은 창밖을 하늘로 그린다.
enum AboveGround {
    private static let byLine: [String: Set<String>] = [
        // 1호선: 서울역~청량리 지하 구간 밖은 지상
        "1": [],
        "2": ["신답", "용답", "한양대", "뚝섬", "성수", "건대입구", "구의", "강변", "잠실나루",
              "신도림", "대림", "구로디지털단지", "신대방", "문래", "당산", "도림천"],
        "3": ["지축"],
        "4": ["불암산", "당고개", "상계", "노원", "창동", "동작", "금정", "산본", "수리산", "대야미", "반월",
              "상록수", "한대앞", "중앙", "고잔", "초지", "안산", "신길온천", "정왕", "오이도"],
        "7": ["뚝섬유원지"],
        "arex": ["계양", "검암", "청라국제도시", "영종", "운서"],
    ]
    private static let line1Underground: Set<String> = ["서울", "시청", "종각", "종로3가", "종로5가", "동대문", "동묘앞", "신설동", "제기동", "청량리"]
    private static let wholeLine: Set<String> = ["gyeongui", "gyeongchun"]

    static func contains(lineID: String, from a: String, to b: String?) -> Bool {
        if wholeLine.contains(lineID) { return true }
        if lineID == "1" {
            return !line1Underground.contains(a) && !(b.map { line1Underground.contains($0) } ?? false)
        }
        guard let set = byLine[lineID] else { return false }
        return set.contains(a) || (b.map { set.contains($0) } ?? false)
    }
}

/// 창밖 스크롤 위치를 속도에 맞춰 누적한다(속도가 바뀌어도 튀지 않게).
private final class Scroller {
    var position: Double = 0
    var last: Double?
    func advance(to t: Double, speed: Double) -> Double {
        if let last { position += max(0, min(t - last, 0.2)) * speed }
        last = t
        return position
    }
}

/// 화면 전체 열차 안: 천장 조명 · 문 위 LED 안내판(이번 역/다음 역, 바뀔 때 위로 밀려 교체) · 큰 창 · 손잡이 · 기둥 · 노선색 긴 의자.
/// 창밖: 달리는 중 터널 불빛 → 감속하며 느려지다 승강장(스크린도어 + 역명판)으로 바뀜. 지상 구간은 시간대에 맞는 하늘.
/// 달리는 중에만 그림 전체가 1~2px 아주 살짝 흔들린다.
struct TrainFullScene: View {
    let line: SubwayLine
    let current: String
    let next: String?
    var motion: RideMotion = .moving
    var aboveGround = false
    @State private var scroller = Scroller()

    var body: some View {
        let tint = Color.line(line.color)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let night = isNight(context.date)
            let speed = motion.speed
            let pos = scroller.advance(to: t, speed: speed)
            let rel = t.truncatingRemainder(dividingBy: 1000)
            // 불규칙한 미세 진동(달릴 때만)
            let jx = (sin(rel * 23.0) * 0.6 + sin(rel * 37.0) * 0.5) * speed
            let jy = (sin(rel * 29.0) * 0.7 + sin(rel * 17.3) * 0.5) * speed
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let ledY = h * 0.27, windowTop = h * 0.34, windowBottom = h * 0.52, seatTop = h * 0.56
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(LinearGradient(colors: night ? [Color(hex: "#2C2F35"), Color(hex: "#22252A")] : [Color(hex: "#F3F4F6"), Color(hex: "#D9DCE1")],
                                                    startPoint: .top, endPoint: .bottom))
                    Rectangle().fill(night ? Color(hex: "#1E2024") : Color(hex: "#E6E8EB")).frame(width: w, height: h * 0.24)
                    Capsule().fill(Color.white).frame(width: w * 0.86, height: 5)
                        .shadow(color: .white.opacity(night ? 0.7 : 1), radius: 8).offset(x: w * 0.07, y: h * 0.22)

                    Capsule().fill(P.steel).frame(width: w * 0.9, height: 3).offset(x: w * 0.05, y: h * 0.235)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { k in
                            let sway = sin(rel * 2.3 + Double(k) * 0.7) * 8 * max(speed, 0.08)
                            VStack(spacing: 0) {
                                Rectangle().fill(Color(hex: "#AEB3BA")).frame(width: 3, height: 14)
                                TriangleHandle().stroke(P.yellow, style: StrokeStyle(lineWidth: 3, lineJoin: .round)).frame(width: 16, height: 14)
                            }
                            .rotationEffect(.degrees(sway), anchor: .top)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, w * 0.08).frame(width: w).offset(y: h * 0.237)

                    // 문 위 LED 안내판: 역이 바뀌면 새 이름이 아래에서 위로 밀려 올라온다
                    let showNext = next != nil && Int(rel / 3) % 2 == 1
                    let ledText = showNext ? "다음 역  \(next ?? "")" : "이번 역은  \(current)"
                    HStack(spacing: 8) {
                        LineBadge(line: line, size: 18)
                        ZStack(alignment: .leading) {
                            Text(ledText)
                                .font(.system(size: 14, weight: .bold).monospacedDigit())
                                .foregroundStyle(showNext ? P.amber : P.ledGreen)
                                .lineLimit(1).minimumScaleFactor(0.6)
                                .id(ledText)
                                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                        removal: .move(edge: .top).combined(with: .opacity)))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipped()
                    }
                    .padding(.horizontal, 12)
                    .frame(width: w * 0.72, height: 28)
                    .background(Color(hex: "#0E0F11"), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color(hex: "#3A3D42"), lineWidth: 2))
                    .offset(x: w * 0.14, y: ledY)
                    .animation(.easeInOut(duration: 0.35), value: ledText)

                    // 큰 창 두 개
                    HStack(spacing: 18) {
                        ForEach(0..<2, id: \.self) { k in
                            ZStack {
                                Canvas { ctx, size in
                                    drawOutside(ctx, size: size, pos: pos + Double(k) * 41, rel: rel, tint: tint)
                                }
                                // 승강장으로 바뀌는 창밖(감속 끝과 정차)
                                platformView(tint: tint)
                                    .opacity(motion.platform)
                                Canvas { ctx, size in
                                    let r = CGRect(origin: .zero, size: size)
                                    var glare = Path()
                                    glare.move(to: CGPoint(x: size.width * 0.12, y: 0))
                                    glare.addLine(to: CGPoint(x: size.width * 0.28, y: 0))
                                    glare.addLine(to: CGPoint(x: size.width * 0.1, y: size.height))
                                    glare.addLine(to: CGPoint(x: 0, y: size.height))
                                    glare.closeSubpath()
                                    ctx.fill(glare, with: .color(.white.opacity(0.07)))
                                    ctx.stroke(Path(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 10), with: .color(P.steel), lineWidth: 3)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 22)
                    .frame(width: w, height: windowBottom - windowTop)
                    .offset(y: windowTop)
                    .animation(.easeInOut(duration: 1.2), value: motion.platform)

                    Rectangle().fill(tint).frame(width: w, height: 6).offset(y: windowBottom + 6)

                    ForEach([0.03, 0.5, 0.97], id: \.self) { fx in
                        Capsule().fill(LinearGradient(colors: [Color(hex: "#F2F4F7"), P.steel], startPoint: .leading, endPoint: .trailing))
                            .frame(width: 6, height: h * 0.76)
                            .offset(x: w * fx - 3, y: h * 0.24)
                    }

                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { _ in
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.opacity(0.85)).frame(height: h * 0.06)
                                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tint.opacity(0.6)).frame(height: h * 0.03)
                            }
                        }
                    }
                    .padding(.horizontal, 20).frame(width: w).offset(y: seatTop)
                    Rectangle().fill(night ? Color(hex: "#3A3C42") : Color(hex: "#C4C8CE")).frame(width: w, height: h * 0.4).offset(y: seatTop + h * 0.10)
                }
                .offset(x: jx, y: jy)
            }
        }
        .accessibilityHidden(true)
    }

    /// 창밖: 터널(불빛) 또는 지상(하늘 · 건물 · 전주)
    private func drawOutside(_ ctx: GraphicsContext, size: CGSize, pos: Double, rel: Double, tint: Color) {
        let r = CGRect(origin: .zero, size: size)
        if aboveGround {
            let hour = KST.calendar.component(.hour, from: Date())
            let sky: [Color]
            if hour >= 7 && hour < 17 {
                sky = [Color(hex: "#7EC3F2"), Color(hex: "#CFE9FA")]
            } else if hour >= 17 && hour < 19 {
                sky = [Color(hex: "#5B4B8A"), Color(hex: "#F28C5B"), Color(hex: "#FFC872")]
            } else {
                sky = [Color(hex: "#0B1230"), Color(hex: "#1D2A55")]
            }
            ctx.fill(Path(r), with: .linearGradient(Gradient(colors: sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            if !(hour >= 7 && hour < 19) {
                for k in 0..<12 {
                    let x = Double((k * 53) % max(Int(size.width), 1))
                    let y = Double((k * 29) % max(Int(size.height * 0.5), 1))
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(.white.opacity(0.8)))
                }
            }
            // 먼 건물(천천히)
            let farShift = (pos * 60).truncatingRemainder(dividingBy: 60)
            var bx = -farShift
            var seed = 3
            while bx < Double(size.width) + 60 {
                seed = (seed * 37 + 11) % 97
                let bh = Double(size.height) * (0.25 + Double(seed % 30) / 100)
                ctx.fill(Path(CGRect(x: bx, y: Double(size.height) - bh, width: 26, height: bh)),
                         with: .color(Color(hex: hour >= 19 || hour < 7 ? "#141A33" : "#8FA3B8").opacity(0.9)))
                bx += 30
            }
            // 가까운 전주(빠르게)
            let poleShift = (pos * 420).truncatingRemainder(dividingBy: 120)
            var px = -poleShift
            while px < Double(size.width) {
                ctx.fill(Path(CGRect(x: px, y: 0, width: 3, height: Double(size.height))), with: .color(Color(hex: "#3A3F47").opacity(0.8)))
                px += 120
            }
        } else {
            ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: "#090B0E"), Color(hex: "#1B2027")]),
                                                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let gap: Double = 90
            let shift = (pos * 320).truncatingRemainder(dividingBy: gap)
            var x = -shift
            let length = 10 + 34 * motion.speed   // 느려질수록 불빛 꼬리가 짧아진다
            while x < Double(size.width) + 40 {
                let streak = CGRect(x: x, y: Double(size.height) * 0.4, width: length, height: 3)
                ctx.fill(Path(roundedRect: streak, cornerRadius: 1.5), with: .linearGradient(
                    Gradient(colors: [Color(hex: "#FFD98A").opacity(0), Color(hex: "#FFD98A")]),
                    startPoint: CGPoint(x: streak.minX, y: 0), endPoint: CGPoint(x: streak.maxX, y: 0)))
                x += gap
            }
        }
    }

    /// 정차 때 창밖: 밝은 승강장 벽 · 스크린도어 틀 · 지금 역 역명판
    private func platformView(tint: Color) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#F4F0E6"), Color(hex: "#E2DCCD")], startPoint: .top, endPoint: .bottom)
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { _ in
                    Rectangle().stroke(P.steel, lineWidth: 2).background(Color.white.opacity(0.15))
                }
            }
            .padding(.vertical, 6)
            HStack(spacing: 5) {
                LineBadge(line: line, size: 14)
                Text(current).font(.pre(12, .bold)).foregroundStyle(Color(hex: "#14161A"))
            }
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Color.white, in: Capsule())
            .overlay(Capsule().stroke(tint, lineWidth: 2))
        }
    }
}

private struct TriangleHandle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
