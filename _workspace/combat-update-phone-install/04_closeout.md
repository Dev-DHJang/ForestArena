# 업데이트 APK 설치 완료

2026-10-29. 연결된 Galaxy S23 Ultra(SM-S918N/Android16)에 최신 업데이트를 설치했다. 두 ADB 경로는 같은 폰이었다. 기존 앱을 삭제하지 않고 -r 교체 설치를 수행했다.

- 소스: 360c6982c39746cecb11c3b46ebad363e7836aa5
- APK: /Users/jdh/Desktop/workspace/ForestArena/build/android/ForestArena-debug.apk
- APK와 실제 설치 base.apk SHA256: 216e39d621c08e899752ec2e9809c8936560873bed44bd72a2fb61aeedd8fc78
- 패키지: com.forestarena.welllbeing, versionCode1/versionName0.0.1(표기 버전은 유지하고 최신 코드로 재빌드).
- 빌드·패키지·서명 확인과 설치 결과: PASS. 설치 Success, 실제 설치 APK 지문 일치, 최초 설치 시각 유지.
- 앱 실행·게임플레이·생명주기·LAN 실기기 검사: 미수행. 사용자가 설치만 요청한 범위를 유지했다.

세부 증거는 installation.json과02_mobile.md, 긴 로그는 기본 폴더의 build/verification/combat-update-phone-install/에 보존했다. 설치 기록은 전용 작업 폴더의 로컬 문서 커밋으로만 남기고, 추가 코드 변경·원격 PR·배포·자동 검사는 진행하지 않았다.
