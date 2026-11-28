# ITGO 잇고

지하철 실시간 위치, 노선도, 경로 찾기, 탑승 안내를 제공하는 iOS 앱입니다.

- 앱 코드와 자세한 설명: [`RailNow/`](RailNow/README.md) (폴더와 Xcode 타깃 이름은 처음 이름인 RailNow를 그대로 씁니다)
- 번들 ID: `com.metro.itgo` (위젯 `com.metro.itgo.widget`)
- 배포: `RailNow/RELEASE` 파일을 고쳐 main에 푸시하면 TestFlight에 올라갑니다
- 서명: `ci/apple_signing.py`가 배포 때마다 임시 인증서와 프로파일을 만들고 지웁니다

## 구조

```
앱 (iPhone)  ──>  잇고 중계 서버 (Supabase Edge Function `itgo`)  ──>  서울시 실시간 지하철 API
                                                                  └─>  국토교통부 TAGO 열차정보
```

- 인증키는 **서버에만** 있습니다. 앱에는 서버 주소만 들어갑니다.
- 서버는 같은 노선의 열차 위치를 **15초 동안 한 번만** 서울시에 묻고, 그 사이 들어온 요청에는 받아 둔 값을 나눠 줍니다. 사용자가 늘어도 원본 호출 수는 노선 수 × 분당 4회를 넘지 않습니다.
- 기차 시간표는 6시간, 역 목록은 7일 동안 캐시합니다.
- 서버는 공개 데이터만 중계하고, 위치나 개인정보를 받지도 저장하지도 않습니다.
- 서버 코드: `supabase/functions/itgo/index.ts`, 배포: `.github/workflows/deploy-server.yml`

## 필요한 GitHub Secrets

| 이름 | 용도 |
|---|---|
| `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_PRIVATE_KEY` | TestFlight 업로드와 서명 |
| `SUPABASE_ACCESS_TOKEN` | 중계 서버 배포 (supabase.com → Account → Access Tokens) |
| `SUPABASE_PROJECT_REF` | 중계 서버 주소이자 배포 대상 (프로젝트 설정의 Reference ID) |
| `SEOUL_SUBWAY_API_KEY` | 서버에 넣는 지하철 실시간 인증키 (서울 열린데이터광장) |
| `DATA_GO_KR_KEY` | 서버에 넣는 기차 시간표 인증키 (공공데이터포털, 선택) |

`SUPABASE_PROJECT_REF`가 있으면 TestFlight 빌드에는 인증키를 넣지 않고 서버만 씁니다.

## 자료 라이선스

`RailNow/RailNow/Resources/subway.json`은 OpenStreetMap 자료(© OpenStreetMap contributors, ODbL 1.0)에서 만든 것입니다.
앱을 배포하면 이 가공 자료도 요청하는 사람에게 같은 조건(ODbL)으로 제공해야 합니다. 만드는 방법은 `RailNow/scripts/build_subway.py`에 있습니다.
