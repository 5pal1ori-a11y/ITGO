import SwiftUI

// 안내 화면 전체를 채우는 지하철 그림(잇고가 직접 그린 그림).
// 정면에서 바라본 모습을 타일 한 장 한 장까지 세밀하게 그린다. 치수는 화면 너비 390 기준(u)이고 높이는 화면 비율로 잡는다.
// 위 30%쯤은 안내 띠에, 아래 21%쯤은 정보 띠에 가려지므로 중요한 그림은 그 사이에 둔다.
// 구도와 소품(노선도 광고판 · 나무 의자 · 분리수거함 · 둥근 기둥 · 소화전)은 잇고만의 것이다.

private enum P {
    static let amber = Color(hex: "#FFB400")
    static let ledGreen = Color(hex: "#7CFF8A")
    static let ledRed = Color(hex: "#FF5A4E")
}

// MARK: - 그리기 도구

/// 섞고 어둡게 할 수 있는 색
private struct RGB {
    let r: Double
    let g: Double
    let b: Double

    init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: String) {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x888888
        r = Double((v >> 16) & 0xFF) / 255
        g = Double((v >> 8) & 0xFF) / 255
        b = Double(v & 0xFF) / 255
    }

    func mix(_ o: RGB, _ t: Double) -> RGB {
        RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t)
    }

    func shade(_ k: Double) -> RGB {
        RGB(min(1, max(0, r * k)), min(1, max(0, g * k)), min(1, max(0, b * k)))
    }

    func color(_ a: Double = 1) -> Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

/// 16진수 색
private func hx(_ hex: String, _ a: Double = 1) -> Color {
    Color(hex: hex).opacity(a)
}

/// 0~255 값으로 쓰는 색
private func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
    Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
}

/// 그라디언트 한 점
private func st(_ location: Double, _ color: Color) -> Gradient.Stop {
    Gradient.Stop(color: color, location: CGFloat(location))
}

/// 늘 같은 무늬가 나오는 난수(타일 얼룩, 바닥 점박이)
private struct LCG {
    var s: UInt64
    init(seed: UInt64) { s = seed }
    mutating func next() -> Double {
        s = (s &* 1103515245 &+ 12345) & 0x7fffffff
        return Double(s) / Double(0x7fffffff)
    }
}

/// 값이 갑자기 바뀌어도 부드럽게 따라가게 한다(열차 진입, 창밖 전환)
private final class Smoother {
    var value: Double?
    var last: Double?

    func step(to target: Double, at t: Double, rate: Double) -> Double {
        guard let v = value, let l = last else {
            value = target
            last = t
            return target
        }
        let dt = max(0, min(t - l, 0.2))
        let next = v + (target - v) * min(1, dt * rate)
        value = next
        last = t
        return next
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

/// 평면 붓: 네모 · 둥근 네모 · 그라디언트 · 원 · 선
private struct Brush {
    let ctx: GraphicsContext
    let size: CGSize
    let u: Double

    init(_ ctx: GraphicsContext, _ size: CGSize) {
        self.ctx = ctx
        self.size = size
        u = Double(size.width) / 390
    }

    var w: Double { Double(size.width) }
    var h: Double { Double(size.height) }

    func on(_ other: GraphicsContext) -> Brush { Brush(other, size) }

    /// 화면 높이의 비율을 좌표로
    func y(_ f: Double) -> Double { (h * f).rounded() }

    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: CGFloat(r))
    }

    /// 위쪽과 아래쪽 모서리 둥글기가 다른 네모
    func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double, top: Double, bottom: Double) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h),
             cornerRadii: RectangleCornerRadii(topLeading: CGFloat(top), bottomLeading: CGFloat(bottom),
                                               bottomTrailing: CGFloat(bottom), topTrailing: CGFloat(top)))
    }

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
        ctx.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(c))
    }

    func rrect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ c: Color) {
        ctx.fill(round(x, y, w, h, r), with: .color(c))
    }

    func fill(_ path: Path, _ c: Color) {
        ctx.fill(path, with: .color(c))
    }

    /// 두 점 사이 그라디언트로 채운다
    func grad(_ path: Path, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ stops: [Gradient.Stop]) {
        ctx.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x0, y: y0), endPoint: CGPoint(x: x1, y: y1)))
    }

    /// 네모를 위에서 아래로 그라디언트
    func vgrad(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ stops: [Gradient.Stop]) {
        grad(Path(CGRect(x: x, y: y, width: w, height: h)), 0, y, 0, y + h, stops)
    }

    /// 네모를 왼쪽에서 오른쪽으로 그라디언트
    func hgrad(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ stops: [Gradient.Stop]) {
        grad(Path(CGRect(x: x, y: y, width: w, height: h)), x, 0, x + w, 0, stops)
    }

    func dot(_ cx: Double, _ cy: Double, _ r: Double, _ c: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(c))
    }

    func oval(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ c: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)), with: .color(c))
    }

    /// 흐리게 번진 그림자나 빛을 그린다
    func soft(_ radius: Double, _ draw: (Brush) -> Void) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: CGFloat(radius)))
            draw(on(layer))
        }
    }

    func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ c: Color, _ width: Double, round: Bool = false) {
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        p.addLine(to: CGPoint(x: x1, y: y1))
        ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: CGFloat(width), lineCap: round ? .round : .butt))
    }

    /// 둥글게 번지는 빛(네모 안에만)
    func glow(_ cx: Double, _ cy: Double, from r0: Double, to r1: Double, _ stops: [Gradient.Stop], in rect: CGRect) {
        ctx.fill(Path(rect), with: .radialGradient(Gradient(stops: stops), center: CGPoint(x: cx, y: cy),
                                                    startRadius: CGFloat(r0), endRadius: CGFloat(r1)))
    }
}

/// 저녁 7시~아침 6시는 밤 승강장
private func isNight(_ date: Date) -> Bool {
    let hour = KST.calendar.component(.hour, from: date)
    return hour >= 19 || hour < 6
}

/// 승강장 천장에 매달린 전광판(검은 판 · 점으로 찍힌 글자 느낌)
private struct LEDPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#0B0C0E"))
            .overlay {
                Canvas { ctx, size in
                    var grid = Path()
                    var x: CGFloat = 0
                    while x < size.width {
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                        x += 2
                    }
                    var y: CGFloat = 0
                    while y < size.height {
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                        y += 2
                    }
                    ctx.stroke(grid, with: .color(.black.opacity(0.38)), lineWidth: 0.5)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color(hex: "#33373C"), lineWidth: 2.5))
            .shadow(color: Color(hex: "#281E0A").opacity(0.35), radius: 4, y: 3)
    }
}

// MARK: - 승강장

/// 정면에서 본 승강장(바닥과 천장은 안쪽으로 물러나 깊이가 있다): 타일 벽과 노선색 띠 · 노선도 광고판 · 나무 의자 · 분리수거함 · 둥근 타일 기둥 · 소화전 ·
/// 천장 배관과 형광등 · 점자 블록 · 승강장 끝돌 · 선로
private enum PlatformArt {
    static let ceil = 0.352
    static let floor = 0.604
    static let tact = 0.672
    static let edge = 0.697
    static let face = 0.713
    static let bed = 0.747
    static let top = 0.24
    static let end = 0.87
    static let band = 0.522
    static let vanish = 0.475

    /// 바닥·천장의 선이 소실점으로 모이게: (x, yRef)를 지나는 선이 높이 y에서 갖는 x
    private static func ray(_ b: Brush, _ x: Double, _ yRef: Double, _ y: Double) -> Double {
        let vx = b.w / 2
        let vy = b.y(vanish)
        return vx + (x - vx) * (y - vy) / (yRef - vy)
    }

    /// 매달린 전광판 자리
    static func boardRect(_ size: CGSize) -> CGRect {
        let u = Double(size.width) / 390
        let y = (Double(size.height) * ceil).rounded() + 12 * u
        return CGRect(x: 110 * u, y: y, width: 170 * u, height: 34 * u)
    }

    /// 벽에 붙은 역명판 자리
    static func signRect(_ size: CGSize) -> CGRect {
        let u = Double(size.width) / 390
        return CGRect(x: 122 * u, y: (Double(size.height) * 0.448).rounded(), width: 146 * u, height: 30 * u)
    }

    static func scene(_ ctx: GraphicsContext, size: CGSize, tint: RGB, night: Bool) {
        let b = Brush(ctx, size)
        var rng = LCG(seed: 4242)
        wall(b, tint: tint, rng: &rng)
        ceiling(b)
        ground(b, rng: &rng)
        lightBox(b, tint: tint)
        hydrant(b)
        bench(b)
        bins(b)
        column(b, tint: tint, rng: &rng)
        lamps(b)
        lighting(b, night: night)
        // 전광판을 매다는 봉과, 벽에 드리운 전광판 그림자
        let u = b.u
        let yCeil = b.y(ceil), yTop = b.y(top)
        let from = yCeil - (yCeil - yTop) * 0.3
        let boardY = yCeil + 12 * u
        for x in [132.0, 258.0] {
            b.rect(x * u, from, 1.8 * u, boardY - from, hx("#4E5359"))
        }
        b.soft(5) { s in
            s.rect(116 * u, boardY + 8 * u, 170 * u, 34 * u, rgb(50, 38, 18, 0.3))
        }
    }

    private static func lampX(_ b: Brush) -> [Double] {
        [14 * b.u, b.w - 98 * b.u]
    }

    /// 타일 벽: 한 장씩 밝기가 조금 다르고 위쪽에 빛, 아래쪽에 그늘이 맺힌다
    private static func wall(_ b: Brush, tint: RGB, rng: inout LCG) {
        let u = b.u, w = b.w
        let yCeil = b.y(ceil), yFloor = b.y(floor)
        let tile = 13 * u
        b.rect(0, yCeil, w, yFloor - yCeil, hx("#D6CAB4"))
        let cream = RGB(hex: "#EFE7D6")
        var bevel = Path()
        var shadeLine = Path()
        var stains = Path()
        for ty in stride(from: yCeil, to: yFloor, by: tile) {
            for tx in stride(from: -tile * 0.5, to: w, by: tile) {
                let v = (rng.next() - 0.5) * 0.05
                b.rect(tx + 0.6, ty + 0.6, tile - 1.2, tile - 1.2, cream.shade(1 + v).color())
                bevel.addRect(b.box(tx + 0.6, ty + 0.6, tile - 1.2, 1))
                shadeLine.addRect(b.box(tx + 0.6, ty + tile - 1.6, tile - 1.2, 1))
                if rng.next() > 0.93 { stains.addRect(b.box(tx + 2, ty + 2, tile - 4, tile - 4)) }
            }
        }
        b.fill(bevel, .white.opacity(0.35))
        b.fill(shadeLine, rgb(120, 100, 70, 0.10))
        b.fill(stains, rgb(170, 150, 110, 0.07))
        // 노선색 작은 타일 두 줄
        let bandY = b.y(band)
        let small = tile / 2
        var shine = Path()
        for r in 0..<2 {
            for tx in stride(from: -small * 0.5, to: w, by: small) {
                let y = bandY + Double(r) * small
                b.rect(tx + 0.5, y + 0.5, small - 1, small - 1, tint.shade(0.92 + rng.next() * 0.2).color())
                shine.addRect(b.box(tx + 0.5, y + 0.5, small - 1, 0.8))
            }
        }
        b.fill(shine, .white.opacity(0.3))
        // 걸레받이
        b.rect(0, yFloor - 7 * u, w, 7 * u, hx("#8E8676"))
        b.rect(0, yFloor - 7 * u, w, 1, .white.opacity(0.3))
        b.vgrad(0, yCeil, w, yFloor - yCeil,
                [st(0, rgb(60, 45, 20, 0.20)), st(0.12, rgb(60, 45, 20, 0)), st(0.75, rgb(60, 45, 20, 0)), st(1, rgb(60, 45, 20, 0.14))])
    }

