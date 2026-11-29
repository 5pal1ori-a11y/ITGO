import SwiftUI

// 지하철역 모티브 그림(잇고가 직접 그린 단순한 벡터 그림).
// 기다릴 때는 승강장, 타고 가는 중에는 열차 안을 보여 준다. 정보는 위·아래 띠에 있고, 그림은 분위기만 맡는다.

/// 승강장: 타일 벽 · 노선색 띠 · 벽의 역명판 · 스크린도어(문 번호판) · 노란 안전선.
/// arriving(0~1)이 1에 가까울수록 열차가 스크린도어 너머로 들어와 선다.
struct PlatformScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    /// 0이면 열차 없음, 1이면 승강장에 섬
    var arriving: Double = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = Color.line(line.color)
        let dark = scheme == .dark
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let doorTop = h * 0.42, doorBottom = h * 0.86
            ZStack(alignment: .topLeading) {
                // 타일 벽
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(dark ? Color(hex: "#2A2B2F") : Color(hex: "#ECE8DE")))
                    let tile: CGFloat = 12
                    var p = Path()
                    var x: CGFloat = 0
                    while x < size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: doorTop)); x += tile }
                    var y: CGFloat = 0
                    while y < doorTop { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += tile }
                    ctx.stroke(p, with: .color(dark ? .white.opacity(0.05) : .black.opacity(0.06)), lineWidth: 0.6)
                }
                // 노선색 띠
                Rectangle().fill(tint).frame(width: w, height: 6).offset(y: doorTop - 14)
                // 벽의 역명판
                HStack(spacing: 6) {
                    Text(station)
                        .font(.pre(13, .bold))
                        .foregroundStyle(Color(hex: "#14161A"))
                    if let next {
                        Text("\(next) ▶")
                            .font(.pre(10, .semibold))
                            .foregroundStyle(Color(hex: "#5A5F66"))
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(tint, lineWidth: 2))
                .offset(x: 14, y: 8)

                // 스크린도어 너머: 터널(어둠) 또는 들어오는 열차
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color(hex: "#15171A"))
                    // 열차: 노선색 띠를 두른 은색 차체
                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { _ in
                            ZStack {
                                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(hex: "#C9CDD2"))
                                VStack(spacing: 0) {
                                    Spacer()
                                    Rectangle().fill(tint).frame(height: 5)
                                    Spacer().frame(height: 6)
                                }
                                HStack(spacing: 6) {
                                    ForEach(0..<3, id: \.self) { _ in
                                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: "#3A4350")).frame(width: 14, height: 10)
                                    }
                                }
                                .offset(y: -4)
                            }
                            .frame(width: w * 0.42)
                        }
                    }
                    .offset(x: w * (1 - min(max(arriving, 0), 1)) * 1.3 - w * 0.2)
                    .opacity(arriving > 0.02 ? 1 : 0)
                }
                .frame(width: w, height: doorBottom - doorTop)
                .clipped()
                .offset(y: doorTop)

                // 스크린도어 틀과 문 번호판
                HStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { k in
                        ZStack(alignment: .top) {
                            Rectangle().fill(Color.white.opacity(dark ? 0.06 : 0.12))
                            Rectangle().stroke(Color(hex: dark ? "#55585E" : "#8A9099"), lineWidth: 2)
                            Text("\(k / 2 + 1)-\(k % 2 + 1)")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color(hex: "#FFD400"))
                                .padding(.horizontal, 3)
                                .background(Color(hex: "#26272A"))
                                .padding(.top, 3)
                        }
                    }
                }
                .frame(width: w, height: doorBottom - doorTop)
                .offset(y: doorTop)

                // 바닥과 노란 안전선
                Rectangle().fill(dark ? Color(hex: "#3A3B40") : Color(hex: "#B8BBC0"))
                    .frame(width: w, height: h - doorBottom)
                    .offset(y: doorBottom)
                Rectangle().fill(Color(hex: "#F5C518"))
                    .frame(width: w, height: 3)
                    .offset(y: doorBottom + 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.easeInOut(duration: 1.2), value: arriving)
        .accessibilityHidden(true)
    }
}

/// 열차 안: 객실 노선도 띠(지금 역 → 다음 역) · 창밖으로 지나가는 터널 불빛 · 흔들리는 손잡이 · 좌석.
struct TrainInteriorScene: View {
    let line: SubwayLine
    let current: String
    let next: String?
    /// 역에 서 있으면 창밖 불빛을 멈춘다
    var stopped = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = Color.line(line.color)
        let dark = scheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack(alignment: .topLeading) {
                    // 객실 벽
                    Rectangle().fill(dark ? Color(hex: "#2B2D31") : Color(hex: "#E7E9EC"))

                    // 객실 노선도 띠
                    HStack(spacing: 6) {
                        Circle().fill(tint).frame(width: 7, height: 7)
                        Text(current).font(.pre(11, .bold)).foregroundStyle(dark ? .white : Color(hex: "#14161A"))
                        Rectangle().fill(tint).frame(height: 3)
                        if let next {
                            Text(next).font(.pre(11, .medium)).foregroundStyle(dark ? .white.opacity(0.7) : Color(hex: "#5A5F66"))
                            Circle().stroke(tint, lineWidth: 2).frame(width: 7, height: 7)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(width: w, height: 20)
                    .background(dark ? Color(hex: "#1F2124") : Color.white)
                    .offset(y: 6)

                    // 창: 터널 어둠 위로 불빛이 지나간다
                    HStack(spacing: 10) {
                        ForEach(0..<3, id: \.self) { k in
                            Canvas { ctx, size in
                                ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6), with: .color(Color(hex: "#101215")))
                                if !stopped {
                                    let speed: Double = 220
                                    let gap: Double = 90
                                    let shift = (t * speed + Double(k) * 37).truncatingRemainder(dividingBy: gap)
                                    var x = -shift
                                    while x < Double(size.width) {
                                        let r = CGRect(x: x, y: Double(size.height) * 0.45, width: 26, height: 3)
                                        ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(Color(hex: "#FFD98A").opacity(0.85)))
                                        x += gap
                                    }
                                } else {
                                    // 역에 섰을 때: 창밖으로 승강장 타일
                                    ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2), cornerRadius: 5),
                                             with: .color(Color(hex: "#ECE8DE")))
                                }
                            }
                            .frame(height: h * 0.34)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(width: w)
                    .offset(y: 34)

                    // 손잡이(살짝 흔들림)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { k in
                            let sway = stopped ? 0 : sin(t * 2.2 + Double(k) * 0.6) * 6
                            VStack(spacing: 0) {
                                Rectangle().fill(dark ? Color(hex: "#6B6F76") : Color(hex: "#9AA0A8")).frame(width: 2, height: 12)
                                Circle().stroke(tint.opacity(0.9), lineWidth: 2.5).frame(width: 11, height: 11)
                            }
                            .rotationEffect(.degrees(sway), anchor: .top)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: w)
                    .offset(y: 26)

                    // 좌석
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(tint.opacity(dark ? 0.55 : 0.7))
                                .frame(height: h * 0.14)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(width: w)
                    .offset(y: h * 0.80)
                    Rectangle().fill(dark ? Color(hex: "#3A3B40") : Color(hex: "#C4C8CE"))
                        .frame(width: w, height: 3)
                        .offset(y: h * 0.80 + h * 0.14 + 2)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }
}
