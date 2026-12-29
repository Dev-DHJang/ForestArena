# Android 패키지

다음 두 명령으로 새 그림이 포함된 별도 APK를 내보내고 검사했다. 이전 설치 파일은 보존했다.

```sh
FOREST_ARENA_APK_PATH=build/android/ForestArena-preset-poses-debug.apk ./scripts/export-debug-android.sh
python3 _workspace/roster-preset-poses/check_assets.py build/android/ForestArena-preset-poses-debug.apk
```

패키지 계약, 브랜딩, 리소스 목록, 세 캐릭터의 표시 영역 리소스와 원본 텍스처의 Android 경로, 기존 나비의 텍스처, 파일 무결성 검사에 통과했다. 검토 자료는 포함되지 않았다. 실기기에 설치하거나 기기 테스트를 재개하지 않았다.
