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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BrandHeader {
                    HStack(alignment: .center, spacing: 12) {
                        Image("LogoMark")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 34)
                            .foregroundStyle(Palette.brandEnd)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("설정")
                                .font(.pre(28, .bold))
                                .foregroundStyle(.white)
                            Text("잇고 \(version)")
                                .font(.pre(13, .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Spacer()
                        if !inTab {
                            CircleButton(icon: "xmark", tint: .white, fill: .white.opacity(0.12), label: "닫기") { dismiss() }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 22)
                }
                .padding(.horizontal, -20)

                group("데이터") {
                    statusRow(
                        icon: "tram.fill", title: "지하철 실시간 위치",
                        detail: routeText(settings.subwayRoute, source: "서울 열린데이터광장"), connected: settings.subwayLive
                    )
                    divider
                    statusRow(
                        icon: "train.side.front.car", title: "기차 시간표",
                        detail: routeText(settings.railRoute, source: "국토교통부 열차정보"), connected: settings.railLive
                    )
                }

                group("내 인증키 (선택)") {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("비워 두면 잇고 서버를 써요")
                            .font(.pre(13.5))
                            .foregroundStyle(Palette.sub)
                        keyField(title: "서울 열린데이터광장", hint: "지하철 실시간 열차 위치정보 인증키", text: $seoulDraft, link: "https://data.seoul.go.kr")
                        keyField(title: "공공데이터포털", hint: "국토교통부 열차정보 일반 인증키", text: $railDraft, link: "https://www.data.go.kr")
                        PrimaryButton(title: saved ? "저장했어요" : "저장하고 다시 연결", icon: saved ? "checkmark" : nil) {
                            focused = false
                            settings.seoulKey = seoulDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.railKey = railDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            saved = true
                            Task { await store.loadRail(force: true) }
                        }
                    }
                    .padding(.vertical, 6)
                }

                group("안내") {
                    VStack(alignment: .leading, spacing: 14) {
                        note("지하철 위치는 서울시 실시간 정보예요. 일부 노선은 미리보기예요.")
                        note("기차 위치는 시간표로 계산한 예상값이에요.")
                        note("위치는 기기 안에서만 쓰고 저장하거나 보내지 않아요.")
                        note("운영기관과 관계없는 비공식 앱이에요.")
                                            }
                    .padding(.vertical, 6)
                }

                group("출처") {
                    VStack(alignment: .leading, spacing: 12) {
                        note("지하철 실시간 열차 위치: 서울특별시, 서울 열린데이터광장")
                        note("열차 시간표: 국토교통부 TAGO 열차정보, 공공데이터포털")
                        note(store.catalog.attribution.isEmpty ? "역·노선 자료 © OpenStreetMap contributors (ODbL 1.0)" : store.catalog.attribution)
                        note("글꼴: Pretendard (SIL Open Font License 1.1)")
                    }
                    .padding(.vertical, 6)
                }

                HStack(spacing: 6) {
                    Image("LogoMark")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 12)
                    Text("잇고 \(version)")
                }
                .font(.pre(13, .semibold))
                .foregroundStyle(Palette.faint)
                .frame(maxWidth: .infinity)
                .padding(.top, 30)
                .padding(.bottom, 40)
            }
            .padding(.horizontal, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(
            // 맨 위로 당겼을 때 상태 표시줄 뒤도 남색으로 이어지게
            VStack(spacing: 0) {
                Palette.navyRaised.frame(height: 240)
                Palette.background
            }
            .ignoresSafeArea()
        )
        .onAppear {
            seoulDraft = settings.seoulKey
            railDraft = settings.railKey
        }
    }

    private func routeText(_ route: AppSettings.Route, source: String) -> String {
        switch route {
        case .server: return "\(source) · 잇고 서버"
        case .key: return "\(source) · 내 인증키"
        case .none: return "미리보기"
        }
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 52)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.pre(14, .bold))
                .foregroundStyle(Palette.sub)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(22)
        }
        .padding(.top, 22)
    }

    private func statusRow(icon: String, title: String, detail: String, connected: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(connected ? Palette.accent : Palette.sub)
                .frame(width: 38, height: 38)
                .background(connected ? Palette.accentSoft : Palette.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.pre(16, .semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.pre(13))
                    .foregroundStyle(Palette.sub)
            }
            Spacer()
            Text(connected ? "받는 중" : "미리보기")
                .font(.pre(13.5, .bold))
                .foregroundStyle(connected ? Palette.live : Palette.faint)
        }
        .padding(.vertical, 10)
    }

    private func keyField(title: String, hint: String, text: Binding<String>, link: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.pre(14.5, .bold))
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
                .frame(height: 50)
                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: text.wrappedValue) { _, _ in saved = false }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.pre(14))
            .foregroundStyle(Palette.sub)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}
