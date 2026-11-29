#if DEBUG
import SwiftUI

/// 위젯 그림을 앱 안에서 실제 크기로 늘어놓는다(시뮬레이터 스크린샷 확인용).
struct WidgetGallery: View {
    private var stale: StationBoard { NextTrains.sample }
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
            StationBoard.Side(toward: "양재시민의숲", trains: [StationBoard.Train(destination: "광교행", when: "12분", place: "5정거장 전")]),
            StationBoard.Side(toward: "강남", trains: []),
        ]
        return b
    }

    private func tile<V: View>(_ width: CGFloat, _ height: CGFloat, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(16)
            .frame(width: width, height: height)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private var refresh: some View {
        Image(systemName: "arrow.clockwise")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
            .background(.quaternary, in: Circle())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 16) {
                    tile(158, 158) { BoardSmallView(board: NextTrains.sample, stale: false) { refresh } }
                    tile(158, 158) { BoardSmallView(board: long, stale: false) { refresh } }
                }
                tile(338, 158) { BoardMediumView(board: NextTrains.sample, stale: false) { refresh } }
                tile(338, 158) { BoardMediumView(board: long, stale: true) { refresh } }
                HStack(spacing: 16) {
                    tile(158, 158) { BoardSmallView(board: stale, stale: true) { refresh } }
                    tile(158, 158) { BoardSmallView(board: empty, stale: false) { refresh } }
                }
                VStack(alignment: .leading, spacing: 10) {
                    BoardLockView(board: NextTrains.sample, stale: false)
                        .frame(width: 160, height: 66)
                    Text(NextTrains.sample.inlineText).font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(16)
                .frame(width: 338, alignment: .leading)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(.vertical, 70)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGray5).ignoresSafeArea())
    }
}
#endif
