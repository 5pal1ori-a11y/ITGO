import SwiftUI

// 지하철역 모티브 그림(잇고가 직접 그린 벡터 그림).
// 기다릴 때는 승강장, 타고 가는 중에는 열차 안을 보여 준다. 정보는 위·아래 띠에 있고, 그림은 분위기를 맡는다.

private enum Ink {
    static let amber = Color(hex: "#FFB400")
    static let ledRed = Color(hex: "#FF5A4E")
    static let steel = Color(hex: "#8E959E")
    static let steelDark = Color(hex: "#5C636C")
    static let glassLight = Color(hex: "#DDEBF2")
    static let tunnel = Color(hex: "#121418")
    static let yellow = Color(hex: "#F5C518")
}

/// 승강장: 천장 형광등 · 타일 벽 · 노선색 띠 · 역명판 · 나가는 곳 표지 · 스크린도어(LED 안내 띠, 문 번호판) · 점자 블록.
/// arriving(0~1)이 1에 가까울수록 열차가 스크린도어 너머로 들어와 선다.
struct PlatformScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    var arriving: Double = 0
    var destination: String = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = Color.line(line.color)
        let dark = scheme == .dark
        let a = min(max(arriving, 0), 1)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: a < 0.02)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let ceil = h * 0.12, wallBottom = h * 0.46, ledTop = wallBottom, doorTop = wallBottom + 10, floorTop = h * 0.86
                ZStack(alignment: .topLeading) {
                    // 천장과 형광등
                    Rectangle().fill(dark ? Color(hex: "#1C1D20") : Color(hex: "#3B3F46")).frame(width: w, height: ceil)
                    HStack(spacing: w * 0.08) {
                        ForEach(0..<4, id: \.self) { _ in
                            Capsule().fill(Color.white.opacity(0.95)).frame(height: 3)
                                .shadow(color: Color.white.opacity(0.9), radius: 4)
                        }
                    }
                    .padding(.horizontal, w * 0.06)
                    .frame(width: w).offset(y: ceil * 0.45)

                    // 타일 벽
                    Canvas { ctx, size in
                        let wall = CGRect(x: 0, y: ceil, width: size.width, height: wallBottom - ceil)
                        ctx.fill(Path(wall), with: .linearGradient(
                            Gradient(colors: dark ? [Color(hex: "#34363B"), Color(hex: "#2A2C30")] : [Color(hex: "#F4F0E6"), Color(hex: "#E5E0D3")]),
                            startPoint: CGPoint(x: 0, y: wall.minY), endPoint: CGPoint(x: 0, y: wall.maxY)))
                        var p = Path()
                        let tw: CGFloat = 16, th: CGFloat = 8
                        var row = 0
                        var y = wall.minY
                        while y < wall.maxY {
                            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                            var x: CGFloat = row % 2 == 0 ? 0 : tw / 2
                            while x < size.width { p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: min(y + th, wall.maxY))); x += tw }
                            y += th; row += 1
                        }
                        ctx.stroke(p, with: .color(dark ? .white.opacity(0.05) : .black.opacity(0.07)), lineWidth: 0.5)
                    }
                    // 노선색 띠(두 줄)
                    VStack(spacing: 2) {
                        Rectangle().fill(tint).frame(height: 5)
                        Rectangle().fill(tint.opacity(0.5)).frame(height: 2)
                    }
                    .frame(width: w).offset(y: wallBottom - 14)

                    // 역명판
                    HStack(spacing: 0) {
                        Text(station)
                            .font(.pre(14, .bold))
                            .foregroundStyle(Color(hex: "#14161A"))
                            .padding(.horizontal, 12)
                        if let next {
                            HStack(spacing: 3) {
                                Text(next).font(.pre(10, .semibold))
                                Image(systemName: "arrowtriangle.right.fill").font(.system(size: 6))
                            }
                            .foregroundStyle(Color.onColor(hex: line.color))
                            .padding(.horizontal, 8)
                            .frame(maxHeight: .infinity)
                            .background(tint)
                        }
                    }
                    .frame(height: 22)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(tint, lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                    .offset(x: 14, y: ceil + 9)

                    // 나가는 곳 표지
                    HStack(spacing: 4) {
                        Image(systemName: "figure.walk").font(.system(size: 9, weight: .bold))
                        Text("나가는 곳").font(.pre(9.5, .bold))
                        Text("3").font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(hex: "#14161A"))
                            .frame(width: 14, height: 14)
                            .background(Ink.yellow, in: RoundedRectangle(cornerRadius: 3))
                    }
                    .foregroundStyle(Ink.yellow)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(Color(hex: "#1D1F23"), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .offset(x: w - 98, y: ceil + 10)

                    // 스크린도어 위 LED 안내 띠
                    ZStack {
                        Rectangle().fill(Color(hex: "#0E0F11"))
                        let text = a > 0.6 ? "\(destination.isEmpty ? "열차" : destination) 도착" : (a > 0.02 ? "\(destination.isEmpty ? "열차" : destination) 곧 도착" : "\(station) · \(line.name)")
                        Text(text)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(a > 0.6 ? Ink.ledRed : Ink.amber)
                            .lineLimit(1)
                            .opacity(a > 0.02 ? (sin(t * 6) > -0.3 ? 1 : 0.35) : 1)
                    }
                    .frame(width: w * 0.5, height: 12)
                    .offset(x: w * 0.25, y: ledTop - 2)

                    // 스크린도어 너머: 터널 불빛과 들어오는 열차
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Ink.tunnel)
                        HStack(spacing: w * 0.18) {
                            ForEach(0..<6, id: \.self) { _ in
                                Capsule().fill(Color(hex: "#FFD98A").opacity(0.35)).frame(width: 10, height: 2)
                            }
                        }
                        .offset(y: -(floorTop - doorTop) * 0.25)
                        train(width: w, height: floorTop - doorTop, tint: tint)
                            .offset(x: w * (1 - a) * 1.25 - w * 0.12)
                            .opacity(a > 0.02 ? 1 : 0)
                    }
                    .frame(width: w, height: floorTop - doorTop)
                    .clipped()
                    .offset(y: doorTop)

                    // 스크린도어: 고정 유리 · 여닫이 문 · 문 번호판
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { k in
                            HStack(spacing: 0) {
                                glassPanel(dark: dark, door: false)
                                    .frame(width: w / 4 * 0.3)
                                ZStack(alignment: .top) {
                                    HStack(spacing: 1) {
                                        glassPanel(dark: dark, door: true)
                                        glassPanel(dark: dark, door: true)
                                    }
                                    Text("\(k + 1)-\(k % 2 == 0 ? 1 : 3)")
                                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Ink.yellow)
                                        .padding(.horizontal, 3)
                                        .background(Color(hex: "#26272A"), in: RoundedRectangle(cornerRadius: 2))
                                        .padding(.top, 3)
                                }
                            }
                        }
                    }
                    .frame(width: w, height: floorTop - doorTop)
                    .offset(y: doorTop)
                    Rectangle().fill(Ink.steelDark).frame(width: w, height: 3).offset(y: doorTop - 1)

                    // 바닥과 노란 점자 블록
                    Rectangle().fill(LinearGradient(colors: dark ? [Color(hex: "#45474D"), Color(hex: "#34363B")] : [Color(hex: "#C9CCD1"), Color(hex: "#B3B7BD")],
                                                    startPoint: .top, endPoint: .bottom))
                        .frame(width: w, height: h - floorTop).offset(y: floorTop)
                    Canvas { ctx, size in
                        let y = floorTop + 3
                        ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 6)), with: .color(Ink.yellow))
                        var x: CGFloat = 3
                        while x < size.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y + 1.5, width: 3, height: 3)), with: .color(Color(hex: "#D9A800")))
                            x += 7
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(.easeInOut(duration: 1.4), value: arriving)
        .accessibilityHidden(true)
    }

    private func glassPanel(dark: Bool, door: Bool) -> some View {
        ZStack {
            Rectangle().fill(
                LinearGradient(colors: [Ink.glassLight.opacity(dark ? 0.10 : 0.22), Ink.glassLight.opacity(dark ? 0.04 : 0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing))
            // 유리 반사
            Rectangle().fill(Color.white.opacity(dark ? 0.06 : 0.18)).frame(width: 3).rotationEffect(.degrees(18)).offset(x: -4)
            Rectangle().stroke(door ? Ink.steel : Ink.steelDark, lineWidth: door ? 1.5 : 2)
        }
    }

    /// 은색 차체에 노선색 띠, 불 켜진 창
    private func train(width w: CGFloat, height h: CGFloat, tint: Color) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#E3E6EA"), Color(hex: "#B9BEC5")], startPoint: .top, endPoint: .bottom))
                    VStack(spacing: 0) {
                        Spacer()
                        Rectangle().fill(tint).frame(height: 6)
                        Spacer().frame(height: h * 0.16)
                    }
                    HStack(spacing: 7) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(LinearGradient(colors: [Color(hex: "#FFF4D6"), Color(hex: "#E9D9A8")], startPoint: .top, endPoint: .bottom))
                                .frame(width: 16, height: h * 0.28)
                        }
                    }
                    .offset(y: -h * 0.1)
                }
                .frame(width: w * 0.5)
            }
        }
    }
}

