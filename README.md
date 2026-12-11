# FlipCall17 0.1.10

iOS 17.0 / Dopamine RootHide용 독립 수신 전화 무음 트윅입니다. 기존 CallSilent 코드나 DRM을 사용하지 않습니다.

## 기능
- 기기 뒤집기 및 수신 화면 하단 터치로 무음
- 한국어 설정 메뉴와 기능별 ON/OFF
- 두 번째 동작으로 전화 거절 (기본 OFF, 실기기 검증 필요)
- v0.1.10: 진단 로그 및 설정 스위치 제거. 기존 로그 파일은 자동 삭제하지 않습니다.

v0.1.9의 하단 터치 무음은 사용자 실기기에서 확인되었습니다. v0.1.10은 동일한 통화 제어 로직을 유지합니다. 다른 iOS 버전 및 기종은 검증되지 않았습니다.

## 빌드
RootHide Theos, iOS SDK, ldid, dpkg-deb 필요.
```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```
공식 환경: https://github.com/RootHide/Developer

설정 도메인: com.local.flipcall17 (Enabled, Flip, Tap 기본 YES, Decline 기본 NO).
기존 CallSilent 제거 후 설치하고 문제가 발생하면 트윅을 비활성화하거나 제거한 뒤 리스프링하세요.
