# 빌드와 설치

최신 develop360c6982에서 Android Debug APK를 내보냈다. APK 계약·네이티브 아이콘·포함된 시작 설정 검사가 통과했고 이전 설치용 APK와 서명이 같았다. 이전 기본 APK와 메타데이터는 build/android/archive/20261029-before-combat-update-a26385bf/에 보존했다.

무선 연결은 빌드 뒤 ADB 서버가 재연결되면서 한 번 갱신했다. 같은 실제 폰인지 다시 확인한 뒤 `adb -s <연결된 기기> install -r build/android/ForestArena-debug.apk`로 교체 설치해 Success를 확인했다. 기기 식별값·IP·포트·디버그 키는 기록하지 않았다.

설치한 base.apk의 SHA256은 빌드 APK와 정확히 같고 최초 설치 시각도 유지됐다. 앱 실행, 터치, HOME 복귀, 게임플레이와 LAN 실기기 검사는 요청대로 수행하지 않았다. 기존 저장 파일 내용은 열지 않았으며 별도 데이터 검증 통과로 기록하지 않는다.
