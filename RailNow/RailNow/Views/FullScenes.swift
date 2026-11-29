import SwiftUI

// 안내 화면 전체를 채우는 지하철역 그림(잇고가 직접 그린 그림).
// 통로 한가운데 서서 앞을 바라보는 한 점 투시로 그린다: 실제 치수(미터)로 잡은 점을 화면에 투영한다.
// 위 30%쯤은 안내 띠에, 아래 21%쯤은 정보 띠에 가려지므로 소실점을 화면 54% 높이에 둔다.

private enum P {
    static let amber = Color(hex: "#FFB400")
    static let ledGreen = Color(hex: "#7CFF8A")
    static let ledRed = Color(hex: "#FF5A4E")
}

// MARK: - 투시 도구

/// 공간의 한 점(미터). x: 왼쪽(-)·오른쪽(+), y: 바닥에서 높이, z: 앞으로 거리
private struct V3 {
    let x: Double
    let y: Double
    let z: Double
    init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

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

/// 눈높이 eye(미터)에서 앞을 보는 카메라
private struct Cam {
    let cx: Double
    let cy: Double
    let f: Double
    let eye: Double

    init(size: CGSize, eye: Double) {
        cx = Double(size.width) / 2
        cy = Double(size.height) * 0.545
        f = Double(size.width) * 0.62
        self.eye = eye
    }

    func p(_ v: V3) -> CGPoint {
        CGPoint(x: cx + f * v.x / v.z, y: cy - f * (v.y - eye) / v.z)
    }
}

/// 옆면(x 고정) 네모
private func wx(_ x: Double, _ y0: Double, _ y1: Double, _ z0: Double, _ z1: Double) -> [V3] {
    [V3(x, y0, z0), V3(x, y0, z1), V3(x, y1, z1), V3(x, y1, z0)]
}

/// 바닥·천장처럼 누운 면(y 고정) 네모
private func fy(_ y: Double, _ x0: Double, _ x1: Double, _ z0: Double, _ z1: Double) -> [V3] {
    [V3(x0, y, z0), V3(x0, y, z1), V3(x1, y, z1), V3(x1, y, z0)]
}

/// 정면을 보는 면(z 고정) 네모
private func fz(_ z: Double, _ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double) -> [V3] {
    [V3(x0, y0, z), V3(x1, y0, z), V3(x1, y1, z), V3(x0, y1, z)]
}

/// 투영해서 그리는 붓. 멀수록 fog 색으로 조금씩 흐려진다.
private struct Pen {
    var ctx: GraphicsContext
    let cam: Cam
    let size: CGSize
    let fog: RGB
    let fogDiv: Double
    let fogMax: Double

    func on(_ other: GraphicsContext) -> Pen {
        var p = self
        p.ctx = other
        return p
    }

    func k(_ z: Double) -> Double {
        min(fogMax, max(0, (z - 0.3) / fogDiv))
    }

    func tone(_ c: RGB, _ z: Double, _ a: Double = 1) -> Color {
        c.mix(fog, k(z)).color(a)
    }

    func path(_ pts: [V3]) -> Path {
        var p = Path()
        for (i, v) in pts.enumerated() {
            let q = cam.p(v)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    var full: Path { Path(CGRect(origin: .zero, size: size)) }

    func fill(_ pts: [V3], _ c: RGB) {
        ctx.fill(path(pts), with: .color(tone(c, pts[0].z)))
    }

    func fill(_ pts: [V3], _ c: RGB, z: Double) {
        ctx.fill(path(pts), with: .color(tone(c, z)))
    }

    func fill(_ pts: [V3], color: Color) {
        ctx.fill(path(pts), with: .color(color))
    }

    func fill(_ pts: [V3], from a: V3, to b: V3, _ stops: [Gradient.Stop]) {
        ctx.fill(path(pts), with: .linearGradient(Gradient(stops: stops), startPoint: cam.p(a), endPoint: cam.p(b)))
    }

    func fill(path: Path, from a: V3, to b: V3, _ stops: [Gradient.Stop]) {
        ctx.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: cam.p(a), endPoint: cam.p(b)))
    }

    /// 모서리를 둥글린 다각형을 길에 더한다(rm: 미터 단위 반지름, 변 길이의 30%를 넘지 않는다)
    func addRounded(_ pts: [V3], _ rm: Double, into path: inout Path) {
        let q = pts.map { cam.p($0) }
        let n = q.count
        guard n >= 3 else { return }
        var minSide = Double.greatestFiniteMagnitude
        var zr = Double.greatestFiniteMagnitude
        for i in 0..<n {
            let a = q[i]
            let b = q[(i + 1) % n]
            let dx = Double(a.x - b.x)
            let dy = Double(a.y - b.y)
            minSide = min(minSide, (dx * dx + dy * dy).squareRoot())
            zr = min(zr, pts[i].z)
        }
        let r = CGFloat(min(cam.f * rm / max(zr, 0.6), minSide * 0.3))
        let start = CGPoint(x: (q[n - 1].x + q[0].x) / 2, y: (q[n - 1].y + q[0].y) / 2)
        path.move(to: start)
        for i in 0..<n {
            let a = q[i]
            let b = q[(i + 1) % n]
            let mid = i == n - 1 ? start : CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            path.addArc(tangent1End: a, tangent2End: mid, radius: r)
        }
        path.closeSubpath()
    }

    func rounded(_ pts: [V3], _ rm: Double) -> Path {
        var p = Path()
        addRounded(pts, rm, into: &p)
        return p
    }

    /// 마무리: 조명 번짐 · 소실점 쪽 옅은 안개 · 위는 따뜻하게 아래는 어둡게 · 가장자리 어둡게 · 고운 입자
    func finish(lights: [[V3]], haze: Double) {
        var glowCtx = ctx
        glowCtx.blendMode = .plusLighter
        glowCtx.drawLayer { layer in
            layer.addFilter(.blur(radius: 26))
            let glow = on(layer)
            for quad in lights {
                glow.fill(quad, color: Color(hex: "#FFF8E8").opacity(0.10))
            }
        }
        let warm = Color(hex: "#FFFAF0")
        let center = CGPoint(x: cam.cx, y: cam.cy - 5)
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [warm.opacity(haze), warm.opacity(0)]),
            center: center, startRadius: 0, endRadius: size.width * 0.21))
        ctx.fill(full, with: .linearGradient(
            Gradient(stops: [
                .init(color: Color(hex: "#FFF6E6").opacity(0.07), location: 0),
                .init(color: .black.opacity(0), location: 0.5),
                .init(color: Color(hex: "#0A0C14").opacity(0.14), location: 1),
            ]),
            startPoint: CGPoint(x: 0, y: size.height * 0.28), endPoint: CGPoint(x: 0, y: size.height * 0.82)))
        vignette(0.22)
        var rng = LCG(seed: 777)
        let w = Double(size.width)
        let h = Double(size.height)
        var lightGrain = Path()
        var darkGrain = Path()
        for _ in 0..<2600 {
            let x = rng.next() * w
            let y = h * 0.28 + rng.next() * h * 0.54
            let dot = CGRect(x: x, y: y, width: 1, height: 1)
            if rng.next() > 0.5 { lightGrain.addRect(dot) } else { darkGrain.addRect(dot) }
        }
        ctx.fill(lightGrain, with: .color(.white.opacity(0.05)))
        ctx.fill(darkGrain, with: .color(.black.opacity(0.045)))
    }

    func line(_ a: V3, _ b: V3, _ color: Color, _ width: Double, round: Bool = false) {
        var p = Path()
        p.move(to: cam.p(a))
        p.addLine(to: cam.p(b))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: CGFloat(width), lineCap: round ? .round : .butt))
    }

    /// 화면 가장자리를 살짝 어둡게
    func vignette(_ strength: Double) {
        let c = CGPoint(x: cam.cx, y: cam.cy)
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [.black.opacity(0), .black.opacity(strength)]),
            center: c, startRadius: size.width * 0.2, endRadius: size.height * 0.7))
    }
}

/// 그라디언트 한 점
private func st(_ location: Double, _ color: Color) -> Gradient.Stop {
    Gradient.Stop(color: color, location: CGFloat(location))
}

/// 늘 같은 무늬가 나오는 난수(바닥 점박이, 입자)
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

