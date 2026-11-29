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

    /// 가장 최근에 지하철 위치를 받은 시각
    private var subwayUpdatedText: String {
        guard let last = store.subwayUpdated.values.max() else { return "" }
        return " · \(KST.hm(last)) 갱신"
    }

    /// 연결 상태 아래 안내: 오류가 있으면 이유, 미리보기면 그 뜻
    private var dataFooter: String? {
        let failures = store.subwaySource.values.compactMap { source -> String? in
            if case .failed(let message) = source { return message }
            return nil
        }
        if let message = failures.first {
            return "지하철 정보를 받지 못했어요: \(message). 미리보기로 대신 보여 줘요."
        }
        if case .failed(let message) = store.railSource {
            return "기차 시간표를 받지 못했어요: \(message)"
        }
        return allLive ? "지하철 위치는 20초마다, 기차 시간표는 하루 한 번 새로 받아요." : "미리보기는 운행 간격으로 만든 예시라 실제 위치와 달라요."
    }
    private var usingKeys: Bool { !settings.seoulKey.isEmpty || !settings.railKey.isEmpty }
    @State private var showKeys = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 10) {
                    Text("설정")
                        .font(.pre(30, .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text("버전 \(version)")
                        .font(.caption13)
                        .foregroundStyle(Palette.sub)
                    if !inTab {
                        CircleButton(icon: "xmark", tint: Palette.sub, fill: Palette.raised, label: "닫기") { dismiss() }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, 10)

                group("데이터 연결", footer: dataFooter) {
                    statusRow(icon: "", title: "지하철 실시간 위치",
                              detail: connectionText(settings.subwayRoute, provider: "서울 열린데이터광장") + subwayUpdatedText,
                              connected: settings.subwayLive, onText: "실시간")
                    RowDivider(inset: 16)
                    statusRow(icon: "", title: "기차 시간표",
                              detail: connectionText(settings.railRoute, provider: "국토교통부 열차정보"),
                              connected: settings.railLive, onText: "연결됨")
                }

                group("인증키", footer: "평소에는 비워 두세요. 잇고 서버가 대신 받아 와요. 서버가 바쁘거나 오류가 날 때 내 인증키를 넣으면 기기에서 바로 받아요.") {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showKeys.toggle() }
                    } label: {
                        HStack(spacing: 12) {
                            Text("내 인증키 쓰기")
                                .font(.rowTitle)
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            Text(usingKeys ? "사용 중" : "사용 안 함")
                                .font(.body15)
                                .foregroundStyle(Palette.sub)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.faint)
                                .rotationEffect(.degrees(showKeys ? 180 : 0))
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle())

                    if showKeys {
                        RowDivider(inset: 16)
                        VStack(alignment: .leading, spacing: 14) {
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
                        .transition(.opacity)
                    }
                }

                group("이용 안내") {
                    VStack(alignment: .leading, spacing: 6) {
                        note("기차 위치와 경로의 시간·요금은 예상값이에요.")
                        note("위치는 잇고 서버로 보내지 않아요.")
                        note("운영기관과 관계없는 비공식 앱이에요.")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }

                group("개인정보") {
                    Link(destination: URL(string: "https://5pal1ori-a11y.github.io/ITGO/privacy.html")!) {
                        HStack {
                            Text("개인정보처리방침")
                                .font(.body15)
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Palette.faint)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle())
                }

                group("위젯 · 애플워치") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("홈 화면 위젯").font(.body15).foregroundStyle(Palette.ink)
                        note("홈 화면 빈 곳을 길게 누르고 편집 > 위젯 추가에서 잇고를 골라요. 추가한 위젯을 길게 눌러 역을 바꿀 수 있어요.")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    RowDivider(inset: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("잠금화면 위젯").font(.body15).foregroundStyle(Palette.ink)
                        note("잠금화면을 길게 누르고 사용자화 > 위젯 추가에서 잇고를 골라요.")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    RowDivider(inset: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("애플워치").font(.body15).foregroundStyle(Palette.ink)
                        note("아이폰의 Watch 앱 > 사용 가능한 앱에서 잇고를 설치해요. 별표한 역과 가까운 역의 다음 열차, 진행 중인 안내를 손목에서 볼 수 있어요.")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }

                group("데이터 출처 및 라이선스") {
                    valueRow("지하철 실시간 위치", "서울특별시")
                    RowDivider(inset: 16)
                    valueRow("열차 시간표", "국토교통부 TAGO")
                    RowDivider(inset: 16)
                    valueRow("빠른하차", "국가철도공단")
                    RowDivider(inset: 16)
                    valueRow("역·노선 자료", "OpenStreetMap (ODbL)")
                    RowDivider(inset: 16)
                    valueRow("글꼴", "Pretendard (OFL 1.1)")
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
        .background(Palette.grouped.ignoresSafeArea())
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
        .frame(minHeight: 46)
    }

    /// 제공처와 받는 경로. 상태(실시간/미리보기)는 오른쪽에만 쓴다.
    private func connectionText(_ route: AppSettings.Route, provider: String) -> String {
        switch route {
        case .server: return "\(provider) · 잇고 서버 경유"
        case .key: return "\(provider) · 내 인증키"
        case .none: return provider
        }
    }

    private func routeText(_ route: AppSettings.Route) -> String {
        switch route {
        case .server: return "잇고 서버"
        case .key: return "내 인증키"
        case .none: return "미리보기"
        }
    }

    private func group<Content: View>(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.section)
                .foregroundStyle(Palette.sub)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .groupSurface()
            if let footer {
                Text(footer)
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }
        }
        .padding(.top, 28)
    }

    private func statusRow(icon: String, title: String, detail: String, connected: Bool, onText: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.caption13)
                    .foregroundStyle(Palette.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                Circle().fill(connected ? Palette.live : Palette.faint).frame(width: 6, height: 6)
                Text(connected ? onText : "미리보기")
            }
            .font(.body15)
            .foregroundStyle(Palette.sub)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(minHeight: 56)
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
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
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
