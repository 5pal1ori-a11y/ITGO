import SwiftUI

struct SettingsView: View {
    /// 탭으로 띄우면 닫기 버튼을 없앤다
    var inTab = false
    @EnvironmentObject private var store: TrainStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var seoulDraft = ""
    @State private var railDraft = ""
    @State private var saved = false
    @FocusState private var focused: Bool

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private var allLive: Bool { settings.subwayLive && settings.railLive }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    Text("설정")
                        .font(.titleL)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    if !inTab {
                        CircleButton(icon: "xmark", tint: Palette.sub, fill: Palette.raised, label: "닫기") { dismiss() }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 4)

                group("데이터 연결 상태") {
                    HStack(spacing: 12) {
                        IconTile(icon: allLive ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                                 tint: allLive ? Palette.live : Palette.star)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(allLive ? "모두 연결됐어요" : "일부는 미리보기예요")
                                .font(.rowTitle)
                                .foregroundStyle(Palette.ink)
                            Text("지하철 \(settings.subwayLive ? "실시간" : "미리보기") · 기차 \(settings.railLive ? "시간표" : "미리보기")")
                                .font(.caption13)
                                .foregroundStyle(Palette.sub)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 62)
                }

                group("지하철 실시간 데이터") {
                    statusRow(icon: "tram.fill", title: "열차 위치", connected: settings.subwayLive, onText: "받는 중")
                    RowDivider()
                    valueRow("연결 방식", routeText(settings.subwayRoute))
                    RowDivider()
                    valueRow("제공", "서울 열린데이터광장")
                    RowDivider()
                    valueRow("새로 받는 간격", "20초")
                }

                group("기차 시간표 데이터") {
                    statusRow(icon: "train.side.front.car", title: "오늘 시간표", connected: settings.railLive, onText: "받았어요")
                    RowDivider()
                    valueRow("연결 방식", routeText(settings.railRoute))
                    RowDivider()
                    valueRow("제공", "국토교통부 열차정보")
                    RowDivider()
                    valueRow("열차 위치", "시간표로 계산한 예상값")
                }

                group("API 인증 및 연결 설정") {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("비워 두면 잇고 서버로 받아요. 내 인증키를 넣으면 기기에서 바로 받아요.")
                            .font(.caption13)
                            .foregroundStyle(Palette.sub)
                            .fixedSize(horizontal: false, vertical: true)
                        keyField(title: "서울 열린데이터광장", hint: "지하철 실시간 열차 위치정보 인증키", text: $seoulDraft, link: "https://data.seoul.go.kr")
                        keyField(title: "공공데이터포털", hint: "국토교통부 열차정보 일반 인증키", text: $railDraft, link: "https://www.data.go.kr")
                        PrimaryButton(title: saved ? "저장했어요" : "저장하고 다시 연결", icon: saved ? "checkmark" : "arrow.clockwise") {
                            focused = false
                            settings.seoulKey = seoulDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.railKey = railDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            saved = true
                            Task { await store.loadRail(force: true) }
                        }
                    }
                    .padding(16)
                }

                group("앱 정보") {
                    valueRow("버전", version)
                    RowDivider()
                    valueRow("위치 정보", "기기 안에서만 써요")
                }

                group("이용 안내") {
                    VStack(alignment: .leading, spacing: 10) {
                        note("지하철 위치는 서울시 실시간 정보예요. 일부 노선은 미리보기예요.")
                        note("기차 위치와 경로 시간·요금은 예상값이에요. 지연은 반영되지 않아요.")
                        note("위치는 저장하거나 잇고 서버로 보내지 않아요.")
                        note("운영기관과 관계없는 비공식 앱이에요.")
                    }
                    .padding(16)
                }

                group("오픈소스 및 라이선스") {
                    valueRow("역·노선 자료", "OpenStreetMap (ODbL 1.0)")
                    RowDivider()
                    valueRow("지하철 실시간 위치", "서울특별시")
                    RowDivider()
                    valueRow("열차 시간표", "국토교통부 TAGO")
                    RowDivider()
                    valueRow("빠른하차", "국가철도공단")
                    RowDivider()
                    valueRow("글꼴", "Pretendard (OFL 1.1)")
                    if !store.catalog.attribution.isEmpty {
                        RowDivider()
                        note(store.catalog.attribution)
                            .padding(16)
                    }
                }

                HStack(spacing: 6) {
                    Image("LogoMark")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 12)
                    Text("잇고 \(version)")
                }
                .font(.caption13)
                .foregroundStyle(Palette.faint)
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
                .padding(.bottom, 28)
            }
            .padding(.horizontal, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background.ignoresSafeArea())
        .onAppear {
            seoulDraft = settings.seoulKey
            railDraft = settings.railKey
        }
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.body15)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(.body15)
                .foregroundStyle(Palette.sub)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
    }

    private func routeText(_ route: AppSettings.Route) -> String {
        switch route {
        case .server: return "잇고 서버"
        case .key: return "내 인증키"
        case .none: return "미리보기"
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption13)
                .foregroundStyle(Palette.sub)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .groupSurface()
        }
        .padding(.top, 22)
    }

    private func statusRow(icon: String, title: String, connected: Bool, onText: String) -> some View {
        HStack(spacing: 12) {
            IconTile(icon: icon, tint: connected ? Palette.accent : Palette.sub)
            Text(title)
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(connected ? Palette.live : Palette.faint).frame(width: 7, height: 7)
                Text(connected ? onText : "미리보기")
            }
            .font(.caption13)
            .foregroundStyle(connected ? Palette.live : Palette.sub)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
    }

    private func keyField(title: String, hint: String, text: Binding<String>, link: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.pre(14, .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if let url = URL(string: link) {
                    Link(destination: url) {
                        HStack(spacing: 2) {
                            Text("발급받기")
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold))
                        }
                        .font(.pre(13, .semibold))
                    }
                    .tint(Palette.accent)
                }
            }
            TextField(hint, text: text)
                .font(.pre(15, .medium))
                .foregroundStyle(Palette.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(Palette.background, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).stroke(Palette.hairline, lineWidth: 1))
                .onChange(of: text.wrappedValue) { _, _ in saved = false }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption13)
            .foregroundStyle(Palette.sub)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}