    /// 천장: 우리 쪽으로 다가오는 면. 이음선이 소실점으로 모이고 배관은 가까울수록 굵다.
    private static func ceiling(_ b: Brush) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yCeil = b.y(ceil)
        b.vgrad(0, yTop, w, yCeil - yTop, [st(0, hx("#5E5A52")), st(1, hx("#8E887B"))])
        for x in stride(from: -200 * u, to: w + 200 * u, by: 34 * u) {
            b.line(x, yCeil, ray(b, x, yCeil, yTop), yTop, .black.opacity(0.20), 1)
        }
        let pipes: [(Double, Double, String)] = [(0.18, 2.2, "#9A9FA5"), (0.42, 3.4, "#A9ADB2"), (0.75, 5, "#8E9399")]
        for pipe in pipes {
            let y = yCeil - (yCeil - yTop) * pipe.0
            b.rect(0, y, w, pipe.1 * u, hx(pipe.2))
            b.rect(0, y, w, 1, .white.opacity(0.4))
            b.rect(0, y + pipe.1 * u, w, 1.5 * u, .black.opacity(0.25))
        }
        b.vgrad(0, yCeil - 4 * u, w, 6 * u, [st(0, hx("#E9E1D0")), st(1, hx("#CFC6B2"))])
        b.rect(0, yCeil + 2 * u, w, 1, rgb(90, 75, 50, 0.5))
        b.vgrad(0, yCeil + 2 * u, w, 14 * u, [st(0, rgb(60, 45, 20, 0.28)), st(1, rgb(60, 45, 20, 0))])
    }

    /// 불 켜진 광고판: 잇고 노선도 그림
    private static func lightBox(_ b: Brush, tint: RGB) {
        let u = b.u
        let x = 18 * u, y = b.y(0.405), w = 88 * u
        let h = b.y(0.565) - y
        b.soft(4) { s in
            s.rect(x + 5 * u, y + 7 * u, w, h, rgb(60, 45, 20, 0.35))
        }
        // 옆면과 밑면(두께)
        b.rect(x + w, y + 3 * u, 4 * u, h, hx("#6F757C"))
        b.rect(x + 3 * u, y + h, w + 1 * u, 3 * u, hx("#5F656C"))
        b.vgrad(x, y, w, h, [st(0, hx("#D9DDE1")), st(0.5, hx("#AEB4BA")), st(1, hx("#8D939A"))])
        panel(b, tint: tint)
    }

    /// 광고판 안쪽(밤에는 이 부분만 다시 밝게 그린다)
    private static func panel(_ b: Brush, tint: RGB) {
        let u = b.u
        let x = 18 * u, y = b.y(0.405), w = 88 * u
        let h = b.y(0.565) - y
        b.rect(x + 4 * u, y + 4 * u, w - 8 * u, h - 8 * u, hx("#FDFBF4"))
        b.rect(x + 4 * u, y + 4 * u, w - 8 * u, 11 * u, tint.color())
        b.rect(x + 9 * u, y + 8 * u, 26 * u, 3 * u, .white.opacity(0.9))
        let ox = x + 10 * u, oy = y + 22 * u
        let colors = ["#00A23F", "#ED6C00", "#009BCE", "#794698", "#D11D70"]
        let routes: [[(Double, Double)]] = [
            [(0, 10), (20, 10), (32, 22), (60, 22)],
            [(6, 0), (6, 30), (18, 42), (66, 42)],
            [(0, 54), (30, 54), (44, 40), (44, 4)],
            [(58, 0), (58, 34), (40, 52), (40, 70)],
            [(0, 34), (70, 34)],
        ]
        for (i, route) in routes.enumerated() {
            var p = Path()
            for (k, pt) in route.enumerated() {
                let q = CGPoint(x: ox + pt.0 * u, y: oy + pt.1 * u)
                if k == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            b.ctx.stroke(p, with: .color(hx(colors[i])), style: StrokeStyle(lineWidth: CGFloat(2.2 * u), lineCap: .round, lineJoin: .round))
        }
        let stops: [(Double, Double)] = [(20, 10), (6, 30), (44, 40), (58, 34), (32, 22), (18, 42), (40, 52), (30, 54), (6, 10), (44, 22), (58, 22)]
        for stop in stops {
            let r = 2.4 * u
            let circle = Path(ellipseIn: b.box(ox + stop.0 * u - r, oy + stop.1 * u - r, r * 2, r * 2))
            b.fill(circle, .white)
            b.ctx.stroke(circle, with: .color(hx("#3A3A3A")), lineWidth: CGFloat(1 * u))
        }
        b.grad(Path(b.box(x + 4 * u, y + 4 * u, w - 8 * u, h - 8 * u)), x, y, x + w, y + h,
               [st(0, .white.opacity(0.28)), st(0.3, .white.opacity(0)), st(1, .white.opacity(0.06))])
    }

    /// 빨간 소화전 함과 위쪽 표시등
    private static func hydrant(_ b: Brush) {
        let u = b.u
        let x = b.w - 34 * u, y = b.y(0.49), w = 26 * u
        let h = b.y(0.60) - y
        b.rect(x + 2 * u, y + 3 * u, w, h, rgb(60, 45, 20, 0.2))
        b.rect(x, y, w, h, hx("#C8372D"))
        b.rect(x, y, w, 1.2, .white.opacity(0.35))
        b.rect(x + 2 * u, y + 2 * u, w - 4 * u, h - 4 * u, hx("#D9483C"))
        b.rect(x + 5 * u, y + 7 * u, w - 10 * u, 7 * u, hx("#F6EFE2"))
        b.rect(x + w - 8 * u, y + h * 0.55, 3 * u, 8 * u, hx("#EDEDED"))
        b.dot(x + w / 2, y - 8 * u, 4 * u, hx("#E53B2E"))
        b.dot(x + w / 2 - 1.2 * u, y - 9.2 * u, 1.2 * u, .white.opacity(0.6))
        b.rect(x + w / 2 - 5 * u, y - 4.5 * u, 10 * u, 2.5 * u, hx("#8C9096"))
    }

    /// 벽에서 떨어져 서 있는 나무 의자: 등받이 살 셋, 위에서 본 앉는 판, 앞뒤 다리, 팔걸이, 바닥 그림자
    private static func bench(_ b: Brush) {
        let u = b.u
        let yFloor = b.y(floor)
        let x = 112 * u, w = 132 * u
        let seatY = yFloor - 12 * u
        let feet = yFloor + 20 * u
        let grow = 7 * u
        b.soft(5) { s in
            s.oval(x + w / 2 + 6 * u, feet + 2 * u, w * 0.56, 7 * u, rgb(50, 38, 18, 0.30))
            s.rect(x + 6 * u, seatY - 30 * u, w - 4 * u, 34 * u, rgb(60, 45, 20, 0.2))
        }
        for fx in [x + 10 * u, x + w - 14 * u] {
            b.rect(fx, seatY, 3.4 * u, yFloor + 7 * u - seatY, hx("#4A5056"))
        }
        for i in 0..<3 {
            let y = seatY - 31 * u + Double(i) * 8.5 * u
            b.grad(b.round(x, y, w, 7 * u, 2 * u), 0, y, 0, y + 7 * u, [st(0, hx("#D8A163")), st(0.55, hx("#C48A4B")), st(1, hx("#A7713A"))])
            b.rect(x + 2 * u, y + 1, w - 4 * u, 1, rgb(255, 240, 210, 0.45))
            for k in 0..<5 {
                b.rect(x + (10 + Double(k) * 27) * u, y + 3 * u, 14 * u, 0.8, rgb(110, 70, 30, 0.25))
            }
        }
        for fx in [x + 6 * u, x + w / 2 - 2 * u, x + w - 10 * u] {
            b.rect(fx, seatY - 33 * u, 4 * u, 33 * u, hx("#70767D"))
            b.rect(fx, seatY - 33 * u, 1.2, 33 * u, .white.opacity(0.45))
        }
        // 위에서 본 앉는 판(널 세 장)과 앞 모서리
        var top = Path()
        top.move(to: CGPoint(x: x - 2 * u, y: seatY))
        top.addLine(to: CGPoint(x: x + w + 2 * u, y: seatY))
        top.addLine(to: CGPoint(x: x + w + grow, y: seatY + 13 * u))
        top.addLine(to: CGPoint(x: x - grow, y: seatY + 13 * u))
        top.closeSubpath()
        b.grad(top, 0, seatY, 0, seatY + 13 * u, [st(0, hx("#C48A4B")), st(1, hx("#E7B67A"))])
        for f in [0.36, 0.7] {
            let inset = (grow - 2 * u) * f
            b.rect(x - 2 * u - inset, seatY + 13 * u * f, w + 4 * u + inset * 2, 1, rgb(110, 70, 30, 0.4))
        }
        b.grad(b.round(x - grow, seatY + 13 * u, w + grow * 2, 5 * u, top: 0, bottom: 2 * u), 0, seatY + 13 * u, 0, seatY + 18 * u,
               [st(0, hx("#B57C40")), st(1, hx("#8E5C2B"))])
        b.rect(x - grow, seatY + 13 * u, w + grow * 2, 1, rgb(255, 240, 210, 0.55))
        for fx in [x - grow + 6 * u, x + w / 2 - 2.5 * u, x + w + grow - 11 * u] {
            b.rect(fx, seatY + 18 * u, 5 * u, feet - seatY - 18 * u, hx("#5E646B"))
            b.rect(fx, seatY + 18 * u, 1.4, feet - seatY - 18 * u, .white.opacity(0.4))
            b.rrect(fx - 4 * u, feet - 3 * u, 13 * u, 3.4 * u, 1.2, hx("#444A50"))
        }
        let arms: [(Double, Double)] = [(x - grow, 1), (x + w + grow, -1)]
        for arm in arms {
            let ax = arm.0, dir = arm.1
            var p = Path()
            p.move(to: CGPoint(x: ax + dir * 2 * u, y: seatY + 14 * u))
            p.addLine(to: CGPoint(x: ax + dir * 2 * u, y: seatY - 6 * u))
            p.addLine(to: CGPoint(x: ax + dir * 7 * u, y: seatY - 13 * u))
            b.ctx.stroke(p, with: .color(hx("#70767D")), style: StrokeStyle(lineWidth: CGFloat(3.6 * u), lineCap: .round, lineJoin: .round))
            b.line(ax + dir * 1 * u, seatY + 14 * u, ax + dir * 1 * u, seatY - 6 * u, .white.opacity(0.4), 1)
        }
    }

    /// 분리수거함 둘(둥근 뚜껑, 바닥 그림자)
    private static func bins(_ b: Brush) {
        let u = b.u
        let x = 262 * u, y = b.y(floor) - 20 * u
        let pair: [(Double, String)] = [(0, "#3F7FD0"), (17, "#8E959C")]
        for bin in pair {
            let bx = x + bin.0 * u
            let c = RGB(hex: bin.1)
            b.soft(3) { s in
                s.oval(bx + 9 * u, y + 32 * u, 10 * u, 3.4 * u, rgb(50, 38, 18, 0.32))
            }
            b.grad(b.round(bx, y + 3 * u, 14 * u, 29 * u, top: 1, bottom: 4 * u), bx, 0, bx + 14 * u, 0,
                   [st(0, c.shade(0.72).color()), st(0.35, c.shade(1.08).color()), st(1, c.shade(0.62).color())])
            b.oval(bx + 7 * u, y + 3 * u, 7 * u, 2.6 * u, c.shade(1.25).color())
            b.oval(bx + 7 * u, y + 3.2 * u, 4.4 * u, 1.4 * u, rgb(15, 18, 24, 0.8))
        }
    }

    /// 둥근 타일 기둥: 가장자리로 갈수록 타일이 좁아지고 어두워진다. 노선색 띠와 나가는 곳 표지.
    private static func column(_ b: Brush, tint: RGB, rng: inout LCG) {
        let u = b.u
        let cx = 318 * u, rad = 30 * u
        let yCeil = b.y(ceil), yFloor = b.y(floor)
        // 벽보다 앞에 서 있어서 위아래로 더 길게 보인다
        let y0 = yCeil - (yCeil - b.y(top)) * 0.5
        let y1 = yFloor + 36 * u
        let t = 10 * u
        let bandY = b.y(band)
        b.soft(6) { s in
            s.oval(cx + 14 * u, y1 + 1 * u, rad * 1.5, 8 * u, rgb(50, 38, 18, 0.35))
            s.rect(cx + rad + 4 * u, yCeil, 16 * u, yFloor - yCeil, rgb(60, 45, 20, 0.16))
        }
        b.rect(cx - rad, y0, rad * 2, y1 - y0, hx("#CFC4AE"))
        let n = 14
        let white = RGB(hex: "#F4EEE0")
        for k in 0..<n {
            let a0 = -Double.pi / 2 + Double.pi * Double(k) / Double(n)
            let a1 = -Double.pi / 2 + Double.pi * Double(k + 1) / Double(n)
            let x0 = cx + sin(a0) * rad
            let x1 = cx + sin(a1) * rad
            let light = 0.62 + 0.42 * cos((a0 + a1) / 2 - 0.35)
            for ty in stride(from: y0, to: y1, by: t) {
                let inBand = ty >= bandY - 1 && ty < bandY + t * 1.4
                let base = inBand ? tint : white
                let c = base.shade(light * (1 + (rng.next() - 0.5) * 0.04))
                b.rect(x0 + 0.5, ty + 0.5, max(0.6, x1 - x0 - 0.9), t - 1, c.color())
            }
        }
        // 기둥을 따라 휜 쇠 테
        let rings: [(Double, Double)] = [(y0, 7 * u), (y1 - 10 * u, 10 * u)]
        for ring in rings {
            var p = Path()
            p.move(to: CGPoint(x: cx - rad - 2 * u, y: ring.0))
            p.addLine(to: CGPoint(x: cx + rad + 2 * u, y: ring.0))
            p.addLine(to: CGPoint(x: cx + rad + 2 * u, y: ring.0 + ring.1))
            p.addQuadCurve(to: CGPoint(x: cx - rad - 2 * u, y: ring.0 + ring.1), control: CGPoint(x: cx, y: ring.0 + ring.1 + 10 * u))
            p.closeSubpath()
            b.grad(p, cx - rad - 2 * u, 0, cx + rad + 2 * u, 0,
                   [st(0, hx("#6F757C")), st(0.3, hx("#E6E9EC")), st(0.55, hx("#B4BAC0")), st(1, hx("#5F656C"))])
        }
        // 나가는 곳 표지(노란 판에 화살표)
        let py = b.y(0.405)
        b.rrect(cx - 17 * u, py, 34 * u, 13 * u, 2 * u, hx("#F5C518"))
        b.rect(cx - 17 * u, py, 34 * u, 1, .white.opacity(0.5))
        var arrow = Path()
        arrow.move(to: CGPoint(x: cx + 12 * u, y: py + 6.5 * u))
        arrow.addLine(to: CGPoint(x: cx + 6 * u, y: py + 3 * u))
        arrow.addLine(to: CGPoint(x: cx + 6 * u, y: py + 5.2 * u))
        arrow.addLine(to: CGPoint(x: cx + 1 * u, y: py + 5.2 * u))
        arrow.addLine(to: CGPoint(x: cx + 1 * u, y: py + 7.8 * u))
        arrow.addLine(to: CGPoint(x: cx + 6 * u, y: py + 7.8 * u))
        arrow.addLine(to: CGPoint(x: cx + 6 * u, y: py + 10 * u))
        arrow.closeSubpath()
        b.fill(arrow, hx("#1B1B1B"))
        b.rect(cx - 13 * u, py + 4 * u, 10 * u, 2 * u, hx("#1B1B1B"))
        b.rect(cx - 13 * u, py + 7.5 * u, 7 * u, 2 * u, hx("#1B1B1B"))
    }

    static func lampY(_ b: Brush) -> Double { b.y(ceil) + 10 * b.u }

    /// 천장에 매달려 벽보다 앞에 걸린 형광등
    private static func lamps(_ b: Brush) {
        let u = b.u
        let yCeil = b.y(ceil), yTop = b.y(top)
        let y = lampY(b)
        let from = yCeil - (yCeil - yTop) * 0.42
        for lx in lampX(b) {
            for rx in [lx + 12 * u, lx + 72 * u] {
                b.rect(rx, from, 1.8 * u, y - from, hx("#4E5359"))
            }
            b.grad(b.round(lx, y, 86 * u, 6 * u, 2 * u), 0, y, 0, y + 6 * u, [st(0, hx("#F1F3F4")), st(1, hx("#B9BEC3"))])
            b.rrect(lx + 4 * u, y + 6 * u, 78 * u, 4 * u, 2 * u, hx("#FFFDF2"))
        }
    }

    /// 안쪽으로 물러나는 바닥 돌판 · 노란 점자 블록 · 승강장 끝돌 · 승강장 옆면 · 위에서 내려다본 선로
    private static func ground(_ b: Brush, rng: inout LCG) {
        let u = b.u, w = b.w
        let yFloor = b.y(floor), yTact = b.y(tact), yEdge = b.y(edge), yFace = b.y(face), yBed = b.y(bed), yEnd = b.y(end)
        let depth = yTact - yFloor
        b.vgrad(0, yFloor, w, depth, [st(0, hx("#B3AEA3")), st(1, hx("#D8D3C8"))])
        let joint = rgb(90, 84, 72, 0.38)
        for x in stride(from: -300 * u, to: w + 300 * u, by: 52 * u) {
            b.line(x, yTact, ray(b, x, yTact, yFloor), yFloor, joint, 1)
        }
        for f in [0.22, 0.52] {
            b.rect(0, yFloor + depth * f, w, 1, rgb(90, 84, 72, 0.3))
        }
        var light = Path()
        var dark = Path()
        for _ in 0..<420 {
            let x = rng.next() * w
            let y = yFloor + rng.next() * depth
            if rng.next() > 0.5 { light.addRect(b.box(x, y, 1, 1)) } else { dark.addRect(b.box(x, y, 1, 1)) }
        }
        b.fill(light, .white.opacity(0.35))
        b.fill(dark, rgb(70, 64, 54, 0.25))
        // 윤이 나는 돌에 비친 등
        for lx in lampX(b) {
            let pool = Path(ellipseIn: b.box(lx + 43 * u - 46 * u, yFloor + depth * 0.55 - depth * 0.42, 92 * u, depth * 0.84))
            b.grad(pool, 0, yFloor, 0, yTact, [st(0, rgb(255, 252, 240, 0)), st(0.4, rgb(255, 252, 240, 0.32)), st(1, rgb(255, 252, 240, 0.05))])
        }
        b.vgrad(0, yFloor, w, 12 * u, [st(0, rgb(50, 40, 20, 0.38)), st(1, rgb(50, 40, 20, 0))])
        // 점자 블록
        b.rect(0, yTact, w, yEdge - yTact, hx("#EDBE2B"))
        b.rect(0, yTact, w, 1, rgb(255, 245, 200, 0.8))
        b.rect(0, yEdge - 1, w, 1, rgb(140, 100, 0, 0.5))
        var bumpShade = Path()
        var bump = Path()
        let rowScale = (yEdge - yTact) / (24 * u)
        for x in stride(from: -300 * u, to: w + 300 * u, by: 26 * u) {
            b.line(x, yEdge, ray(b, x, yEdge, yTact), yTact, rgb(150, 110, 0, 0.5), 1)
            for i in 0..<4 {
                for j in 0..<3 {
                    let py = yTact + (4 + Double(j) * 7.5) * u * rowScale
                    let px = ray(b, x + (4 + Double(i) * 6) * u, yEdge, py)
                    let r = (1.2 + Double(j) * 0.25) * u
                    bumpShade.addEllipse(in: b.box(px - r * 1.15, py + 0.7 - r * 0.8, r * 2.3, r * 1.6))
                    bump.addEllipse(in: b.box(px - r, py - r * 0.7, r * 2, r * 1.4))
                }
            }
        }
        b.fill(bumpShade, hx("#C99A0C"))
        b.fill(bump, hx("#FFE27A"))
        // 끝돌(윗면과 앞 모서리)
        b.vgrad(0, yEdge, w, yFace - yEdge, [st(0, hx("#D9D6CF")), st(1, hx("#BEBBB3"))])
        for x in stride(from: -300 * u, to: w + 300 * u, by: 44 * u) {
            b.line(x, yFace, ray(b, x, yFace, yEdge), yEdge, rgb(60, 58, 52, 0.45), 1)
        }
        b.rect(0, yEdge, w, 1, .white.opacity(0.55))
        b.rect(0, yFace - 2 * u, w, 2 * u, hx("#F2F2EE"))
        // 선로로 떨어지는 승강장 옆면
        b.vgrad(0, yFace, w, yBed - yFace, [st(0, hx("#2E3034")), st(0.5, hx("#4E5156")), st(1, hx("#35373B"))])
        for x in stride(from: 10 * u, to: w, by: 52 * u) {
            b.rect(x, yFace + 3 * u, 1, yBed - yFace - 3 * u, .black.opacity(0.25))
        }
        b.rect(0, yFace, w, 4 * u, .black.opacity(0.4))
        // 위에서 본 선로: 콘크리트 바닥, 부채꼴로 벌어지는 침목, 레일 둘(먼 것은 가늘고 가까운 것은 굵다)
        b.vgrad(0, yBed, w, yEnd - yBed, [st(0, hx("#41454A")), st(0.25, hx("#6A6F75")), st(1, hx("#5C6066"))])
        var grainLight = Path()
        var grainDark = Path()
        for _ in 0..<600 {
            let x = rng.next() * w
            let y = yBed + rng.next() * (yEnd - yBed)
            if rng.next() > 0.5 { grainLight.addRect(b.box(x, y, 1.3, 1)) } else { grainDark.addRect(b.box(x, y, 1.3, 1)) }
        }
        b.fill(grainLight, .white.opacity(0.10))
        b.fill(grainDark, .black.opacity(0.18))
        b.vgrad(0, yBed, w, 14 * u, [st(0, .black.opacity(0.45)), st(1, .black.opacity(0))])
        let railFar = yBed + 16 * u, railNear = yBed + 62 * u
        let sTop = railFar - 7 * u, sBottom = railNear + 13 * u
        var sleeperShade = Path()
        for x in stride(from: -400 * u, to: w + 400 * u, by: 40 * u) {
            var sleeper = Path()
            sleeper.move(to: CGPoint(x: ray(b, x, sBottom, sTop), y: sTop))
            sleeper.addLine(to: CGPoint(x: ray(b, x + 19 * u, sBottom, sTop), y: sTop))
            sleeper.addLine(to: CGPoint(x: x + 19 * u, y: sBottom))
            sleeper.addLine(to: CGPoint(x: x, y: sBottom))
            sleeper.closeSubpath()
            b.grad(sleeper, 0, sTop, 0, sBottom, [st(0, hx("#7A7F86")), st(1, hx("#989DA4"))])
            sleeperShade.move(to: CGPoint(x: ray(b, x + 19 * u, sBottom, sTop), y: sTop))
            sleeperShade.addLine(to: CGPoint(x: ray(b, x + 22 * u, sBottom, sTop), y: sTop))
            sleeperShade.addLine(to: CGPoint(x: x + 22 * u, y: sBottom))
            sleeperShade.addLine(to: CGPoint(x: x + 19 * u, y: sBottom))
            sleeperShade.closeSubpath()
        }
        b.fill(sleeperShade, .black.opacity(0.28))
        let rails: [(Double, Double)] = [(railFar, 3.6), (railNear, 6)]
        for rail in rails {
            let ry = rail.0, th = rail.1 * u
            b.rect(0, ry + th, w, th * 0.55, .black.opacity(0.42))
            b.rect(0, ry, w, th, hx("#9BA1A8"))
            b.rect(0, ry, w, th * 0.3, hx("#EEF1F3"))
            b.rect(0, ry + th * 0.72, w, th * 0.28, hx("#565B62"))
            for x in stride(from: -400 * u, to: w + 400 * u, by: 40 * u) {
                let px = ray(b, x + 5 * u, sBottom, ry)
                b.rect(px, ry - th * 0.5, th * 1.6, th * 0.5, hx("#33373C"))
                b.rect(px, ry + th, th * 1.6, th * 0.5, hx("#33373C"))
            }
        }
    }

    /// 낮: 등 아래 은은한 빛. 밤: 전체를 어둡게 한 뒤 등불이 따뜻하게 번지고 광고판이 환하다.
    private static func lighting(_ b: Brush, night: Bool) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yEnd = b.y(end)
        let area = b.box(0, yTop, w, yEnd - yTop)
        if night {
            var dim = b.ctx
            dim.blendMode = .multiply
            dim.fill(Path(area), with: .color(hx("#3D3558")))
        }
        var add = b.ctx
        add.blendMode = .plusLighter
        let glow = b.on(add)
        for lx in lampX(b) {
            let gx = lx + 43 * u, gy = lampY(b) + 8 * u
            if night {
                glow.ctx.fill(Path(area), with: .radialGradient(
                    Gradient(stops: [st(0, rgb(255, 170, 70, 0.62)), st(0.45, rgb(240, 140, 50, 0.25)), st(1, rgb(240, 140, 50, 0))]),
                    center: CGPoint(x: gx, y: gy + 40 * u), startRadius: 2, endRadius: CGFloat(170 * u)))
                glow.glow(gx, gy, from: 0, to: 40 * u, [st(0, rgb(255, 236, 190, 0.8)), st(1, rgb(255, 236, 190, 0))],
                          in: b.box(gx - 60 * u, gy - 40 * u, 120 * u, 80 * u))
            } else {
                glow.glow(gx, gy + 15 * u, from: 2, to: 120 * u, [st(0, rgb(255, 250, 230, 0.13)), st(1, rgb(255, 250, 230, 0))], in: area)
            }
        }
        if night {
            for lx in lampX(b) {
                b.rrect(lx + 4 * u, lampY(b) + 6 * u, 78 * u, 4 * u, 2 * u, hx("#FFF0C8"))
            }
            glow.glow(62 * u, b.y(0.485), from: 4, to: 90 * u,
                      [st(0, rgb(255, 244, 220, 0.5)), st(0.5, rgb(255, 230, 190, 0.14)), st(1, rgb(255, 230, 190, 0))], in: area)
        }
    }

    // MARK: 들어오는 열차(옆모습)

    /// a: 0 = 아직 안 보임, 1 = 문이 화면 가운데 오게 섬. open: 문이 열린 정도(0~1)
    static func train(_ ctx: GraphicsContext, size: CGSize, tint: RGB, arriving a: Double, open: Double) {
        guard a > 0.01 else { return }
        let b = Brush(ctx, size)
        let u = b.u, w = b.w
        let car = 560 * u
        let e = 1 - pow(1 - a, 2.4)
        let offset = (1 - e) * (w + car + 200 * u)
        let nose = -car - 176 * u + offset
        guard nose < w else { return }
        let yRoof = b.y(0.352), yBody = b.y(0.735), yUnder = b.y(0.775), yEnd = b.y(end)
        let yWinT = b.y(0.405), yWinB = b.y(0.545)
        // 바닥에 드리운 그림자
        b.rect(max(nose, 0), yBody, w, yEnd - yBody, .black.opacity(0.35))
        var k = 0
        while nose + Double(k) * car < w {
            let x0 = nose + Double(k) * car
            if x0 + car > 0 {
                carBody(b, x0: x0, length: car, first: k == 0, tint: tint, open: open,
                        yRoof: yRoof, yBody: yBody, yUnder: yUnder, yWinT: yWinT, yWinB: yWinB)
            }
            k += 1
        }
    }

    private static func carBody(_ b: Brush, x0: Double, length: Double, first: Bool, tint: RGB, open: Double,
                                yRoof: Double, yBody: Double, yUnder: Double, yWinT: Double, yWinB: Double) {
        let u = b.u
        let x = x0 + 3 * u, len = length - 6 * u
        // 지붕 위 장치와 아래 장치
        b.rrect(x + 40 * u, yRoof - 7 * u, len - 80 * u, 9 * u, 3 * u, hx("#6C7279"))
        b.rect(x + 6 * u, yBody - 2 * u, len - 12 * u, yUnder - yBody + 2 * u, hx("#34383D"))
        for bx in [x + 70 * u, x + len - 150 * u] {
            b.rrect(bx, yBody + 3 * u, 80 * u, yUnder - yBody + 6 * u, 3 * u, hx("#262A2E"))
            for wx in [bx + 16 * u, bx + 62 * u] {
                b.dot(wx, yUnder + 4 * u, 12 * u, hx("#1A1C1F"))
                b.dot(wx, yUnder + 4 * u, 8 * u, hx("#5D6269"))
                b.dot(wx, yUnder + 4 * u, 3 * u, hx("#2A2D31"))
            }
        }
        b.rrect(x + 200 * u, yBody + 2 * u, 120 * u, 20 * u, 2 * u, hx("#3F444A"))
        // 차체(스테인리스)
        let body = b.round(x, yRoof, len, yBody - yRoof, top: first ? 16 * u : 9 * u, bottom: 4 * u)
        b.grad(body, 0, yRoof, 0, yBody, [st(0, hx("#F3F5F6")), st(0.25, hx("#DDE1E4")), st(0.7, hx("#C9CDD2")), st(1, hx("#AEB4BA"))])
        var ribs = Path()
        for y in stride(from: yWinB + 26 * u, to: yBody - 6 * u, by: 4 * u) {
            ribs.addRect(b.box(x + 4 * u, y, len - 8 * u, 0.8))
        }
        b.fill(ribs, .white.opacity(0.4))
        b.rect(x + 2 * u, yRoof + 1, len - 4 * u, 1, .white.opacity(0.7))
        // 노선색 띠(창 위와 창 아래)
        b.rect(x, yRoof + 12 * u, len, 5 * u, tint.color())
        b.rect(x, yWinB + 10 * u, len, 9 * u, tint.color())
        b.rect(x, yWinB + 10 * u, len, 1, .white.opacity(0.35))
        // 창과 문
        let doors = [60.0, 340.0]
        let windows: [(Double, Double)] = [(140, 180), (420, 116)]
        for win in windows {
            sideWindow(b, x: x0 + win.0 * u, y: yWinT, w: win.1 * u, h: yWinB - yWinT)
        }
        if first {
            // 운전실 창과 전조등
            b.rrect(x + 10 * u, yWinT, 34 * u, yWinB - yWinT, 8 * u, hx("#1E2630"))
            b.grad(b.round(x + 10 * u, yWinT, 34 * u, yWinB - yWinT, 8 * u), x, yWinT, x + 40 * u, yWinB,
                   [st(0, .white.opacity(0.25)), st(0.5, .white.opacity(0)), st(1, .white.opacity(0.08))])
            b.glow(x + 6 * u, yBody - 16 * u, from: 0, to: 46 * u, [st(0, rgb(255, 246, 214, 0.85)), st(1, rgb(255, 246, 214, 0))],
                   in: b.box(x - 46 * u, yBody - 62 * u, 92 * u, 92 * u))
            b.dot(x + 6 * u, yBody - 16 * u, 4 * u, .white)
        }
        for d in doors {
            sideDoor(b, x: x0 + d * u, w: 62 * u, yTop: yRoof + 20 * u, yBottom: yBody - 3 * u, yWinT: yWinT, yWinB: yWinB, open: open)
        }
        // 칸 사이 틈
        b.rect(x0 + length - 3 * u, yRoof + 8 * u, 6 * u, yBody - yRoof - 8 * u, hx("#22262A"))
    }

    /// 불 켜진 객실이 보이는 옆 창
    private static func sideWindow(_ b: Brush, x: Double, y: Double, w: Double, h: Double) {
        let u = b.u
        let shape = b.round(x, y, w, h, 9 * u)
        b.grad(shape, 0, y, 0, y + h, [st(0, hx("#FFF7E0")), st(0.5, hx("#F3E9CF")), st(1, hx("#D9CFB6"))])
        var inside = b.ctx
        inside.clip(to: shape)
        let c = b.on(inside)
        // 손잡이 봉과 손잡이, 건너편 창틀
        c.rect(x, y + 9 * u, w, 2 * u, hx("#B9BEC4"))
        for hxPos in stride(from: x + 12 * u, to: x + w, by: 17 * u) {
            c.rect(hxPos, y + 11 * u, 1.4 * u, 9 * u, hx("#E8E8E4"))
            var tri = Path()
            tri.move(to: CGPoint(x: hxPos + 0.7 * u, y: y + 19 * u))
            tri.addLine(to: CGPoint(x: hxPos + 5 * u, y: y + 26 * u))
            tri.addLine(to: CGPoint(x: hxPos - 3.6 * u, y: y + 26 * u))
            tri.closeSubpath()
            c.ctx.stroke(tri, with: .color(hx("#8C3A3A")), style: StrokeStyle(lineWidth: CGFloat(1.6 * u), lineJoin: .round))
        }
        c.rrect(x + 14 * u, y + 30 * u, w - 28 * u, h, 6 * u, hx("#2A3138").opacity(0.55))
        c.grad(Path(b.box(x, y, w, h)), x, y, x + w * 0.6, y + h,
               [st(0, .white.opacity(0.30)), st(0.35, .white.opacity(0.02)), st(1, .white.opacity(0.10))])
        b.ctx.stroke(shape, with: .color(hx("#1B1D20")), lineWidth: CGFloat(2.4 * u))
    }

    /// 출입문: 닫혀 있으면 문짝 두 장, 열리면 양옆으로 밀리며 밝은 객실이 보인다
    private static func sideDoor(_ b: Brush, x: Double, w: Double, yTop: Double, yBottom: Double, yWinT: Double, yWinB: Double, open: Double) {
        let u = b.u
        let h = yBottom - yTop
        // 문 안쪽(열렸을 때 보이는 객실)
        b.vgrad(x, yTop, w, h, [st(0, hx("#FFF8E6")), st(0.55, hx("#EFE6D0")), st(0.56, hx("#B9BBBD")), st(1, hx("#A4A7AA"))])
        b.rect(x + w / 2 - 1.2 * u, yTop, 2.4 * u, h * 0.56, hx("#C9CDD2"))
        var clipped = b.ctx
        clipped.clip(to: Path(b.box(x, yTop, w, h)))
        let c = b.on(clipped)
        let half = w / 2
        let slide = half * 0.92 * min(max(open, 0), 1)
        for side in [-1.0, 1.0] {
            let lx = side < 0 ? x - slide : x + half + slide
            c.hgrad(lx, yTop, half, h, [st(0, hx("#B7BCC2")), st(0.3, hx("#E4E7EA")), st(0.6, hx("#CBD0D4")), st(1, hx("#B4B9BF"))])
            let glass = c.round(lx + 7 * u, yWinT + 2 * u, half - 14 * u, yWinB - yWinT - 4 * u, 6 * u)
            c.grad(glass, 0, yWinT, 0, yWinB, [st(0, hx("#FFF7E0")), st(1, hx("#DDD3BA"))])
            c.ctx.stroke(glass, with: .color(hx("#1B1D20")), lineWidth: CGFloat(2 * u))
            c.rect(side < 0 ? lx + half - 1.2 * u : lx, yTop, 1.2 * u, h, hx("#2A2D31"))
        }
        b.ctx.stroke(Path(b.box(x, yTop, w, h)), with: .color(hx("#8E949A")), lineWidth: CGFloat(1.4 * u))
    }
}

