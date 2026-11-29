#if DEBUG
import SwiftUI

/// 위젯 그림을 앱 안에서 실제 크기로 늘어놓는다(시뮬레이터 스크린샷 확인용).
/// -screenshotSheet widgets: 작은 것·중간 것 / widgets2: 큰 것·잠금화면
struct WidgetGallery: View {
    var second = false

    private var empty: StationBoard {
        var b = NextTrains.sample
        b.state = .empty
        b.sides = []
        return b
    }
    private var long: StationBoard {
        var b = NextTrains.sample
        b.lineID = "shinbundang"
        b.lineShort = "신분"
        b.lineName = "신분당선"
        b.colorHex = "#D4003B"
        b.station = "동대문역사문화공원"
        b.sides = [
            StationBoard.Side(toward: "양재시민의숲", trains: [StationBoard.Train(destination: "광교행", when: "12분", place: "5정거장 전", minutes: 12)]),
            StationBoard.Side(toward: "강남", trains: []),
        ]
        return b
    }

    private func tile<V: View>(_ width: CGFloat, _ height: CGFloat, _ hex: String, pad: CGFloat = 13, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(pad)
            .frame(width: width, height: height)
            .background(BoardBackground(colorHex: hex))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private var refresh: some View {
        Image(systemName: "arrow.clockwise")
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 22)
            .background(Color.primary.opacity(0.08), in: Circle())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if second {
                    tile(338, 354, "#00A84D", pad: 14) { BoardLargeView(boards: [NextTrains.sample], stale: false) { refresh } }
                    tile(338, 354, "#1A5FE0", pad: 14) {
                        BoardLargeView(boards: [NextTrains.sample, NextTrains.sample2, NextTrains.sample3], stale: false) { refresh }
                    }
                } else {
                    HStack(spacing: 14) {
                        tile(158, 158, "#00A84D") { BoardSmallView(board: NextTrains.sample, stale: false) { refresh } }
                        tile(158, 158, "#D4003B") { BoardSmallView(board: long, stale: false) { refresh } }
                    }
                    tile(338, 158, "#00A84D") { BoardMediumView(board: NextTrains.sample, stale: false) { refresh } }
                    tile(338, 158, "#00A84D") { BoardMediumView(board: NextTrains.sample.advanced(by: 2), stale: false) { refresh } }
                    HStack(spacing: 14) {
                        tile(148, 148, "#0052A4") { BoardSmallView(board: NextTrains.sample2.advanced(by: 1), stale: false) { refresh } }
                        tile(158, 158, "#00A84D") { BoardSmallView(board: NextTrains.sample, stale: true) { refresh } }
                    }
                    HStack(spacing: 14) {
                        tile(158, 158, "#00A84D") { BoardSmallView(board: empty, stale: false) { refresh } }
                        VStack(alignment: .leading, spacing: 8) {
                            BoardLockView(board: NextTrains.sample, stale: false)
                            HStack(spacing: 10) {
                                BoardCircleView(board: NextTrains.sample.advanced(by: 0), stale: false)
                                    .frame(width: 52, height: 52)
                                    .background(Color.white.opacity(0.18), in: Circle())
                                BoardCircleView(board: NextTrains.sample2, stale: false)
                                    .frame(width: 52, height: 52)
                                    .background(Color.white.opacity(0.18), in: Circle())
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(12)
                        .frame(width: 158, height: 158, alignment: .topLeading)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
            .padding(.vertical, 64)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGray5).ignoresSafeArea())
    }
}
#endif
