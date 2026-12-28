# 대전 개선 통합 결과

[PR #147](https://github.com/Dev-DHJang/ForestArena/pull/147)을 2026년 12월 29일에 `develop`에 병합했다. [요청](00_request.md), [전투 기준](01_contract.md), [독립 검토와 재검사](03_qa_r01.md)에 통합 범위와 확인 결과를 남겼다.

## 통합 범위

- 전용 작업 폴더의 `codex/combat-impact-integration`에서 기존 PR의 `11b0f643`과 전투 개선 `3aae85c7`을 `develop`의 `6d17c9cb` 기준으로 통합했다. 양쪽의 기존 커밋을 보존하고 PR 브랜치 `codex/combat-motion-naturalness`를 이력 변경 없이 갱신했다.
- 겹친 15개 파일과 이후 추가된 전투 실험장 효과 파일을 조정했다. 기존 자현 목도리, 손 위치, 짧은 연계 입력, 특수기와 신기 게이지, LAN 6, 56명 실험장을 유지했다. [대전 판정과 나비 돌진](../../docs/gameplay/two-fighter-combat-v2.md) 및 [지름 24픽셀 요요와 당기기](../../docs/gameplay/pebble-yoyo.md)를 함께 적용했다. 캐릭터 그림과 공식 모션은 기존 승인본을 쓴다.
- 전체 검증 커밋은 `df9df21bf3ab99333baa6650de58f2c04a0bbfe5`이다. 병합 커밋은 [0f7676967d647a2c7d1bb66057b8e2a972f641ea](https://github.com/Dev-DHJang/ForestArena/commit/0f7676967d647a2c7d1bb66057b8e2a972f641ea)이다. 두 커밋의 파일 트리 `c3485fd5a84e5f5ab69d97ba03953ca373cb016d`가 일치하며 원본 두 커밋이 모두 병합 이력에 있다.

## 검증과 복구

- 자동 검사 100개가 모두 통과했다. 연계·회복 세부 검사 5,711개, 네트워크 표시 360개, 실험장 56명·170개 구성·1,072개 입력, AI 장기 대전, LAN 재접속과 리소스 571개 검사를 포함한다. 종료 시 리소스 진단이 기록된 12개 검사는 다음 정리 때 참고한다.
- 전용 작업 폴더에 `build/verification/20261228-200354-9774d98c/result.json`과 `build/impact-integration/ForestArena-PR147.mp4`를 보관했다. 데스크톱 Godot에서 정상 속도와 절반 속도로 확인했다. Android 실기기 검사와 설치는 하지 않았다.
- 통합 직전 기준은 `6d17c9cbe2800c09425af3d585aca5065be90801`이다. 통합 전체를 취소해야 할 때는 최신 develop의 복구 브랜치에서 `git revert -m 1 0f7676967d647a2c7d1bb66057b8e2a972f641ea`로 게임과 LAN 서버 변경을 함께 되돌리고 전체 검사를 실행한다. LAN 5와 6을 혼용하지 않는다.
