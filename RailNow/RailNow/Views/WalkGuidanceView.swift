import CoreLocation
import MapKit
import SwiftUI

/// 걸어서 가기 안내: 다른 지도 앱으로 넘기지 않고 잇고 안에서 끝낸다.
/// 실제 걷는 길(Apple 지도 길찾기 결과)과 내 위치를 지도에 그리고, 남은 거리·시간을 계속 갱신한다.
/// 도착역 40m 안에 들어오면 도착으로 바꾼다.
struct WalkGuidanceView: View {
    let name: String
    let coordinate: CLLocationCoordinate2D

    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var router: WalkRouter
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .automatic
    @State private var following = false
    @State private var arrived = false
    @State private var startedAt = Date()

    private var destination: CLLocation { CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude) }

    /// 남은 직선 거리(m)
    private var metersLeft: Double? {
        location.location.map { $0.distance(from: destination) }
    }

    /// 남은 걷는 거리(m): 실제 길이 있으면 그 비율로, 없으면 직선의 1.25배로 어림
    private var walkMetersLeft: Double? {
        guard let straight = metersLeft else { return nil }
        if let walk = router.walk(to: name), let first = walk.points.first {
            let startStraight = CLLocation(latitude: first.latitude, longitude: first.longitude).distance(from: destination)
            if startStraight > 1 { return walk.meters * min(straight / startStraight, 1.2) }
        }
        return straight * 1.25
    }

    private var minutesLeft: Int {
        guard let m = walkMetersLeft else { return router.walk(to: name)?.minutes ?? 0 }
        return max(1, Int((m / 70).rounded(.up)))
    }

    private var distanceText: String {
        guard let m = walkMetersLeft else { return router.walk(to: name)?.distanceText ?? "" }
        return m < 1000 ? "\(Int((m / 10).rounded()) * 10)m" : String(format: "%.1fkm", m / 1000)
    }

    var body: some View {
        map
            .ignoresSafeArea()
            .overlay(alignment: .top) { topBand }
            .overlay(alignment: .bottom) { bottomBand }
            .onAppear {
                location.start()
                startedAt = Date()
                UIApplication.shared.isIdleTimerDisabled = true
                ask()
                fit(animated: false)
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .onReceive(location.$location) { _ in
                ask()
                if let m = metersLeft, m < 40, !arrived {
                    withAnimation(.easeOut(duration: 0.25)) { arrived = true }
                }
            }
            .sensoryFeedback(.success, trigger: arrived)
    }

    private func ask() {
        guard let here = location.location else { return }
        router.update(from: here, to: name, coordinate: coordinate)
    }

    // MARK: 지도

    private var map: some View {
        Map(position: $camera) {
            if let walk = router.walk(to: name), walk.points.count >= 2 {
                MapPolyline(coordinates: walk.points)
                    .stroke(Palette.surface, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: walk.points)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            } else if let here = location.location?.coordinate {
                // 길을 아직 못 받았으면 점선 직선으로 방향만
                MapPolyline(coordinates: [here, coordinate])
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 9]))
            }
            Annotation("\(name)역", coordinate: coordinate, anchor: .center) {
                Image(systemName: "flag.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Palette.night, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).stroke(Palette.surface, lineWidth: 1.5))
            }
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { MapCompass() }
    }

    /// 내 위치와 도착역이 다 보이게
    private func fit(animated: Bool) {
        var points = [coordinate]
        if let walk = router.walk(to: name) { points += walk.points }
        if let here = location.location?.coordinate { points.append(here) }
        var minLat = coordinate.latitude, maxLat = coordinate.latitude, minLon = coordinate.longitude, maxLon = coordinate.longitude
        for p in points {
            minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
        }
        let latSpan = max((maxLat - minLat) * 2.0, 0.006)
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 + latSpan * 0.05, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: max((maxLon - minLon) * 1.5, 0.006))
        )
        following = false
        if animated {
            withAnimation(.easeInOut(duration: 0.5)) { camera = .region(region) }
        } else {
            camera = .region(region)
        }
    }

    private func follow() {
        following = true
        withAnimation(.easeInOut(duration: 0.5)) {
            camera = .userLocation(followsHeading: true, fallback: camera)
        }
    }

    // MARK: 위쪽 띠

    private var topBand: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("도보 안내 닫기")
                Text("내 위치 → \(name)")
                    .font(.pre(13, .regular))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button { dismiss() } label: {
                    Text(arrived ? "완료" : "종료")
                        .font(.pre(15, .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 8)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, -10)

            HStack(spacing: 6) {
                Image(systemName: arrived ? "flag.checkered" : "figure.walk")
                    .font(.system(size: 12, weight: .medium))
                Text(arrived ? "도착" : "걸어서 이동")
                    .font(.pre(13, .semibold))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.top, 2)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(arrived ? "\(name)역에 도착했어요" : "\(name)역까지 걸어가세요")
                        .font(.pre(21, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(location.location == nil
                         ? (location.denied ? "위치 권한이 꺼져 있어요" : "위치를 찾고 있어요")
                         : (arrived ? "\(KST.hm(Date())) 도착" : "남은 거리 \(distanceText)"))
                        .font(.pre(14, .regular))
                        .foregroundStyle(.white.opacity(0.75))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                if !arrived {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(minutesLeft)")
                            .font(.num(28, .semibold))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text("분 걷기")
                            .font(.pre(12, .regular))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.night.ignoresSafeArea(edges: .top))
    }

    // MARK: 아래쪽 띠

    @ViewBuilder
    private var bottomBand: some View {
        VStack(spacing: 0) {
            if arrived {
                PrimaryButton(title: "안내 끝내기") { dismiss() }
                    .padding(16)
            } else {
                HStack(spacing: 0) {
                    stat("\(minutesLeft)", "분", "남은 시간")
                    Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 34)
                    stat(distanceText, "", "남은 거리")
                    Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 34)
                    stat(KST.hm(Date().addingTimeInterval(Double(minutesLeft) * 60)), "", "도착 예정")
                }
                .padding(.vertical, 14)
                if location.denied {
                    HStack(spacing: 6) {
                        Image(systemName: "location.slash").font(.system(size: 11, weight: .medium))
                        Text("위치 권한이 있어야 남은 거리를 알 수 있어요").font(.caption13)
                        Spacer(minLength: 4)
                        Button("설정 열기") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .font(.pre(13, .semibold))
                        .foregroundStyle(Palette.accent)
                    }
                    .foregroundStyle(Palette.star)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
                Rectangle().fill(Palette.hairline).frame(height: 0.5)
                HStack(spacing: 0) {
                    action(icon: "map", title: "전체 경로") { fit(animated: true) }
                    Rectangle().fill(Palette.hairline).frame(width: 0.5, height: 22)
                    action(icon: following ? "location.fill" : "location", title: "내 위치") { follow() }
                }
            }
        }
        .background(
            Palette.surface
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.large, topTrailingRadius: Radius.large, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 6, y: -1)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func stat(_ value: String, _ unit: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.num(24, .medium))
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                if !unit.isEmpty {
                    Text(unit).font(.pre(13, .regular)).foregroundStyle(Palette.sub)
                }
            }
            Text(label).font(.caption13).foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity)
    }

    private func action(icon: String, title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium))
                Text(title).font(.pre(14.5, .medium))
            }
            .foregroundStyle(Palette.accent)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}