/// 승강장 그림(값이 같으면 다시 그리지 않는다)
private struct PlatformLayer: View, Equatable {
    let hex: String
    let night: Bool
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            PlatformArt.scene(ctx, size: size, tint: RGB(hex: hex), night: night)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 승강장: 선로 쪽에서 승강장을 정면으로 바라본 모습.
/// 타일 벽 · 노선도 광고판 · 전광판과 역명판 · 나무 의자 · 둥근 기둥 · 점자 블록 · 선로. 밤에는 등불이 따뜻하게 번진다.
/// arriving(0~1)이 1에 가까울수록 열차가 오른쪽에서 들어와 서고, 다 서면 문이 열린다.
struct PlatformFullScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    var arriving: Double = 0
    var destination: String = ""
    var boardTime: String = ""
    @State private var smooth = Smoother()
    @State private var doorSmooth = Smoother()

    var body: some View {
        let target = min(max(arriving, 0), 1)
        GeometryReader { geo in
            let size = geo.size
            let board = PlatformArt.boardRect(size)
            let sign = PlatformArt.signRect(size)
            ZStack(alignment: .topLeading) {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    PlatformLayer(hex: line.color, night: isNight(context.date), size: size).equatable()
                }
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let blink = Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
                    boardView(target: target, blink: blink)
                        .frame(width: board.width, height: board.height)
                        .offset(x: board.minX, y: board.minY)
                }
                signView
                    .frame(width: sign.width, height: sign.height)
                    .offset(x: sign.minX, y: sign.minY)
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let a = smooth.step(to: target, at: t, rate: 0.9)
                    let open = doorSmooth.step(to: a > 0.985 ? 1 : 0, at: t, rate: 1.6)
                    Canvas { ctx, size in
                        PlatformArt.train(ctx, size: size, tint: RGB(hex: line.color), arriving: a, open: open)
                    }
                }
            }
        }
        .background(Color(hex: "#D6CAB4"))
        .accessibilityHidden(true)
    }

    /// 전광판: 행선지와 남은 시간(곧 들어올 때 깜빡임), 아래 줄에 지금 역 ▸ 다음 역
    private func boardView(target: Double, blink: Bool) -> some View {
        LEDPanel {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(destination.isEmpty ? "다음 열차" : destination)
                        .foregroundStyle(P.ledGreen)
                        .shadow(color: P.ledGreen.opacity(0.6), radius: 2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text(boardTime.isEmpty ? "--:--" : boardTime)
                        .foregroundStyle(target > 0.6 ? P.ledRed : P.amber)
                        .shadow(color: (target > 0.6 ? P.ledRed : P.amber).opacity(0.6), radius: 2)
                        .opacity(target > 0.02 && target < 0.6 && !blink ? 0.45 : 1)
                }
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                if let next {
                    Text("\(station) ▸ \(next)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }

    /// 벽 역명판: 흰 판에 노선 배지와 역 이름, 아래 노선색 줄
    private var signView: some View {
        HStack(spacing: 6) {
            LineBadge(line: line, size: 20)
            Text(station)
                .font(.pre(16, .bold))
                .foregroundStyle(Color(hex: "#14161A"))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: line.color)).frame(height: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color(hex: "#CFC8B8"), lineWidth: 1))
        .shadow(color: Color(hex: "#281E0A").opacity(0.3), radius: 2, y: 2)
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

// MARK: - 열차 안

/// 긴 의자에 앉아 맞은편을 바라본 객실(바닥과 천장이 안쪽으로 물러나고, 바로 앞의 봉과 손잡이는 크게, 맞은편 손잡이는 작게 보인다): 창과 창밖 · 긴 의자(임산부 배려석) · 양옆 출입문과 문 위 노선도 ·
/// 천장 조명과 광고 · 선반 · 손잡이. 실제 전동차 사진을 보고 그렸다.
/// 서울교통공사형: 청록 의자 · 스테인리스 의자 끝판 · 노선색 바닥 길. 코레일형(수인분당선 등): 파란 의자 · 흰 끝판 · 청회색 바닥 길 · 밤색 손잡이.
private enum TrainArt {
    static let top = 0.24
    static let cove = 0.325
    static let adBottom = 0.368
    static let rack = 0.378
    static let winTop = 0.405
    static let winBottom = 0.545
    static let seatBack = 0.553
    static let seat = 0.612
    static let lip = 0.648
    static let kick = 0.69
    static let end = 0.87
    static let rail = 0.356
    static let vanish = 0.47

    /// 바닥·천장의 선이 소실점으로 모이게: (x, yRef)를 지나는 선이 높이 y에서 갖는 x
    private static func ray(_ b: Brush, _ x: Double, _ yRef: Double, _ y: Double) -> Double {
        let vx = b.w / 2
        let vy = b.y(vanish)
        return vx + (x - vx) * (y - vy) / (yRef - vy)
    }

    /// 코레일이 운영하는 노선(객실 생김새가 다르다)
    static func isKorail(_ lineID: String) -> Bool {
        ["1", "gyeongui", "gyeongchun", "suin", "gyeonggang", "seohae"].contains(lineID)
    }

    static func seatColor(_ korail: Bool) -> RGB {
        RGB(hex: korail ? "#2F49B8" : "#1E8296")
    }

    /// 천장 가운데 안내 표시기 자리
    static func monitorRect(_ size: CGSize) -> CGRect {
        let u = Double(size.width) / 390
        let y = (Double(size.height) * 0.305).rounded() + 9 * u
        return CGRect(x: 100 * u, y: y, width: 190 * u, height: 20 * u)
    }

    private struct Glass {
        let x: Double
        let y: Double
        let w: Double
        let h: Double
        let r: Double
    }

    private static func window(_ b: Brush) -> Glass {
        Glass(x: 76 * b.u, y: b.y(winTop), w: 238 * b.u, h: b.y(winBottom) - b.y(winTop), r: 12 * b.u)
    }

    /// 양옆 출입문의 왼쪽 끝과 너비
    private static func doors(_ b: Brush) -> [(x: Double, w: Double)] {
        [(-10 * b.u, 62 * b.u), (b.w - 52 * b.u, 62 * b.u)]
    }

    private static func doorGlass(_ b: Brush, _ dx: Double) -> Glass {
        Glass(x: dx + 13 * b.u, y: b.y(winTop) + 2 * b.u, w: 36 * b.u, h: b.y(0.535) - b.y(winTop), r: 8 * b.u)
    }

    private static func glassPath(_ b: Brush) -> Path {
        var p = Path()
        var all = [window(b)]
        for d in doors(b) { all.append(doorGlass(b, d.x)) }
        for g in all {
            p.addRoundedRect(in: b.box(g.x, g.y, g.w, g.h), cornerSize: CGSize(width: g.r, height: g.r))
        }
        return p
    }

    // MARK: 창밖

    static func outside(_ ctx: GraphicsContext, size: CGSize, tint: RGB, pos: Double, speed: Double,
                        platform: Double, above: Bool, hour: Int) {
        let base = Brush(ctx, size)
        var clipped = ctx
        clipped.clip(to: glassPath(base))
        let b = base.on(clipped)
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let scroll = pos * 520 * u
        let all = b.box(0, b.y(top), w, b.y(end) - b.y(top))
        if above {
            sky(b, scroll: scroll, hour: hour, area: all)
        } else {
            tunnel(b, scroll: scroll, speed: speed, area: all)
        }
        if platform > 0.01 {
            var layerCtx = clipped
            layerCtx.opacity = platform
            layerCtx.drawLayer { layer in
                station(base.on(layer), scroll: scroll, tint: tint, area: all)
            }
        }
        // 유리에 비친 실내 빛
        let win = window(b)
        var streaks = Path()
        for x0 in [win.x + 30 * u, win.x + 150 * u] {
            streaks.move(to: CGPoint(x: x0, y: y0))
            streaks.addLine(to: CGPoint(x: x0 + 26 * u, y: y0))
            streaks.addLine(to: CGPoint(x: x0 - 14 * u, y: y1))
            streaks.addLine(to: CGPoint(x: x0 - 40 * u, y: y1))
            streaks.closeSubpath()
        }
        b.fill(streaks, .white.opacity(0.07))
        b.vgrad(0, y0, w, 16 * u, [st(0, .white.opacity(0.16)), st(1, .white.opacity(0))])
    }

    /// 터널: 어두운 벽의 이음매와 전선이 지나가고, 등불이 빠를수록 길게 늘어진다
    private static func tunnel(_ b: Brush, scroll: Double, speed: Double, area: CGRect) {
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let h = y1 - y0
        b.grad(Path(area), 0, y0, 0, y1, [st(0, hx("#0D0F12")), st(0.5, hx("#1C2024")), st(1, hx("#0A0C0E"))])
        let joint = 86 * u
        let j0 = Int((scroll / joint).rounded(.down))
        for k in (j0 - 1)...(j0 + 7) {
            let x = Double(k) * joint - scroll
            b.rect(x, y0, 2, h, .white.opacity(0.05))
            b.rect(x + 2, y0, 1, h, .black.opacity(0.3))
        }
        let cables: [(Double, String, Double)] = [(0.30, "#3D4248", 2), (0.36, "#2D3237", 1.5), (0.44, "#474C52", 2.5), (0.80, "#30353A", 2)]
        for cable in cables {
            b.rect(0, y0 + h * cable.0, w, cable.2 * u, hx(cable.1))
        }
        let clampGap = 43 * u
        let c0 = Int((scroll / clampGap).rounded(.down))
        for k in (c0 - 1)...(c0 + 12) {
            b.rect(Double(k) * clampGap - scroll, y0 + h * 0.29, 3 * u, h * 0.18, hx("#22262A"))
        }
        let gap = 300 * u
        let g0 = Int((scroll / gap).rounded(.down))
        let lamp = rgb(255, 226, 160)
        for k in (g0 - 1)...(g0 + 3) {
            let x = Double(k) * gap - scroll + 120 * u
            let y = y0 + h * 0.2
            let len = (6 + 60 * speed) * u
            b.glow(x + 4 * u, y + 1.7 * u, from: 0, to: 34 * u, [st(0, rgb(255, 214, 140, 0.45)), st(1, rgb(255, 214, 140, 0))],
                   in: b.box(x - 36 * u, y - 36 * u, 72 * u + len, 72 * u))
            b.grad(b.round(x, y, len, 3.4 * u, 1.7 * u), x, 0, x + len, 0, [st(0, lamp), st(1, lamp.opacity(0))])
        }
    }

    /// 정차 때 창밖: 타일 벽이 미끄러져 들어온다(노선색 띠, 역명판, 기둥)
    private static func station(_ b: Brush, scroll: Double, tint: RGB, area: CGRect) {
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let h = y1 - y0
        b.fill(Path(area), hx("#EFE7D6"))
        let tile = 13 * u
        let off = scroll.truncatingRemainder(dividingBy: tile)
        let grout = rgb(120, 100, 70, 0.22)
        for x in stride(from: -off, to: w, by: tile) { b.rect(x, y0, 1, h, grout) }
        for y in stride(from: y0 + 4 * u, to: y1, by: tile) { b.rect(0, y, w, 1, grout) }
        b.rect(0, y0 + h * 0.62, w, 7 * u, tint.color())
        let span = 260 * u
        let s0 = Int((scroll / span).rounded(.down))
        for k in (s0 - 1)...(s0 + 3) {
            let x = Double(k) * span - scroll + 60 * u
            let py = y0 + h * 0.2
            b.rrect(x, py, 92 * u, 24 * u, 3 * u, .white)
            b.rect(x, py + 20 * u, 92 * u, 4 * u, tint.color())
            b.rect(x + 22 * u, py + 7 * u, 48 * u, 6 * u, hx("#2A2C30"))
            b.rect(x + 150 * u, y0 - 4 * u, 30 * u, h + 8 * u, hx("#F6F1E4"))
            b.rect(x + 150 * u, y0 - 4 * u, 4 * u, h + 8 * u, .black.opacity(0.12))
            b.rect(x + 176 * u, y0 - 4 * u, 4 * u, h + 8 * u, .black.opacity(0.18))
        }
        b.vgrad(0, y0, w, h, [st(0, rgb(255, 250, 235, 0.25)), st(1, rgb(60, 45, 20, 0.12))])
    }

    /// 지상 구간: 시간대에 맞는 하늘, 천천히 가는 먼 건물과 빠르게 지나가는 전주
    private static func sky(_ b: Brush, scroll: Double, hour: Int, area: CGRect) {
        let u = b.u, w = b.w
        let y0 = b.y(winTop), y1 = b.y(winBottom)
        let day = hour >= 7 && hour < 19
        let colors: [Color]
        if hour >= 7 && hour < 17 {
            colors = [hx("#69B4EE"), hx("#BFE2F8")]
        } else if hour >= 17 && hour < 19 {
            colors = [hx("#4B3F7A"), hx("#F0895C"), hx("#FFC870")]
        } else {
            colors = [hx("#080C22"), hx("#1B2552")]
        }
        b.ctx.fill(Path(area), with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1)))
        if day {
            // 구름
            let loop = w + 120 * u
            for k in 0..<3 {
                var x = (Double(k) * 170 * u - scroll * 0.03).truncatingRemainder(dividingBy: loop)
                if x < 0 { x += loop }
                x -= 60 * u
                let y = y0 + (14 + Double(k) * 13) * u
                let puffs: [(Double, Double, Double)] = [(0, 0, 9), (12, 0, 12), (26, 0, 9), (13, 4, 7)]
                for puff in puffs {
                    b.dot(x + puff.0 * u, y + puff.1 * u, puff.2 * u, .white.opacity(0.85))
                }
            }
        } else {
            for k in 0..<30 {
                b.rect(Double((k * 53) % 390) * u, y0 + Double((k * 29) % 60) * u, 1.2, 1.2, .white.opacity(0.8))
            }
        }
        let layers: [(Double, Int, String, String, Int)] = [(0.12, 34, "#9DB0C4", "#131A36", 3), (0.3, 54, "#7F93A8", "#0D1228", 7)]
        let lit = day ? Color.white.opacity(0.35) : rgb(255, 214, 140, 0.9)
        for layer in layers {
            let span = 40 * u
            let k0 = Int((scroll * layer.0 / span).rounded(.down))
            for k in (k0 - 1)...(k0 + 11) {
                let seed = (((k * 37 + layer.4 * 11) % 97) + 97) % 97
                let bh = (Double(layer.1) * 0.5 + Double(seed % layer.1)) * u
                let bw = span - 3 * u
                let x = Double(k) * span - scroll * layer.0
                b.rect(x, y1 - bh, bw, bh, hx(day ? layer.2 : layer.3))
                var row = 0
                for yy in stride(from: y1 - bh + 4 * u, to: y1 - 3 * u, by: 7 * u) {
                    var col = 0
                    for xx in stride(from: x + 4 * u, to: x + bw - 4 * u, by: 7 * u) {
                        if (((k * 7 + row * 3 + col * 5) % 3) + 3) % 3 == 0 { b.rect(xx, yy, 3 * u, 3.5 * u, lit) }
                        col += 1
                    }
                    row += 1
                }
            }
        }
        let pole = hx(day ? "#4A4F57" : "#05070F")
        let poleGap = 190 * u
        let p0 = Int((scroll / poleGap).rounded(.down))
        for k in (p0 - 1)...(p0 + 3) {
            let x = Double(k) * poleGap - scroll
            b.rect(x, y0 - 10 * u, 4 * u, y1 - y0 + 20 * u, pole)
            b.rect(x - 12 * u, y0 + 16 * u, 28 * u, 2 * u, pole)
        }
        b.rect(0, y0 + 12 * u, w, 1, .black.opacity(day ? 0.45 : 0.6))
    }

    // MARK: 객실(움직이지 않는 부분)

    static func interior(_ ctx: GraphicsContext, size: CGSize, tint: RGB, korail: Bool) {
        let b = Brush(ctx, size)
        var rng = LCG(seed: 977)
        walls(b)
        ceiling(b)
        luggageRack(b)
        farHandles(b, tint: tint, korail: korail)
        for d in doors(b) { door(b, x: d.x, w: d.w, tint: tint) }
        floorArea(b, tint: tint, korail: korail, rng: &rng)
        bench(b, korail: korail)
        railPosts(b)
        b.vgrad(0, b.y(top), b.w, b.y(end) - b.y(top), [st(0, .white.opacity(0.06)), st(0.6, .black.opacity(0)), st(1, rgb(10, 14, 22, 0.10))])
    }

    /// 흰 벽판(유리 자리는 뚫어 둔다)과 창틀
    private static func walls(_ b: Brush) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yCove = b.y(cove), yKick = b.y(kick), yEnd = b.y(end), yRack = b.y(rack)
        var wall = Path(b.box(0, yTop, w, yEnd - yTop))
        wall.addPath(glassPath(b))
        b.ctx.fill(wall, with: .linearGradient(
            Gradient(stops: [st(0, hx("#F6F6F4")), st(0.6, hx("#EFEFEC")), st(1, hx("#E2E2DE"))]),
            startPoint: CGPoint(x: 0, y: yCove), endPoint: CGPoint(x: 0, y: yKick)), style: FillStyle(eoFill: true))
        let win = window(b)
        for x in [win.x - 10 * u, win.x + win.w + 10 * u] {
            b.rect(x, yRack, 1, yKick - yRack, rgb(120, 125, 130, 0.25))
        }
        b.ctx.stroke(b.round(win.x, win.y, win.w, win.h, win.r), with: .color(hx("#17191C")), lineWidth: CGFloat(3.2 * u))
        b.ctx.stroke(b.round(win.x - 2.6 * u, win.y - 2.6 * u, win.w + 5.2 * u, win.h + 5.2 * u, 14 * u), with: .color(hx("#C9CDD2")), lineWidth: CGFloat(1 * u))
        b.rect(win.x + win.w / 2 - 1.5 * u, win.y, 3 * u, win.h, hx("#17191C"))
        b.vgrad(win.x, win.y + win.h + 3 * u, win.w, 9 * u, [st(0, rgb(40, 44, 50, 0.16)), st(1, rgb(40, 44, 50, 0))])
    }

    /// 천장과 긴 조명, 굽은 면의 광고(색 면과 글줄 느낌만)
    private static func ceiling(_ b: Brush) {
        let u = b.u, w = b.w
        let yTop = b.y(top), yCove = b.y(cove), yAd = b.y(adBottom)
        b.vgrad(0, yTop, w, yCove - yTop, [st(0, .white), st(1, hx("#F1F1EF"))])
        // 천장 판 이음이 맞은편 벽 쪽으로 모인다
        for x in stride(from: -240 * u, to: w + 240 * u, by: 48 * u) {
            b.line(x, yCove, ray(b, x, yCove, yTop), yTop, rgb(120, 125, 130, 0.28), 1)
        }
        let yLight = b.y(0.309)
        b.rrect(-4 * u, yLight, w + 8 * u, 5 * u, 2 * u, hx("#D5D8DB"))
        b.rrect(-4 * u, yLight + 1.2 * u, w + 8 * u, 3 * u, 1.5 * u, .white)
        var add = b.ctx
        add.blendMode = .plusLighter
        b.on(add).vgrad(0, yLight, w, 40 * u, [st(0, .white.opacity(0.35)), st(1, .white.opacity(0))])
        b.vgrad(0, yCove, w, yAd - yCove, [st(0, hx("#E9E9E6")), st(1, hx("#F4F4F2"))])
        b.rect(0, yCove, w, 1, rgb(120, 125, 130, 0.35))
        let ads: [(String, String)] = [("#2E6FB7", "#9CC9F1"), ("#E7A23B", "#FAE6B8"), ("#3C9C77", "#C5E8D8"),
                                       ("#B5568F", "#F2CFE2"), ("#3A4A6B", "#BDC8DD"), ("#D9534F", "#F6C9C6")]
        for (k, ad) in ads.enumerated() {
            let x = (8 + Double(k) * 64) * u
            let y = yCove + 5 * u
            let aw = 58 * u
            let ah = yAd - yCove - 10 * u
            b.rrect(x - 1.5 * u, y - 1.5 * u, aw + 3 * u, ah + 3 * u, 2 * u, hx("#C6CACE"))
            b.grad(Path(b.box(x, y, aw, ah)), x, y, x + aw, y + ah, [st(0, hx(ad.0)), st(1, hx(ad.1))])
            b.dot(x + 12 * u, y + ah / 2, 5.5 * u, .white.opacity(0.85))
            b.rect(x + 22 * u, y + ah * 0.3, 28 * u, 3 * u, .white.opacity(0.9))
            b.rect(x + 22 * u, y + ah * 0.58, 19 * u, 2.2 * u, .white.opacity(0.65))
        }
    }

    /// 창 위 선반: 받침 · 구멍 뚫린 판 · 앞 봉 · 벽에 진 그림자
    private static func luggageRack(_ b: Brush) {
        let u = b.u
        let yAd = b.y(adBottom), yRack = b.y(rack)
        let win = window(b)
        let step = (win.w + 8 * u) / 4
        for k in 0...4 {
            let x = win.x - 4 * u + Double(k) * step
            var arm = Path()
            arm.move(to: CGPoint(x: x, y: yAd + 1 * u))
            arm.addQuadCurve(to: CGPoint(x: x + 7 * u, y: yRack + 9 * u), control: CGPoint(x: x, y: yRack + 8 * u))
            b.ctx.stroke(arm, with: .color(hx("#A7ADB3")), lineWidth: CGFloat(2.4 * u))
        }
        b.rect(win.x - 8 * u, yRack, win.w + 16 * u, 6 * u, hx("#C6CBD0"))
        var holes = Path()
        for x in stride(from: win.x - 5 * u, to: win.x + win.w + 7 * u, by: 4 * u) {
            holes.addRect(b.box(x, yRack + 2 * u, 1.6 * u, 1.6 * u))
        }
        b.fill(holes, rgb(60, 66, 74, 0.55))
        b.vgrad(win.x - 10 * u, yRack + 6 * u, win.w + 20 * u, 4 * u, [st(0, hx("#F4F6F8")), st(0.5, hx("#AEB4BA")), st(1, hx("#7B8188"))])
        b.vgrad(win.x - 8 * u, yRack + 10 * u, win.w + 16 * u, 12 * u, [st(0, rgb(40, 44, 50, 0.2)), st(1, rgb(40, 44, 50, 0))])
    }

    /// 맞은편 손잡이 열: 멀리 있어서 작게 보인다
    private static func farHandles(_ b: Brush, tint: RGB, korail: Bool) {
        let u = b.u
        let win = window(b)
        let y = b.y(rack) + 15 * u
        b.vgrad(win.x - 14 * u, y - 1.3 * u, win.w + 28 * u, 2.6 * u, [st(0, hx("#F6F8FA")), st(1, hx("#8C9299"))])
        let cuff = hx(korail ? "#5A2323" : "#FBFBFA")
        for k in 0..<9 {
            let x = win.x + 10 * u + Double(k) * 27.2 * u
            b.rect(x - 0.8 * u, y + 1 * u, 1.6 * u, 10 * u, hx("#EDEDEA"))
            b.rrect(x - 1.7 * u, y + 9 * u, 3.4 * u, 4 * u, 1, cuff)
            let c = korail ? RGB(hex: "#7A2E2E") : (k < 5 ? RGB(hex: "#B0303B") : tint)
            var tri = Path()
            tri.move(to: CGPoint(x: x, y: y + 12.5 * u))
            tri.addLine(to: CGPoint(x: x + 5 * u, y: y + 20.5 * u))
            tri.addLine(to: CGPoint(x: x - 5 * u, y: y + 20.5 * u))
            tri.closeSubpath()
            b.ctx.stroke(tri, with: .color(c.shade(0.75).color()), style: StrokeStyle(lineWidth: CGFloat(2.4 * u), lineJoin: .round))
            b.ctx.stroke(tri, with: .color(c.shade(1.15).color()), style: StrokeStyle(lineWidth: CGFloat(1 * u), lineJoin: .round))
        }
    }

    /// 출입문: 문틀 · 문 위 노선도 · 결이 있는 스테인리스 문짝 · 검은 고무 테 · 주의 표시 · 문턱
    private static func door(_ b: Brush, x dx: Double, w dw: Double, tint: RGB) {
        let u = b.u
        let yAd = b.y(adBottom), yKick = b.y(kick)
        b.rect(dx - 4 * u, yAd, dw + 8 * u, yKick - yAd + 2 * u, hx("#9EA4AA"))
        b.rrect(dx, yAd + 3 * u, dw, 13 * u, 2 * u, hx("#FBFBF9"))
        b.rect(dx + 6 * u, yAd + 9 * u, dw - 12 * u, 1.6 * u, tint.color())
        for x in stride(from: dx + 9 * u, to: dx + dw - 6 * u, by: 9 * u) {
            let stop = Path(ellipseIn: b.box(x - 2 * u, yAd + 7.8 * u, 4 * u, 4 * u))
            b.fill(stop, .white)
            b.ctx.stroke(stop, with: .color(tint.color()), lineWidth: CGFloat(1.1 * u))
        }
        let g = doorGlass(b, dx)
        let glass = b.round(g.x, g.y, g.w, g.h, g.r)
        var leaf = Path(b.box(dx, yAd + 19 * u, dw, yKick - yAd - 19 * u))
        leaf.addPath(glass)
        b.ctx.fill(leaf, with: .linearGradient(
            Gradient(stops: [st(0, hx("#B7BCC2")), st(0.25, hx("#E2E5E8")), st(0.5, hx("#C9CDD2")), st(0.75, hx("#E8EBED")), st(1, hx("#B4B9BF"))]),
            startPoint: CGPoint(x: dx, y: 0), endPoint: CGPoint(x: dx + dw, y: 0)), style: FillStyle(eoFill: true))
        var grain = Path()
        for y in stride(from: yAd + 22 * u, to: yKick, by: 3 * u) {
            grain.addRect(b.box(dx, y, dw, 0.6))
        }
        var clipped = b.ctx
        clipped.clip(to: leaf, style: FillStyle(eoFill: true))
        clipped.fill(grain, with: .color(.white.opacity(0.22)))
        b.ctx.stroke(glass, with: .color(hx("#1B1D20")), lineWidth: CGFloat(2.6 * u))
        let seam = dx < 0 ? dx + dw - 1.5 * u : dx
        b.rect(seam, yAd + 19 * u, 1.5 * u, yKick - yAd - 19 * u, hx("#2A2D31"))
        let sx = g.x + g.w / 2
        let sy = g.y + g.h + 14 * u
        var caution = Path()
        caution.move(to: CGPoint(x: sx, y: sy - 6 * u))
        caution.addLine(to: CGPoint(x: sx + 6 * u, y: sy + 4 * u))
        caution.addLine(to: CGPoint(x: sx - 6 * u, y: sy + 4 * u))
        caution.closeSubpath()
        b.fill(caution, hx("#F2C230"))
        b.rect(sx - 0.7 * u, sy - 2.5 * u, 1.4 * u, 4 * u, hx("#1B1B1B"))
        b.rect(dx - 4 * u, yKick - 2 * u, dw + 8 * u, 4 * u, hx("#7C8288"))
        b.rect(dx - 4 * u, yKick + 2 * u, dw + 8 * u, 3 * u, hx("#E2B92F"))
    }

    /// 바닥: 점박이 회색 바탕 · 색 길(서울: 노선색, 코레일: 청회색) · 의자 밑 그늘 · 임산부 배려석 앞 분홍 표시
    private static func floorArea(_ b: Brush, tint: RGB, korail: Bool, rng: inout LCG) {
        let u = b.u, w = b.w
        let yKick = b.y(kick), yEnd = b.y(end)
        b.vgrad(0, yKick + 5 * u, w, yEnd - yKick, [st(0, hx("#B9BBBD")), st(0.3, hx("#C9CBCD")), st(1, hx("#BFC1C4"))])
        b.rect(0, yKick + 5 * u, w, 1, .black.opacity(0.12))
        var light = Path()
        var dark = Path()
        for _ in 0..<420 {
            let x = rng.next() * w
            let y = yKick + 6 * u + rng.next() * (yEnd - yKick)
            if rng.next() > 0.5 { light.addRect(b.box(x, y, 1.2, 1)) } else { dark.addRect(b.box(x, y, 1.2, 1)) }
        }
        b.fill(light, .white.opacity(0.3))
        b.fill(dark, rgb(60, 64, 70, 0.22))
        // 바닥 이음이 맞은편 쪽으로 모인다
        for x in stride(from: -400 * u, to: w + 400 * u, by: 70 * u) {
            b.line(x, yEnd, ray(b, x, yEnd, yKick + 5 * u), yKick + 5 * u, rgb(70, 74, 80, 0.28), 1)
        }
        let lane = korail ? RGB(hex: "#5F7091") : tint.mix(RGB(hex: "#FFFFFF"), 0.08)
        let yLane = b.y(0.735)
        b.vgrad(0, yLane, w, yEnd - yLane, [st(0, lane.shade(0.92).color()), st(0.2, lane.color()), st(1, lane.shade(1.05).color())])
        b.rect(0, yLane, w, 1, .white.opacity(0.35))
        b.vgrad(0, yLane + 8 * u, w, 18 * u, [st(0, .white.opacity(0)), st(0.5, .white.opacity(0.28)), st(1, .white.opacity(0))])
        for x in stride(from: -400 * u, to: w + 400 * u, by: 70 * u) {
            b.line(x, yEnd, ray(b, x, yEnd, yLane), yLane, .white.opacity(0.14), 1)
        }
        let bx = 74 * u, bw = 242 * u
        b.vgrad(bx - 16 * u, yKick + 5 * u, bw + 32 * u, 25 * u, [st(0, rgb(20, 24, 28, 0.42)), st(1, rgb(20, 24, 28, 0))])
        let sw = bw / 7
        b.rrect(bx + bw - sw + 3 * u, yKick + 10 * u, sw - 6 * u, 9 * u, 2 * u, hx("#E0457B"))
    }

    /// 긴 의자 일곱 자리(맨 끝은 분홍 임산부 배려석): 등받이 · 방석 · 직물 점무늬 · 의자 밑 난방기 · 양 끝판과 봉
    private static func bench(_ b: Brush, korail: Bool) {
        let u = b.u
        let ySeatB = b.y(seatBack), ySeat = b.y(seat), yLip = b.y(lip), yKick = b.y(kick), yRack = b.y(rack)
        let bx = 74 * u, bw = 242 * u
        let n = 7
        let sw = bw / Double(n)
        let fabric = seatColor(korail)
        let pink = RGB(hex: "#E9769F")
        b.vgrad(bx + 2 * u, yLip, bw - 4 * u, yKick - yLip, [st(0, hx("#8E949A")), st(0.3, hx("#C3C8CD")), st(1, hx("#9CA2A8"))])
        var slots = Path()
        for x in stride(from: bx + 10 * u, to: bx + bw - 10 * u, by: 5 * u) {
            slots.addRect(b.box(x, yLip + (yKick - yLip) * 0.35, 2 * u, (yKick - yLip) * 0.4))
        }
        b.fill(slots, rgb(40, 44, 50, 0.5))
        b.rect(bx, ySeatB - 3 * u, bw, yLip - ySeatB + 3 * u, fabric.shade(0.5).color())
        for i in 0..<n {
            let x = bx + Double(i) * sw
            let c = i == n - 1 ? pink : fabric
            b.grad(b.round(x + 1.2 * u, ySeatB, sw - 2.4 * u, ySeat - ySeatB, top: 7 * u, bottom: 3 * u), 0, ySeatB, 0, ySeat,
                   [st(0, c.shade(1.18).color()), st(0.5, c.color()), st(1, c.shade(0.78).color())])
            b.rect(x + 5 * u, ySeatB + 1.5 * u, sw - 10 * u, 1, .white.opacity(0.35))
            b.grad(b.round(x + 0.8 * u, ySeat - 1 * u, sw - 1.6 * u, yLip - ySeat + 1 * u, top: 3 * u, bottom: 5 * u), 0, ySeat, 0, yLip,
                   [st(0, c.shade(0.7).color()), st(0.25, c.shade(1.12).color()), st(0.7, c.shade(0.98).color()), st(1, c.shade(0.66).color())])
            var weave = Path()
            var row = 0
            for yy in stride(from: ySeatB + 6 * u, to: ySeat - 3 * u, by: 5 * u) {
                let shift = row % 2 == 1 ? 2.5 * u : 0
                for xx in stride(from: x + 6 * u + shift, to: x + sw - 5 * u, by: 5 * u) {
                    weave.addRect(b.box(xx, yy, 1.1 * u, 1.1 * u))
                }
                row += 1
            }
            for xx in stride(from: x + 6 * u, to: x + sw - 5 * u, by: 5 * u) {
                weave.addRect(b.box(xx, ySeat + 7 * u, 1.1 * u, 1.1 * u))
            }
            b.fill(weave, c.shade(1.4).color(0.5))
        }
        let ends: [(Double, Double)] = [(bx - 13 * u, 1), (bx + bw + 13 * u, -1)]
        for end in ends {
            let ex = end.0, dir = end.1
            var plate = Path()
            plate.move(to: CGPoint(x: ex - dir * 2 * u, y: yKick))
            plate.addLine(to: CGPoint(x: ex + dir * 13 * u, y: yKick))
            plate.addLine(to: CGPoint(x: ex + dir * 13 * u, y: b.y(0.5)))
            plate.addQuadCurve(to: CGPoint(x: ex - dir * 2 * u, y: b.y(0.56)), control: CGPoint(x: ex + dir * 2 * u, y: b.y(0.505)))
            plate.closeSubpath()
            let stops: [Gradient.Stop] = korail
                ? [st(0, hx("#E3E5E7")), st(0.5, hx("#FCFCFC")), st(1, hx("#DCDEE1"))]
                : [st(0, hx("#9EA4AA")), st(0.4, hx("#E6E9EC")), st(0.7, hx("#C4C9CE")), st(1, hx("#8F959B"))]
            b.grad(plate, ex - 13 * u, 0, ex + 13 * u, 0, stops)
            b.ctx.stroke(plate, with: .color(rgb(90, 96, 104, 0.6)), lineWidth: 1)
            let px = ex + dir * 4 * u
            var pipe = Path()
            pipe.move(to: CGPoint(x: px, y: yKick - 3 * u))
            pipe.addLine(to: CGPoint(x: px, y: b.y(0.47)))
            pipe.addQuadCurve(to: CGPoint(x: px + dir * 8 * u, y: yRack + 9 * u), control: CGPoint(x: px, y: b.y(0.41)))
            let coats: [(Double, String)] = [(4.2, "#7C838A"), (2.6, "#CDD2D7"), (0.9, "#F8FAFB")]
            for coat in coats {
                b.ctx.stroke(pipe, with: .color(hx(coat.1)), style: StrokeStyle(lineWidth: CGFloat(coat.0 * u), lineCap: .round))
            }
        }
    }

    /// 손잡이 봉을 천장에 잇는 흰 받침
    private static func railPosts(_ b: Brush) {
        let u = b.u
        let yRail = b.y(rail)
        for x in stride(from: 30 * u, to: b.w, by: 110 * u) {
            b.line(x, b.y(top) + 60 * u, x, yRail, hx("#E9EBED"), 4 * u, round: true)
        }
    }

    // MARK: 바로 앞의 봉과 손잡이(흔들림)

    /// 우리 쪽 봉(가까워서 굵다)과 손잡이 열. 열차가 흔들리면 손잡이가 따라 흔들린다. 서울: 왼쪽 빨강·오른쪽 노선색, 코레일: 밤색.
    static func handles(_ ctx: GraphicsContext, size: CGSize, time t: Double, speed: Double, tint: RGB, korail: Bool) {
        let b = Brush(ctx, size)
        let u = b.u
        let yRail = b.y(rail)
        let yTop = b.y(top) - 20 * u, yEnd = b.y(end) + 20 * u
        for px in [20 * u, b.w - 29 * u] {
            b.rect(px + 7 * u, yTop, 9 * u, yEnd - yTop, rgb(20, 24, 28, 0.16))
            b.hgrad(px, yTop, 9 * u, yEnd - yTop, [st(0, hx("#6F767D")), st(0.3, hx("#F4F6F8")), st(0.55, hx("#BCC2C8")), st(1, hx("#5F666D"))])
        }
        b.vgrad(-20 * u, yRail - 2.6 * u, b.w + 40 * u, 5.2 * u, [st(0, hx("#F6F8FA")), st(0.5, hx("#B9BFC5")), st(1, hx("#7C838A"))])
        let left = RGB(hex: korail ? "#7A2E2E" : "#B0303B")
        let right = korail ? RGB(hex: "#7A2E2E") : tint
        let cuff = hx(korail ? "#5A2323" : "#FBFBFA")
        for k in 0..<10 {
            let x = (22 + Double(k) * 38) * u
            let swing = sin(t * 1.9 + Double(k) * 0.8) * 0.10 + sin(t * 3.3 + Double(k) * 1.9) * 0.03
            let sway = swing * max(speed, 0.06)
            let length = 24 * u
            let ex = x + sin(sway) * length
            let ey = yRail + cos(sway) * length
            b.line(x, yRail + 2 * u, ex, ey, hx("#F2F2EF"), 3.4 * u)
            b.line(x, yRail + 2 * u, ex, ey, rgb(150, 152, 150, 0.6), 0.7 * u)
            // 끈 방향을 따라 돌린 좌표로 손잡이를 그린다
            func pt(_ dx: Double, _ dy: Double) -> CGPoint {
                CGPoint(x: ex + dx * cos(sway) + dy * sin(sway), y: ey - dx * sin(sway) + dy * cos(sway))
            }
            var cuffPath = Path()
            cuffPath.move(to: pt(0, -1 * u))
            cuffPath.addLine(to: pt(0, 7 * u))
            ctx.stroke(cuffPath, with: .color(cuff), style: StrokeStyle(lineWidth: CGFloat(6.4 * u), lineCap: .round))
            var tri = Path()
            tri.move(to: pt(0, 7 * u))
            tri.addLine(to: pt(9.5 * u, 22 * u))
            tri.addLine(to: pt(-9.5 * u, 22 * u))
            tri.closeSubpath()
            let c = k < 5 ? left : right
            ctx.stroke(tri, with: .color(c.shade(0.7).color()), style: StrokeStyle(lineWidth: CGFloat(4.6 * u), lineJoin: .round))
            ctx.stroke(tri, with: .color(c.shade(1.15).color()), style: StrokeStyle(lineWidth: CGFloat(2 * u), lineJoin: .round))
        }
    }
}