/// 천장에 매달린 LED 안내판(검은 판 · 점으로 찍힌 글자 느낌)
private struct LEDPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: "#08090A"))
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
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Color(hex: "#34373C"), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.3), radius: 5, y: 3)
    }
}

// MARK: - 승강장

/// 승강장 치수와 그림
private enum PlatformArt {
    static let eye = 1.55
    static let z0 = 0.3
    static let zf = 70.0
    static let psd = -1.9      // 스크린도어 면
    static let wall = 2.4      // 반대쪽 벽
    static let top = 3.3
    static let glass = 2.35    // 유리 높이
    static let module = 2.6    // 스크린도어 한 칸 길이
    static let boardZ = 2.5
    static let fog = RGB(hex: "#CFCDC8")

    static func makePen(_ ctx: GraphicsContext, _ size: CGSize) -> Pen {
        Pen(ctx: ctx, cam: Cam(size: size, eye: eye), size: size, fog: fog, fogDiv: 45, fogMax: 0.55)
    }

    /// 매달린 전광판이 놓일 자리
    static func boardRect(_ size: CGSize) -> CGRect {
        let cam = Cam(size: size, eye: eye)
        let a = cam.p(V3(-0.95, 2.88, boardZ))
        let b = cam.p(V3(0.95, 2.44, boardZ))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    static func glassPath(_ pen: Pen) -> Path {
        pen.path(wx(psd, 0, glass, z0, zf))
    }

    /// 유리 너머: 선로, 건너편 벽과 광고판
    static func back(_ ctx: GraphicsContext, size: CGSize, tint: RGB) {
        var c = ctx
        let base = makePen(ctx, size)
        c.clip(to: glassPath(base))
        let pen = base.on(c)
        c.fill(pen.full, with: .color(Color(hex: "#1A1C1F")))
        let fw = -6.2
        pen.fill(wx(fw, -1.2, 4, z0, zf), RGB(hex: "#4A4D52"), z: 6)
        let ads = [RGB(hex: "#C9D9E6"), RGB(hex: "#E9D6C3"), RGB(hex: "#D5E3CF")]
        var n = 0
        for z in stride(from: 1.5, to: zf, by: 7.0) {
            pen.fill(wx(fw + 0.02, 0.6, 2.2, z, z + 3.2), RGB(hex: "#F2EEE4"))
            pen.fill(wx(fw + 0.02, 0.7, 2.1, z + 0.1, z + 3.1), ads[n % 3])
            n += 1
        }
        pen.fill(wx(fw + 0.03, 2.5, 2.75, z0, zf), tint, z: 6)
        // 선로 바닥 · 침목 · 레일
        pen.fill(fy(-1.15, psd - 0.2, fw, z0, zf), RGB(hex: "#2A2A2C"), z: 6)
        for z in stride(from: z0 + 0.2, to: zf, by: 0.7) {
            pen.fill(fy(-1.13, -2.6, -4.9, z, z + 0.25), RGB(hex: "#4A4643"))
        }
        for x in [-3.0, -4.45] {
            pen.fill(fy(-1.0, x, x + 0.08, z0, zf), RGB(hex: "#B9BEC4"), z: 4)
        }
        // 승강장 옆면
        pen.fill(wx(psd - 0.2, 0, -1.15, z0, zf), RGB(hex: "#6B6E72"), z: 4)
    }

    /// 들어오는 열차(a: 0 = 아직 안 보임, 1 = 승강장에 섬)
    static func train(_ ctx: GraphicsContext, size: CGSize, tint: RGB, arriving a: Double) {
        guard a > 0.01 else { return }
        var c = ctx
        let base = makePen(ctx, size)
        c.clip(to: glassPath(base))
        let pen = base.on(c)
        let cam = pen.cam
        let e = 1 - pow(1 - a, 2.2)
        let front = z0 + (1 - e) * 95 - 6 * e
        let tx = -2.2, tb = -4.95, roof = 3.05, bottom = -0.55
        // 터널 안쪽에서 번지는 전조등 빛
        if front > 4 {
            let p = cam.p(V3(-3.6, 0.4, front))
            let radius = cam.f * 3.5 / front + 30
            let warm = Color(hex: "#FFF4D6")
            c.fill(pen.full, with: .radialGradient(
                Gradient(colors: [warm.opacity(0.95), warm.opacity(0)]),
                center: p, startRadius: 0, endRadius: CGFloat(radius)))
        }
        let zs = max(front, z0)
        let ze = front + 160
        guard ze > z0 else { return }
        // 옆면 차체와 노선색 띠
        pen.fill(wx(tx, bottom, roof, zs, ze), RGB(hex: "#C9CED3"))
        pen.fill(wx(tx, 1.95, 2.12, zs, ze), tint)
        pen.fill(wx(tx, 0.1, 0.2, zs, ze), tint)
        // 칸마다 문과 불 켜진 창
        var z = front + 0.8
        let limit = min(ze, zf)
        while z < limit {
            if z + 4.9 >= z0 {
                let w0 = max(z + 1.6, z0)
                let w1 = z + 4.4
                if w1 > w0 {
                    pen.fill(wx(tx + 0.01, 0.95, 1.8, w0, w1), RGB(hex: "#FFF6DE"))
                }
                let d0 = max(z, z0)
                let d1 = z + 1.3
                if d1 > d0 {
                    pen.fill(wx(tx + 0.01, 0, 1.9, d0, d1), RGB(hex: "#AEB4BA"))
                    let dw0 = max(z + 0.15, z0)
                    if z + 1.15 > dw0 {
                        pen.fill(wx(tx + 0.02, 1.05, 1.7, dw0, z + 1.15), RGB(hex: "#FFF3D6"))
                    }
                }
            }
            z += 4.9
        }
        // 앞머리: 운전실 창 · 노선색 띠 · 전조등
        if front > z0 {
            pen.fill(fz(front, tx, tb, bottom, roof), RGB(hex: "#D9DDE1"))
            pen.fill(fz(front, tx - 0.25, tb + 0.25, 1.25, 2.4), RGB(hex: "#1D2228"))
            pen.fill(fz(front, tx - 0.1, tb + 0.1, 0.0, 0.22), tint)
            for x in [tx - 0.45, tb + 0.45] {
                let p = cam.p(V3(x, 0.55, front))
                let px = Double(p.x), py = Double(p.y)
                let r = max(1.5, cam.f * 0.12 / front)
                let big = r * 3.2
                let halo = CGRect(x: px - big, y: py - big, width: big * 2, height: big * 2)
                c.fill(Path(ellipseIn: halo), with: .radialGradient(
                    Gradient(colors: [Color(hex: "#FFFAE6").opacity(0.9), Color(hex: "#FFFAE6").opacity(0)]),
                    center: p, startRadius: 0, endRadius: CGFloat(big)))
                c.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
    }

    /// 승강장 본체: 천장 조명 · 벽 · 바닥 · 점자 블록 · 스크린도어
    static func front(_ ctx: GraphicsContext, size: CGSize, tint: RGB) {
        let pen = makePen(ctx, size)
        let cam = pen.cam
        // 승강장 끝
        pen.fill(fz(zf, psd, wall, 0, top), RGB(hex: "#B9B7B2"))

        // 천장과 긴 조명
        pen.fill(fy(top, psd, wall, z0, zf), RGB(hex: "#E4E3DF"), z: 4)
        for z in stride(from: 1.0, to: zf, by: 0.6) {
            pen.line(V3(psd, top, z), V3(wall, top, z), pen.tone(RGB(hex: "#C9C8C3"), z), 1)
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 12))
            let glow = pen.on(layer)
            for x in [-1.1, 0.9] {
                glow.fill(fy(top - 0.02, x, x + 0.4, z0, zf), color: .white.opacity(0.6))
            }
        }
        for x in [-1.1, 0.9] {
            pen.fill(fy(top - 0.02, x + 0.08, x + 0.32, z0, zf), color: .white)
        }

        // 벽: 판 이음 · 노선색 띠 · 역명판 · 의자
        pen.fill(wx(wall, 0, top, z0, zf), RGB(hex: "#EEE9DE"), z: 3)
        for z in stride(from: z0 + 0.4, to: zf, by: 1.2) {
            pen.line(V3(wall, 0, z), V3(wall, top, z), pen.tone(RGB(hex: "#D4CEC1"), z), 1)
        }
        pen.line(V3(wall, 1.2, z0), V3(wall, 1.2, zf), .black.opacity(0.06), 1)
        // 바닥 쪽과 천장 쪽으로 은은한 그늘
        let low = Color(hex: "#3C3830")
        pen.fill(wx(wall, 0, 1.2, z0, zf), from: V3(wall, 1.2, 2), to: V3(wall, 0, 2), [st(0, low.opacity(0)), st(1, low.opacity(0.14))])
        let high = Color(hex: "#282622")
        pen.fill(wx(wall, 2.5, top, z0, zf), from: V3(wall, top, 2), to: V3(wall, 2.5, 2), [st(0, high.opacity(0.16)), st(1, high.opacity(0))])
        pen.fill(wx(wall - 0.005, 2.3, 2.5, z0, zf), tint, z: 3)
        for z in stride(from: 4.0, to: zf, by: 9.0) {
            // 역명판: 벽에서 살짝 뜬 둥근 판과 그 그림자
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 4))
                pen.on(layer).fill(wx(wall - 0.01, 1.38, 2.0, z + 0.03, z + 2.63), color: .black.opacity(0.22))
            }
            let board = pen.rounded(wx(wall - 0.01, 1.45, 2.05, z, z + 2.6), 0.04)
            ctx.fill(board, with: .color(pen.tone(RGB(hex: "#FFFFFF"), z)))
            var clipped = ctx
            clipped.clip(to: board)
            pen.on(clipped).fill(wx(wall - 0.012, 1.45, 2.05, z, z + 0.5), tint)
            pen.fill(wx(wall - 0.012, 1.68, 1.84, z + 0.8, z + 2.2), RGB(hex: "#2A2C30"))
        }
        for z in stride(from: 2.2, to: zf, by: 9.0) {
            let z1 = z + 2.2
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 6))
                pen.on(layer).fill(fy(0, wall, wall - 0.6, z - 0.1, z1 + 0.1), color: .black.opacity(0.25))
            }
            pen.fill(path: pen.rounded(wx(wall - 0.05, 0.9, 0.47, z, z1), 0.05), from: V3(wall - 0.05, 0.9, z), to: V3(wall - 0.05, 0.47, z),
                     [st(0, pen.tone(RGB(hex: "#B4B9BE"), z)), st(1, pen.tone(RGB(hex: "#8E949A"), z))])
            pen.fill(path: pen.rounded(fy(0.45, wall, wall - 0.45, z, z1), 0.04), from: V3(wall, 0.45, z), to: V3(wall - 0.45, 0.45, z),
                     [st(0, pen.tone(RGB(hex: "#A4A9AF"), z)), st(1, pen.tone(RGB(hex: "#CED2D6"), z))])
            pen.fill(wx(wall - 0.45, 0.45, 0.38, z, z1), RGB(hex: "#7E848A"))
            for leg in [z + 0.2, z1 - 0.2] {
                pen.fill(fz(leg, wall - 0.35, wall - 0.3, 0, 0.38), RGB(hex: "#5C6268"))
            }
        }

        // 바닥: 돌판 이음 · 조명 비침
        pen.fill(fy(0, psd, wall, z0, zf), RGB(hex: "#C9C7C2"), z: 3)
        for z in stride(from: z0 + 0.3, to: zf, by: 0.6) {
            pen.line(V3(psd, 0, z), V3(wall, 0, z), pen.tone(RGB(hex: "#BDBBB5"), z), 1)
        }
        for x in [-0.9, 0.1, 1.1] {
            pen.line(V3(x, 0, z0), V3(x, 0, zf), .black.opacity(0.05), 1)
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 10))
            let glow = pen.on(layer)
            for x in [-1.1, 0.9] {
                glow.fill(fy(0, x, x + 0.4, z0 + 0.3, zf), from: V3(0, 0, zf), to: V3(0, 0, 0.8),
                          [st(0, .white.opacity(0.6)), st(0.7, .white.opacity(0.3)), st(1, .white.opacity(0.08))])
            }
            // 벽의 노선색이 바닥에 살짝 비치고, 벽과 만나는 곳은 어둡다
            glow.fill(fy(0, wall - 0.5, wall - 0.05, z0 + 0.3, zf), color: tint.color(0.10))
            glow.fill(fy(0, wall - 0.25, wall, z0, zf), color: .black.opacity(0.16))
        }
        // 노란 점자 블록
        pen.fill(fy(0.002, psd + 0.35, psd + 0.65, z0, zf), RGB(hex: "#F0C21B"), z: 3)
        let dot = RGB(hex: "#C99D06")
        for z in stride(from: z0 + 0.05, to: 14.0, by: 0.1) {
            let r = max(0.4, cam.f * 0.012 / z)
            let color = pen.tone(dot, z)
            for x in stride(from: psd + 0.39, to: psd + 0.63, by: 0.06) {
                let p = cam.p(V3(x, 0.003, z))
                let dotRect = CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
            }
        }

        // 스크린도어: 유리 · 틀 · 문 띠 · 바닥 승차 위치
        let frame = RGB(hex: "#8C939A")
        for z in stride(from: z0 - 1, to: zf, by: module) {
            let d0 = z + 0.55
            let d1 = z + 2.05
            if d1 > z0 {
                pen.fill(wx(psd, 0.02, glass, max(d0, z0), d1), color: Color(hex: "#AAC8D2").opacity(0.10))
            }
            if d1 > z0 + 0.2 {
                // 유리에 비스듬히 맺힌 빛
                let s0 = max(z + 0.6, z0)
                pen.fill(wx(psd, 0.12, glass, s0, d1), from: V3(psd, glass, s0), to: V3(psd, 0.12, d1),
                         [st(0, .white.opacity(0.16)), st(0.35, .white.opacity(0.03)), st(0.7, .white.opacity(0)), st(1, .white.opacity(0.10))])
            }
            for edge in [z + 0.5, z + 0.6, d1, d1 + 0.05] where edge > z0 + 0.1 {
                pen.line(V3(psd, 0, edge), V3(psd, glass, edge), pen.tone(frame, edge), max(1, cam.f * 0.06 / edge))
            }
            let mid = (d0 + d1) / 2
            if mid > z0 + 0.1 {
                pen.line(V3(psd, 0, mid), V3(psd, glass, mid), pen.tone(RGB(hex: "#A9B0B6"), mid), max(1, cam.f * 0.036 / mid))
                let s0 = max(d0 + 0.1, z0 + 0.05)
                if d1 - 0.1 > s0 {
                    pen.fill(wx(psd + 0.005, 1.25, 1.33, s0, d1 - 0.1), tint)
                }
                let f0 = max(d0 + 0.2, z0)
                let f1 = d1 - 0.2
                if f1 > f0 {
                    pen.fill(fy(0.003, psd + 0.75, psd + 1.15, f0, f1), color: pen.tone(tint, f0, 0.85))
                }
            }
        }
        // 유리 위 머리판과 아래 문턱
        pen.fill(wx(psd, glass, top, z0, zf), RGB(hex: "#2E3237"), z: 3)
        pen.fill(wx(psd + 0.01, glass, glass + 0.12, z0, zf), tint, z: 3)
        for z in stride(from: z0 - 1 + 0.55, to: zf, by: module) where z + 1.5 >= z0 {
            pen.fill(wx(psd + 0.01, glass + 0.3, glass + 0.55, max(z + 0.3, z0), z + 1.2), RGB(hex: "#0F1113"))
        }
        pen.fill(wx(psd, 0, 0.12, z0, zf), RGB(hex: "#7D838A"), z: 3)

        var lights: [[V3]] = []
        for x in [-1.1, 0.9] {
            lights.append(fy(top - 0.02, x - 0.1, x + 0.5, z0, zf))
        }
        pen.finish(lights: lights, haze: 0.22)
        // 전광판 매다는 봉
        for x in [-0.6, 0.6] {
            pen.line(V3(x, top, boardZ), V3(x, 2.88, boardZ), Color(hex: "#7E848A"), 2)
        }
    }
}

