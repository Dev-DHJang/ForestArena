# Android용 패키지 검사

```sh
FOREST_ARENA_APK_PATH=build/android/ForestArena-reference-poses-debug.apk ./scripts/export-debug-android.sh
python3 _workspace/preset-reference-poses/check_assets.py build/android/ForestArena-reference-poses-debug.apk
```

[별도 디버그 APK](../../build/android/ForestArena-reference-poses-debug.apk)의 패키지 규칙, 로고, 글꼴과 메뉴 자산 검사를 통과했다. [리소스 확인 스크립트](check_assets.py)로 두 그림의 원본과 표시 영역, 패키지의 리소스 목록과 실제 파일 연결, 이전 가드·나침반 파일 제외, 압축 무결성도 확인했다. 내보내기 중 Android 기기 연결 서비스 접속 거부 메시지가 있었다. 내보내기와 파일 검사는 통과했고 기기 설치와 실기기 테스트는 재개하지 않았다.
