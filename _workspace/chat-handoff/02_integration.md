# 새 채팅에서 이어갈 때

2026-12-30 통합 기준은 GitHub develop의 PR #156 직후 3928928d다. 먼저 기본 폴더와 원격의 커밋 차이를 확인한다. 개발 단계와 검사 명령은 [운영 색인](../../docs/operations/harness/operating-index.md)을 따른다.

## 이번에 합친 변경

- ee0ae55d에서 메뉴와 실기기 검사 수정까지 합친 device-shop-retest의 변경분을 공통 조상 기준으로 적용했다. 이후 추가된 네 캐릭터 전투와 Firebase 비공개 대전 코드를 유지했다.
- 숲 타이틀과 로고, 금속 버튼, 메뉴 글꼴과 라이선스, 아이콘, 나비의 금빛 나비 그림과 묘령·유란 프리셋, 나비의 표시 폭과 요요 위치 보정, 상품·도감 카드 위의 드래그와 탭 구분을 포함한다.
- 기존 Galaxy S23 Ultra에서 카드 중앙 스크롤과 탭 구매까지 재검사한 기록은 device-shop-retest에 있다. 당시 빌드는 Firebase 통합 전이다. 새 빌드에서 상점 카드 스크롤·탭 구매, 전투 진입, 나비 좌우 요요 표시, Firebase 비공개 방 입장·복귀를 다시 확인한다.
- 공통 모듈은 AGENTS.md의 안내를 따른다. 이번 작업에서 외부 공통 모듈과 운영 Firebase 설정은 변경하지 않았다.

## 보존 범위

- 로컬 .forest-local/worktrees/metallic-ui/ForestArena/_workspace/roster-motion-continuity/index.html에서 나비 9종과 자현 3종의 보정안을 비교할 수 있다. 동작별 사용자 승인 후 r02/registration-plan.json의 해시와 최신 기준의 일치 여부를 다시 검토한다. 이번 병합은 후보의 승인을 뜻하지 않는다.
- 예전 Phase 3~5, Penpot 설계와 메뉴 개발 브랜치는 이후의 제품 기준과 경로가 달라 현재 코드 위에 다시 적용하지 않았다. AI·실험장·Firebase 분기에는 같은 파일이 현재 버전 또는 이전 이력에 있다. 단말 설치와 대기 동작 재확인 기록은 각각 c5010d53과 96fd868c에 남아 있다.
- 이전 기기 사진·중간 프레임·개인 첨부·SSD 관리 기록은 로컬 보존 대상이다. 기본 폴더 및 변경이 있던 작업 폴더 여섯 곳의 수정·추가 파일 3,765개를 .forest-local/handoff-backup-1230/originals.tar에 보관하고 sha256.txt와 대조했다. 이 사본은 같은 디스크에 있다.
