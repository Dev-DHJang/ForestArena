# Android 패키지 점검

`Android Debug` 프리셋으로 별도 APK를 만들었다. 기존 빌드를 덮어쓰지 않았다.

```sh
FOREST_ARENA_APK_PATH=build/android/ForestArena-preset-art-debug.apk ./scripts/export-debug-android.sh
python3 _workspace/roster-preset-art/check_package.py
```

- APK 내보내기, 패키지 계약, 브랜딩 및 압축 파일 무결성 검사를 통과했다.
- 세 캐릭터의 메뉴 그림 ID에서 Android용 Godot 리소스까지 이어지는 경로와 각 원본의 가져오기 경로를 확인했다. 자현·묘령·유란은 기존 승인 원본을 사용하고 나비는 `nabi-butterfly.png`를 사용한다. 검토 폴더는 포함되지 않았다.
- `build/android/ForestArena-preset-art-debug.apk.metadata.json`에는 기기 미실행으로 기록했다. 패키지 확인과 데스크톱 Godot 표시 검사를 수행했다. 실기기 설치·실행·터치·성능·생명주기 검사는 재개하지 않았다.
