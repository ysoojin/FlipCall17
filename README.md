# FlipCall17 0.1.0

 iOS 17.0 / Dopamine RootHide용 독립 수신 전화 무음 트윅. 기존 CallSilent의 코드나 DRM을 사용하지 않습니다.

실험용: 실기기 및 컴파일 미검증. 뒤집기와 하단 빈 영역 탭으로 무음 요청. 거절은 기본 OFF이며 동일 프로세스에서 무음 상태 확인 후에만 허용. 배너 미지원. 설정 GUI 미구현.

## 빌드
RootHide Theos, iOS SDK, ldid, dpkg-deb 필요.
```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```
공식 환경: https://github.com/RootHide/Developer

설정 도메인 `com.local.flipcall17`: Enabled, Flip, Tap 기본 YES, Decline 기본 NO. 기존 CallSilent 제거 후 테스트하세요. 문제가 발생하면 트윅 비활성화 및 제거 후 리스프링하세요. 중요한 전화가 없는 상태에서 테스트하세요. 비공개 API의 iOS 17 호환성 및 실제 벨소리 정지는 미확인입니다.
