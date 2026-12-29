# 메뉴용 전신 일러스트 연결

Phase 6 오프라인의 프리셋, 로비, 캐릭터 선택과 열람 화면에서 같은 전신 그림을 사용한다. 승인된 개성 콘셉트 3장을 메뉴에 연결한다. 기존 승인 기록은 추가 콘셉트에 대한 것으로, 메뉴 연결 근거는 이번 사용자 요청이다. 나비의 최근 채택본을 유지한다. 프리셋의 430×372 영역 안에서 비율을 보존하고 전신이 보이도록 한다.

| 캐릭터 | 논리 ID | 원본 |
|---|---|---|
| 자현 | `fa.ui.character.ja-hyun.personality` | `ja-hyun-concept-personality-v01` |
| 묘령 | `fa.ui.character.myo-ryung.personality` | `myo-ryung-concept-personality-v01` |
| 유란 | `fa.ui.character.yu-ran.personality` | `yu-ran-concept-personality-v01` |
| 나비 | `fa.ui.character.nabi.butterfly` | 사용자 채택 메뉴 PNG 유지 |

`forest_arena/data/resource_registry.json`은 세 개의 새 AtlasTexture(원본 그림에서 보이는 영역을 지정하는 Godot 리소스)를 등록한다. 공통 고화질로 읽는다. `PremiumMenuTheme.character_art_id`에서 선택하고 `ForestArenaResources.load_texture`로 표시한다. `premium_menu_view.gd`의 프리셋 편성, 목록, 세부 정보, 도감, 상점, 프로필과 `menu09_match_view.gd`의 로비와 준비 화면, `local_ai_app.gd`의 최초 선택에서 공유한다. 전투용 목도리는 종전 자현 메뉴 원본 ID를 계속 사용한다.

현재 편성 가능 캐릭터는 자현과 나비다. 묘령과 유란은 캐릭터 목록 및 도감에서 확인하며, 기존 저장 슬롯에서 읽을 수 있다. 이 작업으로 선택 가능 캐릭터를 변경하지 않는다.