/// 그림 한 겹(값이 같으면 다시 그리지 않는다)
private struct PlatformLayer: View, Equatable {
    enum Kind { case back, front }
    let kind: Kind
    let hex: String
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            let tint = RGB(hex: hex)
            switch kind {
            case .back: PlatformArt.back(ctx, size: size, tint: tint)
            case .front: PlatformArt.front(ctx, size: size, tint: tint)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 승강장: 승강장에 서서 앞을 바라본 모습.
/// 천장 조명 · 벽과 노선색 띠 · 역명판 · 의자 · 점자 블록 · 스크린도어, 유리 너머 선로.
/// arriving(0~1)이 1에 가까울수록 열차가 터널에서 들어와 유리 너머에 선다.
struct PlatformFullScene: View {
    let line: SubwayLine
    let station: String
    let next: String?
    var arriving: Double = 0
    var destination: String = ""
    var boardTime: String = ""
    @State private var smooth = Smoother()

    var body: some View {
        let target = min(max(arriving, 0), 1)
        GeometryReader { geo in
            let size = geo.size
            let board = PlatformArt.boardRect(size)
            ZStack(alignment: .topLeading) {
                PlatformLayer(kind: .back, hex: line.color, size: size).equatable()
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let a = smooth.step(to: target, at: t, rate: 0.9)
                    Canvas { ctx, size in
                        PlatformArt.train(ctx, size: size, tint: RGB(hex: line.color), arriving: a)
                    }
                }
                PlatformLayer(kind: .front, hex: line.color, size: size).equatable()
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let blink = Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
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
                    .frame(width: board.width, height: board.height)
                    .offset(x: board.minX, y: board.minY)
                }
            }
        }
        .background(Color(hex: "#CFCDC8"))
        .accessibilityHidden(true)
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

// MARK: - 열차 안

/// 객실 치수와 그림
private enum TrainArt {
    static let eye = 1.28
    static let z0 = 0.3
    static let zEnd = 15.6
    static let hw = 1.5        // 객실 반폭
    static let boardZ = 1.7
    static let fog = RGB(hex: "#DCDAD6")

    enum Kind { case seat, door, prio }
    struct Seg {
        let kind: Kind
        let a: Double
        let b: Double
    }
    struct Win {
        let door: Bool
        let z0: Double
        let z1: Double
        let y0: Double
        let y1: Double
    }

    /// 앞으로 가며 의자 구간과 출입문이 번갈아 놓인다. 맨 끝은 교통약자석.
    static let segs: [Seg] = [
        Seg(kind: .seat, a: z0, b: 2.55), Seg(kind: .door, a: 2.55, b: 3.85),
        Seg(kind: .seat, a: 3.85, b: 7.45), Seg(kind: .door, a: 7.45, b: 8.75),
        Seg(kind: .seat, a: 8.75, b: 12.35), Seg(kind: .door, a: 12.35, b: 13.65),
        Seg(kind: .prio, a: 13.65, b: zEnd),
    ]

    static let windows: [Win] = {
        var out: [Win] = []
        for seg in segs {
            if seg.kind == .door {
                let mid = (seg.a + seg.b) / 2
                out.append(Win(door: true, z0: seg.a + 0.2, z1: mid - 0.09, y0: 1.04, y1: 1.66))
                out.append(Win(door: true, z0: mid + 0.09, z1: seg.b - 0.2, y0: 1.04, y1: 1.66))
            } else {
                let n = seg.kind == .prio ? 1 : max(1, Int(((seg.b - seg.a) / 1.2).rounded()))
                let pad = 0.12, gap = 0.14
                let len = (seg.b - seg.a - 2 * pad - Double(n - 1) * gap) / Double(n)
                for i in 0..<n {
                    let start = seg.a + pad + Double(i) * (len + gap)
                    out.append(Win(door: false, z0: max(start, z0), z1: start + len, y0: 0.98, y1: 1.62))
                }
            }
        }
        return out.filter { $0.z1 > $0.z0 }
    }()

    static func makePen(_ ctx: GraphicsContext, _ size: CGSize) -> Pen {
        Pen(ctx: ctx, cam: Cam(size: size, eye: eye), size: size, fog: fog, fogDiv: 30, fogMax: 0.42)
    }

    /// 매달린 LED 안내판이 놓일 자리
    static func boardRect(_ size: CGSize) -> CGRect {
        let cam = Cam(size: size, eye: eye)
        let a = cam.p(V3(-0.66, 2.07, boardZ))
        let b = cam.p(V3(0.66, 1.86, boardZ))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    /// 한쪽 벽의 창 모양을 모두 더한 길
    static func windowPath(_ pen: Pen, s: Double, into path: inout Path) {
        for win in windows {
            pen.addRounded(winQuad(s, win), windowRadius, into: &path)
        }
    }

    private static func wrap(_ v: Double, _ span: Double) -> Double {
        let m = v.truncatingRemainder(dividingBy: span)
        return m < 0 ? m + span : m
    }

    // MARK: 창밖

    static func outside(_ ctx: GraphicsContext, size: CGSize, tint: RGB, pos: Double, speed: Double,
                        platform: Double, above: Bool, hour: Int) {
        let base = makePen(ctx, size)
        let travel = pos * 16
        for s in [-1.0, 1.0] {
            var c = ctx
            var clip = Path()
            windowPath(base, s: s, into: &clip)
            c.clip(to: clip)
            let pen = base.on(c)
            if above {
                sky(pen, s: s, travel: travel, hour: hour)
            } else {
                tunnel(pen, s: s, travel: travel, speed: speed)
            }
            // 정차 때 왼쪽 창밖은 승강장
            if s < 0 && platform > 0.01 {
                var layerCtx = c
                layerCtx.opacity = platform
                layerCtx.drawLayer { layer in
                    station(pen.on(layer), s: s, travel: travel, tint: tint)
                }
            }
        }
    }

    private static func tunnel(_ pen: Pen, s: Double, travel: Double, speed: Double) {
        let cam = pen.cam
        pen.ctx.fill(pen.full, with: .linearGradient(
            Gradient(colors: [Color(hex: "#15181C"), Color(hex: "#22262B"), Color(hex: "#0C0E10")]),
            startPoint: CGPoint(x: 0, y: cam.cy - 120), endPoint: CGPoint(x: 0, y: cam.cy + 120)))
        // 터널 벽 이음매(지나감)
        let ringGap = 3.0
        for k in 0..<10 {
            let z = wrap(Double(k) * ringGap - travel, ringGap * 10) + z0
            pen.line(V3(s * 2.4, 0.4, z), V3(s * 2.4, 2.4, z), .white.opacity(0.05), max(1, cam.f * 0.04 / z))
        }
        // 벽을 따라 달리는 전선
        let cables: [(Double, String)] = [(1.02, "#3A3F45"), (1.08, "#2E3338"), (1.14, "#454A50"), (1.72, "#30353A")]
        for cable in cables {
            pen.line(V3(s * 2.4, cable.0, z0), V3(s * 2.4, cable.0, 60), Color(hex: cable.1), 1.4)
        }
        // 터널 등: 빠를수록 꼬리가 길다
        let gap = 9.0
        let span = gap * 8
        let warm = Color(hex: "#FFE0A0")
        let tail = 0.25 + 4.5 * speed
        for k in 0..<8 {
            let z = wrap(Double(k) * gap - travel, span) + z0
            let a = cam.p(V3(s * 2.35, 1.46, z))
            let b = cam.p(V3(s * 2.35, 1.46, z + tail))
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            let lw = max(1.6, cam.f * 0.07 / z)
            let grad = Gradient(colors: [warm, warm.opacity(0)])
            let soft = Gradient(colors: [warm.opacity(0.22), warm.opacity(0)])
            pen.ctx.stroke(p, with: .linearGradient(soft, startPoint: a, endPoint: b),
                           style: StrokeStyle(lineWidth: CGFloat(lw * 3.2), lineCap: .round))
            pen.ctx.stroke(p, with: .linearGradient(grad, startPoint: a, endPoint: b),
                           style: StrokeStyle(lineWidth: CGFloat(lw), lineCap: .round))
        }
    }

    /// 정차 때 창밖: 스크린도어 틀 너머 밝은 승강장 벽, 노선색 띠, 역명판
    private static func station(_ pen: Pen, s: Double, travel: Double, tint: RGB) {
        let cam = pen.cam
        pen.ctx.fill(pen.full, with: .color(Color(hex: "#ECE7DB")))
        for y in stride(from: 0.4, to: 3.0, by: 0.3) {
            pen.line(V3(s * 5, y, z0), V3(s * 5, y, 60), .black.opacity(0.06), 1)
        }
        pen.fill(wx(s * 5, 1.55, 1.7, z0, 60), color: tint.color())
        let signShift = wrap(travel, 7)
        for z in stride(from: 3.0 - signShift, to: 40.0, by: 7.0) where z > z0 {
            pen.fill(wx(s * 5, 1.9, 2.3, z, z + 1.6), color: .white)
            pen.fill(wx(s * 5, 1.9, 2.3, z, z + 0.35), color: tint.color())
        }
        pen.fill(fy(0.05, s * 1.75, s * 5, z0, 60), color: Color(hex: "#CFCBC2"))
        let frameShift = wrap(travel, 1.25)
        for z in stride(from: z0 + 1.65 - frameShift, to: 40.0, by: 1.25) where z > z0 + 0.1 {
            pen.line(V3(s * 1.8, 0, z), V3(s * 1.8, 2.4, z), Color(hex: "#5E646B"), max(1, cam.f * 0.05 / z))
        }
    }

    /// 지상 구간 창밖: 시간대에 맞는 하늘, 지나가는 건물과 전주
    private static func sky(_ pen: Pen, s: Double, travel: Double, hour: Int) {
        let cam = pen.cam
        let day = hour >= 7 && hour < 19
        let colors: [Color]
        if hour >= 7 && hour < 17 {
            colors = [Color(hex: "#6FB6EE"), Color(hex: "#BFE0F7"), Color(hex: "#E6F2FA")]
        } else if hour >= 17 && hour < 19 {
            colors = [Color(hex: "#4B3F7A"), Color(hex: "#E7825A"), Color(hex: "#FFC36E")]
        } else {
            colors = [Color(hex: "#070B1F"), Color(hex: "#16214A"), Color(hex: "#26305A")]
        }
        pen.ctx.fill(pen.full, with: .linearGradient(
            Gradient(colors: colors), startPoint: CGPoint(x: 0, y: cam.cy - 260), endPoint: CGPoint(x: 0, y: cam.cy)))
        let horizon = cam.cy + cam.f * eye / 60
        let ground = CGRect(x: 0, y: horizon, width: Double(pen.size.width), height: Double(pen.size.height))
        pen.ctx.fill(Path(ground), with: .color(Color(hex: day ? "#7C8574" : "#151A24")))
        // 건물(세상은 그대로, 열차가 지나간다 → 가까울수록 빨리 지나감)
        let span = 160.0
        let dayA = RGB(hex: "#9AA8B6"), dayB = RGB(hex: "#C9D2DB"), nightC = RGB(hex: "#1A2038")
        let lit = Color(hex: "#FFD68C").opacity(0.85)
        for k in 0..<14 {
            let seed = (k * 37 + 11) % 97
            let x = s * Double(10 + seed % 7)
            let bw = Double(6 + (seed % 5) * 2)
            let bh = Double(8 + seed % 23)
            let z = wrap(Double(k) * span / 14 - travel, span) + 2
            let c = day ? dayA.mix(dayB, Double(seed % 10) / 10) : nightC
            pen.fill(wx(x, -1, bh, z, z + bw), color: c.color())
            if !day {
                var row = 0
                for r in stride(from: 0.0, to: bh, by: 2.2) {
                    var colIndex = 0
                    for q in stride(from: 0.6, to: bw, by: 1.6) {
                        if (k * 7 + row * 3 + colIndex * 5) % 3 == 0 {
                            pen.fill(wx(x, r, r + 0.9, z + q, z + q + 0.6), color: lit)
                        }
                        colIndex += 1
                    }
                    row += 1
                }
            }
        }
        // 선로 옆 전주와 전차선
        let poleGap = 25.0
        let poleColor = Color(hex: day ? "#4A4F57" : "#0A0C12")
        for k in 0..<6 {
            let z = wrap(Double(k) * poleGap - travel, poleGap * 6) + z0
            pen.line(V3(s * 2.6, 0, z), V3(s * 2.6, 6, z), poleColor, max(1.5, cam.f * 0.18 / z))
        }
        for y in [5.2, 5.6] {
            pen.line(V3(s * 2.2, y, z0 + 0.5), V3(s * 2.2, y, 80), .black.opacity(day ? 0.45 : 0.6), 1)
        }
    }

    // MARK: 객실(움직이지 않는 부분)

    static let windowRadius = 0.06
    static let wallC = RGB(hex: "#EFEDE8")
    static let frameC = RGB(hex: "#9299A0")

    static func winQuad(_ s: Double, _ win: Win) -> [V3] {
        wx(s * hw, win.y0, win.y1, win.z0, win.z1)
    }

    static func interior(_ ctx: GraphicsContext, size: CGSize, tint: RGB) {
        let pen = makePen(ctx, size)
        drawCeiling(pen)
        drawFloor(pen, tint: tint)
        endWall(pen)
        for s in [-1.0, 1.0] {
            sideWall(pen, s: s)
            doors(pen, s: s)
            windowGlass(pen, s: s)
            rack(pen, s: s)
        }
        for s in [-1.0, 1.0] {
            furniture(pen, s: s, tint: tint)
        }
        var lights: [[V3]] = []
        for s in [-1.0, 1.0] {
            lights.append(fy(2.21, s * 0.42, s * 0.8, z0, zEnd))
        }
        pen.finish(lights: lights, haze: 0.16)
        // LED 안내판 매다는 봉
        for x in [-0.45, 0.45] {
            pen.line(V3(x, 2.22, boardZ), V3(x, 2.07, boardZ), Color(hex: "#8E949B"), 2)
        }
    }

    /// 천장: 벽 쪽으로 갈수록 어두워지는 굽은 면 + 가운데 평평한 면 + 긴 조명
    private static func drawCeiling(_ pen: Pen) {
        for s in [-1.0, 1.0] {
            let cove = [V3(s * 0.78, 2.22, z0), V3(s * 0.78, 2.22, zEnd), V3(s * hw, 1.94, zEnd), V3(s * hw, 1.94, z0)]
            pen.fill(cove, from: V3(s * 0.78, 2.22, 1.2), to: V3(s * hw, 1.94, 1.2),
                     [st(0, Color(hex: "#ECEBE7")), st(0.55, Color(hex: "#E4E3DF")), st(1, Color(hex: "#D3D1CC"))])
        }
        pen.fill(fy(2.22, -0.78, 0.78, z0, zEnd), RGB(hex: "#EDECE8"), z: 3)
        let seam = RGB(hex: "#D9D8D4")
        for z in stride(from: 0.8, to: zEnd, by: 1.2) {
            var p = Path()
            p.move(to: pen.cam.p(V3(-hw, 1.94, z)))
            p.addLine(to: pen.cam.p(V3(-0.78, 2.22, z)))
            p.addLine(to: pen.cam.p(V3(0.78, 2.22, z)))
            p.addLine(to: pen.cam.p(V3(hw, 1.94, z)))
            pen.ctx.stroke(p, with: .color(pen.tone(seam, z, 0.8)), lineWidth: 0.8)
        }
        // 가운데 송풍구
        pen.fill(fy(2.2, -0.3, 0.3, z0, zEnd), RGB(hex: "#E2E1DD"), z: 3)
        let vent = RGB(hex: "#C6C6C3")
        for z in stride(from: 0.6, to: zEnd, by: 0.3) {
            pen.fill(fy(2.2, -0.2, 0.2, z, z + 0.025), vent)
        }
        // 양쪽 긴 조명(빛 번짐 + 밝은 띠)
        var strips: [(Double, Double, Double)] = []
        for s in [-1.0, 1.0] {
            for z in stride(from: z0, to: zEnd - 0.2, by: 1.2) {
                strips.append((s, z, min(z + 1.12, zEnd - 0.2)))
            }
        }
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 14))
            let glow = pen.on(layer)
            for strip in strips {
                glow.fill(fy(2.21, strip.0 * 0.48, strip.0 * 0.74, strip.1, strip.2), color: Color(hex: "#FFFDF6").opacity(0.75))
            }
        }
        var bright = Path()
        for strip in strips {
            pen.addRounded(fy(2.21, strip.0 * 0.5, strip.0 * 0.72, strip.1, strip.2), 0.03, into: &bright)
        }
        pen.ctx.fill(bright, with: .color(.white))
    }

