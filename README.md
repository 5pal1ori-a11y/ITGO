# ITGO 잇고

지하철 실시간 위치, 노선도, 경로 찾기, 탑승 안내를 제공하는 iOS 앱입니다.

- 앱 코드와 자세한 설명: [`RailNow/`](RailNow/README.md) (폴더와 Xcode 타깃 이름은 처음 이름인 RailNow를 그대로 씁니다)
- 번들 ID: `com.metro.itgo` (위젯 `com.metro.itgo.widget`)
- 배포: `RailNow/RELEASE` 파일을 고쳐 main에 푸시하면 TestFlight에 올라갑니다
- 서명: `ci/apple_signing.py`가 배포 때마다 임시 인증서와 프로파일을 만들고 지웁니다

## 필요한 GitHub Secrets

| 이름 | 용도 |
|---|---|
| `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_PRIVATE_KEY` | TestFlight 업로드와 서명 |
| `SEOUL_SUBWAY_API_KEY` | 지하철 실시간 위치 (서울 열린데이터광장) |
| `DATA_GO_KR_KEY` | 기차 시간표 (공공데이터포털, 선택) |

## 자료 라이선스

`RailNow/RailNow/Resources/subway.json`은 OpenStreetMap 자료(© OpenStreetMap contributors, ODbL 1.0)에서 만든 것입니다.
앱을 배포하면 이 가공 자료도 요청하는 사람에게 같은 조건(ODbL)으로 제공해야 합니다. 만드는 방법은 `RailNow/scripts/build_subway.py`에 있습니다.