/// 열차 안: 천장 조명 · 문 위 LED 안내판(이번 역/다음 역이 번갈아) · 창밖 터널 불빛 · 삼각 손잡이 · 기둥 · 긴 의자.
struct TrainInteriorScene: View {
    let line: SubwayLine
    let current: String
    let next: String?
    var stopped = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = Color.line(line.color)
        let dark = scheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let ceil = h * 0.12, windowTop = h * 0.30, windowH = h * 0.30, seatTop = h * 0.70
                ZStack(alignment: .topLeading) {
                    // 객실 벽
                    Rectangle().fill(LinearGradient(colors: dark ? [Color(hex: "#34373C"), Color(hex: "#2A2C30")] : [Color(hex: "#F2F3F5"), Color(hex: "#DCDFE3")],
                                                    startPoint: .top, endPoint: .bottom))
                    // 천장 조명
                    Rectangle().fill(dark ? Color(hex: "#202226") : Color(hex: "#E8EAED")).frame(width: w, height: ceil)
                    Capsule().fill(Color.white).frame(width: w * 0.8, height: 3)
                        .shadow(color: .white, radius: 5).offset(x: w * 0.1, y: ceil * 0.45)

                    // 문 위 LED 안내판: "이번 역은 ○○" ↔ "다음 역 ○○"
                    let showNext = next != nil && Int(t / 3) % 2 == 1
                    HStack(spacing: 6) {
                        Circle().fill(tint).frame(width: 6, height: 6)
                        Text(showNext ? "다음 역  \(next ?? "")" : "이번 역은  \(current)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(showNext ? Ink.amber : Color(hex: "#7CFF8A"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .contentTransition(.opacity)
                    }
                    .padding(.horizontal, 10)
                    .frame(width: w * 0.62, height: 18)
                    .background(Color(hex: "#0E0F11"), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Color(hex: "#3A3D42"), lineWidth: 1.5))
                    .offset(x: w * 0.19, y: ceil + 3)
                    .animation(.easeInOut(duration: 0.3), value: showNext)

                    // 창: 터널 불빛(달리는 중) 또는 승강장 벽(정차)
                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { k in
                            Canvas { ctx, size in
                                let r = CGRect(origin: .zero, size: size)
                                if stopped {
                                    ctx.fill(Path(roundedRect: r, cornerRadius: 7), with: .color(Color(hex: "#ECE8DE")))
                                } else {
                                    ctx.fill(Path(roundedRect: r, cornerRadius: 7), with: .linearGradient(
                                        Gradient(colors: [Color(hex: "#0B0D10"), Color(hex: "#1A1E24")]),
                                        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
                                    let gap: Double = 70
                                    let shift = (t * 260 + Double(k) * 23).truncatingRemainder(dividingBy: gap)
                                    var x = -shift
                                    while x < Double(size.width) + 30 {
                                        let streak = CGRect(x: x, y: Double(size.height) * 0.42, width: 30, height: 2.5)
                                        ctx.fill(Path(roundedRect: streak, cornerRadius: 1.2), with: .linearGradient(
                                            Gradient(colors: [Color(hex: "#FFD98A").opacity(0), Color(hex: "#FFD98A")]),
                                            startPoint: CGPoint(x: streak.minX, y: 0), endPoint: CGPoint(x: streak.maxX, y: 0)))
                                        x += gap
                                    }
                                }
                                // 유리 반사
                                var glare = Path()
                                glare.move(to: CGPoint(x: size.width * 0.15, y: 0))
                                glare.addLine(to: CGPoint(x: size.width * 0.32, y: 0))
                                glare.addLine(to: CGPoint(x: size.width * 0.12, y: size.height))
                                glare.addLine(to: CGPoint(x: 0, y: size.height))
                                glare.closeSubpath()
                                ctx.fill(glare, with: .color(.white.opacity(0.06)))
                                ctx.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 7), with: .color(Ink.steel), lineWidth: 2)
                            }
                            .frame(height: windowH)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(width: w)
                    .offset(y: windowTop)

                    // 세로 기둥
                    ForEach([0.03, 0.97], id: \.self) { fx in
                        Capsule().fill(LinearGradient(colors: [Color(hex: "#E8EBEF"), Ink.steel], startPoint: .leading, endPoint: .trailing))
                            .frame(width: 4, height: h - ceil)
                            .offset(x: w * fx - 2, y: ceil)
                    }

                    // 손잡이 봉과 삼각 손잡이(살짝 흔들림)
                    Capsule().fill(Ink.steel).frame(width: w * 0.92, height: 2.5).offset(x: w * 0.04, y: ceil + 24)
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { k in
                            let sway = stopped ? 0 : sin(t * 2.4 + Double(k) * 0.7) * 7
                            VStack(spacing: 0) {
                                Rectangle().fill(Color(hex: dark ? "#7A7F87" : "#AEB3BA")).frame(width: 2.5, height: 10)
                                Triangle()
                                    .stroke(Ink.yellow, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                                    .frame(width: 13, height: 11)
                            }
                            .rotationEffect(.degrees(sway), anchor: .top)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, w * 0.06)
                    .frame(width: w)
                    .offset(y: ceil + 25)

                    // 긴 의자: 등받이와 방석, 칸막이
                    HStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { _ in
                            VStack(spacing: 2) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(tint.opacity(dark ? 0.6 : 0.75))
                                    .frame(height: (h - seatTop) * 0.5)
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(tint.opacity(dark ? 0.45 : 0.55))
                                    .frame(height: (h - seatTop) * 0.22)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .frame(width: w)
                    .offset(y: seatTop)
                    Rectangle().fill(dark ? Color(hex: "#3E4046") : Color(hex: "#C4C8CE"))
                        .frame(width: w, height: h * 0.06)
                        .offset(y: h * 0.94)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// 삼각 손잡이 모양
private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