    /// 바닥: 멀수록 밝아지는 바탕 · 점박이 무늬 · 조명과 의자 색이 비치는 윤기
    private static func drawFloor(_ pen: Pen, tint: RGB) {
        let floorC = RGB(hex: "#A3A4A3")
        pen.fill(fy(0, -hw, hw, z0, zEnd), from: V3(0, 0, zEnd), to: V3(0, 0, 0.9),
                 [st(0, floorC.mix(fog, 0.4).color()), st(0.5, floorC.color()), st(1, floorC.shade(0.9).color())])
        var rng = LCG(seed: 12345)
        var lightDots = Path()
        var darkDots = Path()
        for _ in 0..<520 {
            let z = 0.7 + pow(rng.next(), 1.6) * 7
            let x = (rng.next() * 2 - 1) * 1.05
            let p = pen.cam.p(V3(x, 0, z))
            let r = max(0.35, pen.cam.f * 0.006 / z)
            let rect = CGRect(x: Double(p.x) - r * 1.6, y: Double(p.y) - r * 0.7, width: r * 3.2, height: r * 1.4)
            if rng.next() > 0.5 { lightDots.addEllipse(in: rect) } else { darkDots.addEllipse(in: rect) }
        }
        pen.ctx.fill(lightDots, with: .color(.white.opacity(0.16)))
        pen.ctx.fill(darkDots, with: .color(Color(hex: "#282A2E").opacity(0.12)))
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 9))
            let glow = pen.on(layer)
            for s in [-1.0, 1.0] {
                glow.fill(fy(0, s * 0.42, s * 0.74, z0 + 0.3, zEnd), from: V3(0, 0, zEnd), to: V3(0, 0, 0.8),
                          [st(0, .white.opacity(0.55)), st(0.6, .white.opacity(0.28)), st(1, .white.opacity(0.08))])
                glow.fill(fy(0, s * 1.0, s * 0.8, z0 + 0.3, zEnd), color: tint.color(0.10))
            }
        }
    }

    /// 객실 끝: 옆 칸으로 가는 문과 그 위 안내판
    private static func endWall(_ pen: Pen) {
        pen.fill([V3(-hw, 0, zEnd), V3(hw, 0, zEnd), V3(hw, 1.94, zEnd), V3(0.78, 2.22, zEnd), V3(-0.78, 2.22, zEnd), V3(-hw, 1.94, zEnd)],
                 wallC.shade(0.97))
        pen.ctx.fill(pen.rounded(fz(zEnd, -0.45, 0.45, 0, 1.95), 0.04), with: .color(pen.tone(frameC, zEnd)))
        pen.fill(fz(zEnd, -0.38, 0.38, 0.05, 1.9), RGB(hex: "#CDD1D6"))
        pen.ctx.fill(pen.rounded(fz(zEnd, -0.28, 0.28, 0.95, 1.7), 0.05), with: .color(Color(hex: "#FBF7EC")))
        pen.fill(fz(zEnd, -0.6, 0.6, 1.98, 2.14), color: Color(hex: "#121314"))
    }

    /// 옆벽: 창과 문 유리는 뚫어 두어 뒤의 창밖 그림이 비친다
    private static func sideWall(_ pen: Pen, s: Double) {
        let x = s * hw
        var wall = pen.path(wx(x, 0, 1.94, z0, zEnd))
        windowPath(pen, s: s, into: &wall)
        pen.ctx.fill(wall, with: .linearGradient(
            Gradient(colors: [wallC.color(), wallC.mix(fog, 0.4).color()]),
            startPoint: pen.cam.p(V3(x, 1, z0)), endPoint: pen.cam.p(V3(x, 1, zEnd))), style: FillStyle(eoFill: true))
        // 바닥 쪽으로 갈수록 빛이 약해진다
        let shadow = Color(hex: "#3C3A36")
        pen.fill(wx(x, 0, 0.98, z0, zEnd), from: V3(x, 0.98, 1.4), to: V3(x, 0, 1.4),
                 [st(0, shadow.opacity(0)), st(1, shadow.opacity(0.16))])
    }

    /// 출입문: 문틀 · 스테인리스 문짝 두 장 · 유리 고무 테 · 노란 문턱 · 문 위 안내 화면
    private static func doors(_ pen: Pen, s: Double) {
        let x = s * hw
        let cam = pen.cam
        for seg in segs where seg.kind == .door {
            let a = seg.a, b = seg.b
            let mid = (a + b) / 2
            let glass = windows.filter { $0.door && $0.z0 > a && $0.z1 < b }
            var frame = pen.path(wx(x, 0, 1.92, a, b))
            for win in glass { pen.addRounded(winQuad(s, win), windowRadius, into: &frame) }
            pen.ctx.fill(frame, with: .color(pen.tone(frameC, a)), style: FillStyle(eoFill: true))

            var leaves = Path()
            leaves.addPath(pen.path(wx(x, 0.02, 1.88, a + 0.06, mid - 0.006)))
            leaves.addPath(pen.path(wx(x, 0.02, 1.88, mid + 0.006, b - 0.06)))
            for win in glass { pen.addRounded(winQuad(s, win), windowRadius, into: &leaves) }
            pen.ctx.fill(leaves, with: .linearGradient(
                Gradient(stops: [
                    st(0, pen.tone(RGB(hex: "#A4A9AF"), a)), st(0.35, pen.tone(RGB(hex: "#D4D8DC"), a)),
                    st(0.62, pen.tone(RGB(hex: "#E4E7EA"), a)), st(1, pen.tone(RGB(hex: "#B9BEC4"), a)),
                ]),
                startPoint: cam.p(V3(x, 0.1, a)), endPoint: cam.p(V3(x, 1.85, a))), style: FillStyle(eoFill: true))
            // 결 따라 은은하게 맺힌 빛
            pen.fill(wx(x, 0.02, 1.0, a + 0.06, b - 0.06), from: V3(x, 0.5, a), to: V3(x, 0.5, b),
                     [st(0, .white.opacity(0)), st(0.5, .white.opacity(0.22)), st(1, .white.opacity(0))])
            let rubber = pen.tone(RGB(hex: "#2F3338"), a)
            for win in glass {
                pen.ctx.stroke(pen.rounded(winQuad(s, win), windowRadius), with: .color(rubber),
                               lineWidth: CGFloat(max(1, cam.f * 0.022 / a)))
            }
            pen.fill(fy(0.003, x, s * (hw - 0.12), a + 0.05, b - 0.05), RGB(hex: "#E3B62F"))
            // 문 위 안내 화면
            pen.ctx.fill(pen.rounded(wx(x, 1.72, 1.9, a + 0.25, b - 0.25), 0.02), with: .color(pen.tone(RGB(hex: "#16181B"), a)))
            pen.fill(wx(x, 1.745, 1.875, a + 0.3, b - 0.3), from: V3(x, 1.8, a + 0.3), to: V3(x, 1.8, b - 0.3),
                     [st(0, pen.tone(RGB(hex: "#2B63C9"), a)), st(1, pen.tone(RGB(hex: "#173B86"), a))])
            pen.fill(wx(x, 1.79, 1.83, a + 0.36, b - 0.5), color: .white.opacity(0.75))
        }
    }

    /// 창 유리에 비친 실내 빛과 창틀(검은 고무 + 은색 테)
    private static func windowGlass(_ pen: Pen, s: Double) {
        let x = s * hw
        let cam = pen.cam
        for win in windows where !win.door {
            let shape = pen.rounded(winQuad(s, win), windowRadius)
            pen.fill(path: shape, from: V3(x, win.y1, win.z0), to: V3(x, win.y0, win.z1),
                     [st(0, .white.opacity(0.13)), st(0.4, .white.opacity(0.02)), st(0.75, .white.opacity(0)), st(1, .white.opacity(0.09))])
            // 천장 조명이 유리에 희미하게 비친 줄
            var clipped = pen.ctx
            clipped.clip(to: shape)
            let y = win.y1 - 0.1
            pen.on(clipped).fill(wx(x, y, y + 0.035, win.z0, win.z1), color: .white.opacity(0.16))
            let near = max(win.z0, 0.8)
            pen.ctx.stroke(shape, with: .color(pen.tone(RGB(hex: "#3A3E43"), win.z0)), lineWidth: CGFloat(max(1, cam.f * 0.035 / near)))
            pen.ctx.stroke(shape, with: .color(pen.tone(RGB(hex: "#B9BEC3"), win.z0)), lineWidth: CGFloat(max(0.6, cam.f * 0.012 / near)))
        }
    }

    /// 선반과 그 위 광고, 선반 그림자, 의자 밑 그늘
    private static func rack(_ pen: Pen, s: Double) {
        let x = s * hw
        let cam = pen.cam
        pen.fill(fy(1.74, x, s * 1.16, z0, zEnd - 0.1), RGB(hex: "#BDC2C7"), z: 2)
        let mesh = Color(hex: "#5A6068").opacity(0.35)
        for z in stride(from: z0 + 0.1, to: zEnd, by: 0.22) {
            pen.line(V3(x, 1.74, z), V3(s * 1.16, 1.74, z), mesh, 0.8)
        }
        pen.fill(wx(s * 1.16, 1.715, 1.765, z0, zEnd - 0.1), from: V3(s * 1.16, 1.765, 1), to: V3(s * 1.16, 1.715, 1),
                 [st(0, Color(hex: "#EEF0F2")), st(0.5, Color(hex: "#AEB4BA")), st(1, Color(hex: "#7F858C"))])
        // 광고 틀(부드러운 색 면 + 동그라미와 글줄 느낌)
        let ads: [(String, String)] = [("#CFE0EE", "#EAF2F8"), ("#F6E2CC", "#FBF1E4"), ("#D8EBD0", "#EEF6EA"), ("#E6D9EE", "#F5EEF8")]
        let ink = Color(hex: "#3C465A")
        for seg in segs where seg.kind != .door {
            for z in stride(from: seg.a + 0.15, to: seg.b - 0.5, by: 0.95) {
                let z1 = min(z + 0.85, seg.b - 0.1)
                if z1 < z0 + 0.05 { continue }
                let zs = max(z, z0)
                let frame = [V3(s * 1.46, 1.97, zs), V3(s * 1.46, 1.97, z1), V3(s * 1.12, 2.1, z1), V3(s * 1.12, 2.1, zs)]
                pen.ctx.fill(pen.rounded(frame, 0.015), with: .color(pen.tone(RGB(hex: "#FFFFFF"), zs)))
                let pick = ads[Int(z * 1.7) % 4]
                let a = V3(s * 1.44, 1.98, zs + 0.03)
                let c = V3(s * 1.14, 2.09, z1 - 0.03)
                pen.fill([a, V3(s * 1.44, 1.98, z1 - 0.03), c, V3(s * 1.14, 2.09, zs + 0.03)], from: a, to: c,
                         [st(0, Color(hex: pick.0)), st(1, Color(hex: pick.1))])
                let dot = cam.p(V3(s * 1.36, 2.01, zs + 0.2))
                let r = max(1, cam.f * 0.06 / zs)
                pen.ctx.fill(Path(ellipseIn: CGRect(x: Double(dot.x) - r, y: Double(dot.y) - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.7)))
                if z1 - zs > 0.6 {
                    pen.fill([V3(s * 1.3, 2.03, zs + 0.38), V3(s * 1.3, 2.03, z1 - 0.12), V3(s * 1.27, 2.042, z1 - 0.12), V3(s * 1.27, 2.042, zs + 0.38)],
                             color: ink.opacity(0.35))
                    pen.fill([V3(s * 1.38, 2.0, zs + 0.38), V3(s * 1.38, 2.0, z1 - 0.25), V3(s * 1.36, 2.008, z1 - 0.25), V3(s * 1.36, 2.008, zs + 0.38)],
                             color: ink.opacity(0.22))
                }
            }
        }
        // 선반이 벽에 드리운 그림자
        let dark = Color(hex: "#1E1C18")
        pen.fill(wx(x, 1.45, 1.73, z0, zEnd), from: V3(x, 1.73, 1.5), to: V3(x, 1.45, 1.5),
                 [st(0, dark.opacity(0.2)), st(1, dark.opacity(0))])
        // 의자 밑 부드러운 그늘
        pen.ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 7))
            pen.on(layer).fill(fy(0, s * 1.14, s * 0.92, z0, zEnd), color: Color(hex: "#141416").opacity(0.26))
        }
    }

    /// 의자 · 칸막이 · 기둥을 먼 것부터 그린다
    private static func furniture(_ pen: Pen, s: Double, tint: RGB) {
        let prio = RGB(hex: "#E27A2E")
        let pink = RGB(hex: "#E35D9A")
        for seg in segs.reversed() {
            let a = seg.a, b = seg.b
            if seg.kind == .door {
                pole(pen, x: s * 1.0, z: b + 0.02)
                pole(pen, x: s * 1.0, z: a - 0.02)
                continue
            }
            if seg.kind == .seat { partition(pen, s: s, z: b - 0.04) }
            let n = seg.kind == .prio ? 3 : 7
            let pad = 0.1
            let sw = (b - a - 2 * pad) / Double(n)
            let base = seg.kind == .prio ? prio : tint
            // 긴 의자 틀(쿠션 사이로 살짝 보이는 어두운 바탕)과 의자 밑 판
            let zs = max(a + pad - 0.03, z0)
            let ze = b - pad + 0.03
            if ze > zs {
                pen.fill([V3(s * 1.48, 0.445, zs), V3(s * 1.48, 0.445, ze), V3(s * 1.03, 0.432, ze), V3(s * 1.03, 0.432, zs)], base.shade(0.62))
                pen.fill([V3(s * 1.48, 0.47, zs), V3(s * 1.48, 0.47, ze), V3(s * 1.495, 0.97, ze), V3(s * 1.495, 0.97, zs)], base.shade(0.6))
                pen.fill([V3(s * 1.06, 0.34, zs), V3(s * 1.06, 0.34, ze), V3(s * 1.12, 0.03, ze), V3(s * 1.12, 0.03, zs)],
                         from: V3(s * 1.06, 0.34, zs), to: V3(s * 1.12, 0.03, zs),
                         [st(0, pen.tone(RGB(hex: "#B9BDC2"), zs)), st(0.5, pen.tone(RGB(hex: "#989CA1"), zs)), st(1, pen.tone(RGB(hex: "#6E7277"), zs))])
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                let start = a + pad + Double(i) * sw
                let end = start + sw - 0.012
                if end < z0 + 0.02 { continue }
                var c = tint
                if seg.kind == .prio {
                    c = prio
                } else if i == n - 1 && a > 3 {
                    c = pink   // 임산부 배려석
                }
                seat(pen, s: s, z0: max(start, z0), z1: end, c)
            }
            if a > z0 + 0.01 { partition(pen, s: s, z: a + 0.04) }
            if seg.kind == .seat && b - a > 3 { pole(pen, x: s * 1.02, z: (a + b) / 2) }
        }
    }

    /// 쿠션 하나: 둥근 등받이 · 통로 쪽이 밝은 앉는 면 · 둥근 앞 모서리
    private static func seat(_ pen: Pen, s: Double, z0 a: Double, z1 b: Double, _ c: RGB) {
        let top = c.mix(fog, pen.k(a))
        let back = top.shade(0.9)
        pen.fill(path: pen.rounded([V3(s * 1.465, 0.49, a), V3(s * 1.465, 0.49, b), V3(s * 1.49, 0.96, b), V3(s * 1.49, 0.96, a)], 0.035),
                 from: V3(s * 1.465, 0.49, a), to: V3(s * 1.49, 0.96, a),
                 [st(0, back.shade(0.72).color()), st(0.3, back.shade(0.98).color()), st(0.7, back.shade(1.08).color()), st(1, back.shade(0.92).color())])
        pen.fill(path: pen.rounded([V3(s * 1.47, 0.455, a), V3(s * 1.47, 0.455, b), V3(s * 1.035, 0.44, b), V3(s * 1.035, 0.44, a)], 0.03),
                 from: V3(s * 1.47, 0.455, a), to: V3(s * 1.035, 0.44, a),
                 [st(0, top.shade(0.78).color()), st(0.25, top.shade(0.98).color()), st(0.8, top.shade(1.14).color()), st(1, top.shade(1.02).color())])
        pen.fill(path: pen.rounded([V3(s * 1.035, 0.447, a), V3(s * 1.035, 0.447, b), V3(s * 1.065, 0.335, b), V3(s * 1.065, 0.335, a)], 0.012),
                 from: V3(s * 1.035, 0.447, a), to: V3(s * 1.065, 0.335, a),
                 [st(0, top.shade(1.05).color()), st(0.4, top.shade(0.82).color()), st(1, top.shade(0.58).color())])
    }

    /// 문 옆 칸막이(스테인리스 틀 + 반투명 유리)
    private static func partition(_ pen: Pen, s: Double, z: Double) {
        guard z > z0 + 0.02 else { return }
        let shape = pen.rounded(fz(z, s * hw, s * 1.0, 0.1, 1.2), 0.05)
        let glass = Color(hex: "#E2ECF0")
        pen.fill(path: shape, from: V3(s * hw, 1.2, z), to: V3(s * 1.0, 0.1, z),
                 [st(0, glass.opacity(0.62)), st(0.5, Color(hex: "#CEDCE4").opacity(0.42)), st(1, glass.opacity(0.6))])
        pen.ctx.stroke(shape, with: .color(pen.tone(RGB(hex: "#C3C8CE"), z)),
                       lineWidth: CGFloat(max(1, pen.cam.f * 0.035 / z)))
    }

    /// 세로 손잡이 기둥(가로로 빛이 맺힌 스테인리스)과 바닥에 닿은 그림자
    private static func pole(_ pen: Pen, x: Double, z: Double) {
        guard z > z0 + 0.05 else { return }
        let r = 0.018
        pen.fill(fz(z, x - r, x + r, 0, 1.92), from: V3(x - r, 1, z), to: V3(x + r, 1, z),
                 [st(0, Color(hex: "#7E858C")), st(0.35, Color(hex: "#F7F8FA")), st(0.6, Color(hex: "#B5BBC1")), st(1, Color(hex: "#6F767D"))])
        let p = pen.cam.p(V3(x, 0, z))
        let rr = max(1.5, pen.cam.f * 0.07 / z)
        let oval = CGRect(x: Double(p.x) - rr, y: Double(p.y) - rr * 0.35, width: rr * 2, height: rr * 0.7)
        pen.ctx.fill(Path(ellipseIn: oval), with: .radialGradient(
            Gradient(colors: [.black.opacity(0.28), .black.opacity(0)]), center: p, startRadius: 0, endRadius: CGFloat(rr)))
    }

    // MARK: 손잡이(흔들림)

    static func handles(_ ctx: GraphicsContext, size: CGSize, time t: Double, speed: Double) {
        let pen = makePen(ctx, size)
        let cam = pen.cam
        let strap = RGB(hex: "#54585E")
        let ring = RGB(hex: "#F5F4F0")
        let prioRing = RGB(hex: "#F0A21A")
        for s in [-1.0, 1.0] {
            let x = s * 0.98
            let y = 1.9
            pen.fill(wx(x, y - 0.016, y + 0.016, z0, zEnd - 0.3), from: V3(x, y + 0.016, 1), to: V3(x, y - 0.016, 1),
                     [st(0, Color(hex: "#F2F4F6")), st(0.5, Color(hex: "#BFC5CB")), st(1, Color(hex: "#8A9097"))])
            for seg in segs.reversed() where seg.kind != .door {
                var spots: [Double] = []
                for z in stride(from: seg.a + 0.25, to: seg.b - 0.15, by: 0.42) { spots.append(z) }
                for z in spots.reversed() where z > z0 + 0.15 {
                    // 느린 흔들림에 잔떨림을 조금 얹는다
                    let swing = sin(t * 1.9 + z * 0.9) * 0.09 + sin(t * 3.1 + z * 1.7) * 0.03
                    let theta = swing * max(speed, 0.05)
                    let length = 0.2
                    let half = 0.07
                    let mid = V3(x + sin(theta) * length * 0.5, y - length, z + sin(theta) * length)
                    pen.line(V3(x, y, z), mid, pen.tone(strap, z, 0.95), max(1, cam.f * 0.026 / z), round: true)
                    let tri = pen.rounded([mid, V3(mid.x, mid.y - 0.13, mid.z - half), V3(mid.x, mid.y - 0.13, mid.z + half)], 0.025)
                    let c = seg.kind == .prio ? prioRing : ring
                    ctx.stroke(tri, with: .color(pen.tone(c.shade(0.78), z)),
                               style: StrokeStyle(lineWidth: CGFloat(max(1.4, cam.f * 0.034 / z)), lineJoin: .round))
                    ctx.stroke(tri, with: .color(pen.tone(c, z)),
                               style: StrokeStyle(lineWidth: CGFloat(max(0.8, cam.f * 0.02 / z)), lineJoin: .round))
                }
            }
        }
    }
}