/// 객실 그림(값이 같으면 다시 그리지 않는다)
private struct TrainInteriorLayer: View, Equatable {
    let hex: String
    let korail: Bool
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            TrainArt.interior(ctx, size: size, tint: RGB(hex: hex), korail: korail)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 열차 안: 긴 의자에 앉아 맞은편을 바라본 모습.
/// 창밖: 달리는 중 터널 등이 지나가고 → 감속하며 느려지다 승강장 벽이 미끄러져 들어온다. 지상 구간은 시간대에 맞는 하늘과 건물.
/// 달리는 중에만 그림 전체가 아주 살짝 흔들리고 손잡이가 따라 흔들린다.
struct TrainFullScene: View {
    let line: SubwayLine
    let current: String
    let next: String?
    var motion: RideMotion = .moving
    var aboveGround = false
    @State private var scroller = Scroller()
    @State private var speedSmooth = Smoother()
    @State private var platformSmooth = Smoother()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let monitor = TrainArt.monitorRect(size)
            let korail = TrainArt.isKorail(line.id)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let rel = t.truncatingRemainder(dividingBy: 1000)
                let speed = speedSmooth.step(to: motion.speed, at: t, rate: 0.7)
                let platform = platformSmooth.step(to: motion.platform, at: t, rate: 1.1)
                let pos = scroller.advance(to: t, speed: speed)
                let hour = KST.calendar.component(.hour, from: context.date)
                // 달릴 때만: 느린 좌우 흔들림에 잔떨림을 조금
                let jx = (sin(rel * 1.3) * 1.2 + sin(rel * 2.9) * 0.5 + sin(rel * 19.0) * 0.2) * speed
                let jy = (sin(rel * 4.7) * 0.4 + sin(rel * 7.3) * 0.25 + sin(rel * 23.0) * 0.15) * speed
                // 가까운 것일수록 더 크게 흔들려서 깊이가 느껴진다
                ZStack(alignment: .topLeading) {
                    Group {
                        Canvas { ctx, size in
                            TrainArt.outside(ctx, size: size, tint: RGB(hex: line.color), pos: pos, speed: speed,
                                             platform: platform, above: aboveGround, hour: hour)
                        }
                        TrainInteriorLayer(hex: line.color, korail: korail, size: size).equatable()
                        StationTicker(current: current, next: next)
                            .frame(width: monitor.width, height: monitor.height)
                            .offset(x: monitor.minX, y: monitor.minY)
                    }
                    .offset(x: jx, y: jy)
                    Canvas { ctx, size in
                        TrainArt.handles(ctx, size: size, time: rel, speed: speed, tint: RGB(hex: line.color), korail: korail)
                    }
                    .offset(x: jx * 2.4, y: jy * 1.6)
                }
                .scaleEffect(1.02)
            }
        }
        .background(Color(hex: "#EFEFEC"))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// 천장 가운데 LED 안내 표시기: 이번 역(초록)과 다음 역(주황). 역이 바뀌면 새 이름이 아래에서 위로 밀려 올라온다.
private struct StationTicker: View {
    let current: String
    let next: String?

    var body: some View {
        HStack(spacing: 10) {
            item(label: "이번 역", name: current, color: P.ledGreen)
            if let next {
                item(label: "다음", name: next, color: P.amber)
            }
        }
        .font(.system(size: 12, weight: .bold, design: .monospaced))
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#0B0C0E"))
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Color(hex: "#33373C"), lineWidth: 2))
        .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
        .animation(.easeInOut(duration: 0.35), value: current)
    }

    private func item(label: String, name: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
            Text(name)
                .id(name)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)))
        }
        .foregroundStyle(color)
        .shadow(color: color.opacity(0.6), radius: 2)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}
