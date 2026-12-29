# 프리셋 전신 그림 연결

기존 캐릭터의 고정 외형과 장비는 유지한다. 이전 메뉴의 정면 정지 자세 대신 자현은 목도리를 잡은 낮은 출발 자세, 묘령은 손을 흔들며 한 발로 뛰어오르는 자세, 유란은 뒤돌아 입가에 손가락을 대는 자세로 그린다. 승인된 설정과 전투 원화를 교체하지 않는 비전투용 정적 일러스트다.

| 캐릭터 | 메뉴 리소스 | 표시 원본 |
| --- | --- | --- |
| 자현 | fa.ui.character.ja-hyun.pose | ja-hyun-pose.png |
| 묘령 | fa.ui.character.myo-ryung.pose | myo-ryung-pose.png |
| 유란 | fa.ui.character.yu-ran.pose | yu-ran-pose.png |
| 나비 | fa.ui.character.nabi.butterfly 유지 | nabi-butterfly.png 유지 |

`ForestArenaResources`의 논리 ID로 불러온다. `PremiumMenuTheme.character_art_id`를 통해 프리셋에 연결한다. 같은 그림을 사용하는 로비·준비·첫 선택·캐릭터 목록 및 상세·프로필·도감·상점도 일치시킨다. 기존 개성 원본과 `.personality` ID, 전투용 원화 참조는 남긴다. 편성 가능 조건과 저장 방식은 변경하지 않는다.