/// 객실 그림(값이 같으면 다시 그리지 않는다)
private struct TrainInteriorLayer: View, Equatable {
    let hex: String
    let size: CGSize

    var body: some View {
        Canvas { ctx, size in
            TrainArt.interior(ctx, size: size, tint: RGB(hex: hex))
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 화면 전체 열차 안: 통로에 서서 객실 끝을 바라본 모습.
/// 천장 조명 · 선반과 광고 · 손잡이 · 창 · 출입문 · 노선색 긴 의자(임산부 배려석 · 교통약자석) · 매달린 LED 안내판.
/// 창밖: 달리는 중 터널 등이 지나가고 → 감속하며 느려지다 승강장으로 바뀜. 지상 구간은 시간대에 맞는 하늘과 건물.
/// 달리는 중에만 그림 전체가 느리게 좌우로 흔들리고 손잡이가 따라 흔들린다.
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
            let board = TrainArt.boardRect(size)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let rel = t.truncatingRemainder(dividingBy: 1000)
                let speed = speedSmooth.step(to: motion.speed, at: t, rate: 0.7)
                let platform = platformSmooth.step(to: motion.platform, at: t, rate: 1.1)
                let pos = scroller.advance(to: t, speed: speed)
                let hour = KST.calendar.component(.hour, from: context.date)
                // 달릴 때만: 느린 좌우 흔들림에 잔떨림을 조금 얹고, 몸이 기울듯 아주 살짝 돈다
                let jx = (sin(rel * 1.3) * 1.5 + sin(rel * 2.9) * 0.6 + sin(rel * 19.0) * 0.25) * speed
                let jy = (sin(rel * 4.7) * 0.5 + sin(rel * 7.3) * 0.3 + sin(rel * 23.0) * 0.2) * speed
                let roll = (sin(rel * 0.9) * 0.22 + sin(rel * 2.1) * 0.08) * speed
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        TrainArt.outside(ctx, size: size, tint: RGB(hex: line.color), pos: pos, speed: speed,
                                         platform: platform, above: aboveGround, hour: hour)
                    }
                    TrainInteriorLayer(hex: line.color, size: size).equatable()
                    Canvas { ctx, size in
                        TrainArt.handles(ctx, size: size, time: rel, speed: speed)
                    }
                    ledBoard(rel: rel)
                        .frame(width: board.width, height: board.height)
                        .offset(x: board.minX, y: board.minY)
                }
                .scaleEffect(1.03)
                .rotationEffect(.degrees(roll))
                .offset(x: jx, y: jy)
            }
        }
        .background(Color(hex: "#DCDAD6"))
        .clipped()
        .accessibilityHidden(true)
    }

    /// 매달린 LED 안내판: 이번 역 ↔ 다음 역을 3초마다 번갈아, 새 글자는 아래에서 위로 밀려 올라온다
    private func ledBoard(rel: Double) -> some View {
        let showNext = next != nil && Int(rel / 3) % 2 == 1
        let ledText = showNext ? "다음 역  \(next ?? "")" : "이번 역  \(current)"
        let color = showNext ? P.amber : P.ledGreen
        return LEDPanel {
            HStack(spacing: 7) {
                LineBadge(line: line, size: 15)
                ZStack(alignment: .leading) {
                    Text(ledText)
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(color)
                        .shadow(color: color.opacity(0.6), radius: 2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .id(ledText)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                removal: .move(edge: .top).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        }
        .animation(.easeInOut(duration: 0.35), value: ledText)
    }
}
