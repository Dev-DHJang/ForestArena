# 04. 기술 아키텍처

이 문서는 코드의 책임을 나누는 기준이다. 대문자 `Resource`는 일반 파일이 아니라 Godot의 데이터 객체를 뜻한다. 나머지 고유 이름은 [용어 가이드](../GLOSSARY.md#godot와-데이터-용어)에서 한 줄 설명을 확인할 수 있다.

## 기본 원칙

- Godot 4.x와 typed GDScript를 사용한다.
- 설정값은 Godot `Resource`에 저장하고, 실제 동작은 역할이 작은 컨트롤러 코드로 나눈다.
- 화면에 보이는 이름 대신 `StringName` 형식의 고유 ID를 저장용 식별자로 사용한다.
- 시작 상태와 입력, 고정 계산 단위(tick)가 같으면 전투 결과도 항상 같아야 한다.
- 원본 `Resource`는 경기 중 바꾸지 않는다. 캐릭터·직업·장신구를 복사해 한 판용 전투 데이터로 합친다.

## 데이터 계약

| Resource | 최소 책임 |
| --- | --- |
| CharacterData | ID, 기본 능력치·기술·패시브·태그·직업 트리와 시각 참조 |
| CharacterStats | 생존, 무게, 이동, 점프, 중력과 대시 값 |
| AttackData | 실제 결과를 정하는 준비·적중·회복 시간, 피해, 밀어내기, 공격 영역과 다시 맞힐 수 있는 조건 |
| MoveSetData | 기술 목록, 의미 입력·방향·지상/공중 조건, 연계 분기와 시각 상태 ID 참조 |
| JobData | 부모·단계, 능력치·기술·패시브·태그와 전투 규칙 변경 |
| AccessoryData | 기본 변경, 기술 패치, 조건 효과와 태그 시너지 |
| StageData | 경기장 ID, 버전이 있는 표면 목록, 최대 8개의 시작·복귀 위치, 링아웃 영역과 배경·지형 논리 ID |

캐릭터 데이터의 최종 원본은 `assets/character/<character-id>/character.tres`의 `CharacterData`다. 이 파일에는 콘셉트 이미지, 설정, 역할, 분류 태그, 기술, 항상 적용되는 효과, 직업 확장 자리와 기본 능력치가 들어간다. PNG와 애니메이션은 별도 파일로 두고 `CharacterData`가 가리킨다. 보이는 이미지가 공격 적중 시간이나 승패를 정하지는 않는다.

`docs/contracts/character-appearance-v01.json`은 승인된 캐릭터의 외형과 작은 화면에서 구분하는 방법을 정하는 최종 원본이다. `character_id`와 `concept_asset_id`로 `CharacterData` 및 자산 목록(manifest)의 승인 콘셉트를 연결한다. 이 때문에 Godot 데이터나 자산 목록의 파일 형식을 늘리지는 않는다. 외형 정보는 그림과 애니메이션을 만드는 코드만 읽으며 전투 데이터에는 복사하지 않는다.

게임은 `CharacterData → 가장 오래된 부모 직업 → 현재 직업 → AccessoryData` 순서로 값을 합쳐 한 판용 복사본인 `RuntimeCombatProfile`을 만든다. 어떤 값이 겹칠 때 무엇을 우선할지와 잘못된 데이터 처리 방식은 Phase 2 데이터 규칙에 정해져 있다. 부모 누락과 상속 순환은 조합 실패이며 구버전이나 임의 기본값으로 바꾸지 않는다.

능력치의 `ADD`, `MULTIPLY`, `OVERRIDE`도 위 데이터 층 순서대로 실행한다. 같은 층이
같은 능력치를 두 번 쓰거나, 기술 ID·연계·취소 정의가 완전히 중복되어 결과가 모호하면
조합을 거부한다. 조건 효과의 태그는 승인된 공격 태그만 사용한다.

`docs/contracts/attack-system-v01.json`은 구현 전 공격 설계를 프로그램으로 검사할 수 있게 적은 원본이다. 게임이 이 JSON을 직접 읽지는 않는다. 실제 게임 데이터는 버전이 있는 `MoveSetData`와 `AttackData`로 나뉜다. 공통 전투 명령인 `CombatIntent`는 행동 ID, 4방향, 버튼의 누름·유지·해제와 지상·공중 여부를 담는다. 다음 입력을 미리 받는 규칙, 동작을 바꿀 수 있는 시간, 피해와 공격 영역은 실제 전투 데이터와 코드가 정하며 이 설계 JSON이나 화면 연결 코드(`VisualAdapter`)가 정하지 않는다.

## 실행 중 2D 구성과 책임

- 파이터 루트 후보는 CharacterBody2D다.
- 맞을 수 있는 영역(Hurtbox)과 공격 영역(Hitbox)은 `Area2D`와 `CollisionShape2D`로 만들고 캐릭터 이미지와 분리한다.
- `StageController`는 `StageData`의 표면을 StaticBody2D와 CollisionShape2D로 만들며, `MatchController`는 같은 데이터의 사각 영역으로 링아웃을 판정한다.
- `Camera2D`와 HUD는 전투 코드가 계산한 결과를 읽어 보여 줄 뿐 결과를 계산하지 않는다.
- `AnimatedSprite2D`와 `SpriteFrames`는 움직임을 보여 줄 뿐 공격이 맞는 시간을 정하지 않는다.

## 책임 분리

| 구성 요소 | 책임 |
| --- | --- |
| CombatCommandSource | 터치·AI·디버그 입력을 같은 의미 명령으로 변환 |
| MovementController | X/Y 이동, 점프, 중력과 대시 |
| FighterStateMachine | 전이, 행동 잠금과 취소 |
| AttackController | `AttackData` 단계 진행과 실제 공격 영역 제어 |
| ComboController | 1개 입력 예약, 연계 분기·종료, 공중 행동 한도와 기술별 취소 조건 |
| HitResolver | 적중 중복·자가 타격 방지와 결과 전달 |
| CombatMath | 피해·경직·넉백 공식의 단일 위치 |
| LoadoutBuilder | 소스 비변경 런타임 프로필 생성 |
| VisualAdapter | 의미 상태·이벤트를 애니메이션과 VFX로 표현 |

## 비공개 클라우드 시험

ADR-041의 [Firebase 1대1 시험](firebase-duel.md)은 별도 API와 저장 환경을 사용한다. LAN6의 최신 판정과 화면을 공유하며 사설망 접속과 인터넷 인증은 분리한다. 아래 로컬 서버 범위는 그대로 둔다.

## 로컬 온라인 개발 경계

ADR-008·026의 로컬 2인 기반에서는 Godot headless 서버가 60Hz 전투 결과를 정한다. 클라이언트는 `CombatIntent`에 대응하는 의미 입력만 보내고 20Hz snapshot을 표시한다. TypeScript API는 게스트 인증·2인 매칭·ticket·결과 저장을 맡고 게임 서버는 PostgreSQL에 직접 연결하지 않는다. 클라우드, 8인전, 정식 계정과 운영 배포는 Phase 7 정식 범위에 남긴다.

ADR-028의 사용자 LAN 1대1은 이 개발 경로와 분리한다. macOS의 `lan_game_server`가 같은
60Hz 전투 장면을 한 경기만 실행하고 두 Android 클라이언트에 20Hz 상태를 보낸다. 한 줄
연결 코드와 서버가 검증한 네 캐릭터·장신구 6종을 사용한다. ADR-032의 게스트 인증과 ADR-033의 통합 프로필·실제 경기 기록은 TypeScript API를 거친다. 경기 서버는 DB에 직접 연결하지 않고, 실제 참가자와 결과를 내구 저장한 전송 대기 파일에서 재시도한다.
클라이언트는 입력만 보내고 받은 상태를 화면에 적용하므로 HP·위치·승패를 정하지 않는다.
연결이 끊긴 슬롯은 입력을 풀고 회전형 재접속 토큰으로 60초 동안 복귀할 수 있다.

## 개발계 데이터베이스

개발계 PostgreSQL은 로컬 guest player·refresh token hash·match result와 ADR-029의 기본 게임 프로필을 저장한다. 프로필 변경은 API가 보유·ID·설정·변경 번호를 검사하고 DB 트랜잭션으로 기록한다. Godot는 API 성공 뒤 변경을 반영한다. 게임 서버와 클라이언트는 DB에 직접 연결하지 않으며 CharacterData 같은 전투 Resource와 한 판용 `RuntimeCombatProfile`의 원본도 바꾸지 않는다. 성장, 재화와 정식 계정은 해당 Phase와 제품 승인이 생긴 뒤에 별도 계약으로 정한다.

개발계·검증계·운영계는 서로 다른 PostgreSQL 인스턴스와 계정을 사용한다. 현재 개발계 실행 방법과 삭제 보호 규칙은 [개발계 데이터베이스](database.md)를 기준으로 한다.

메뉴의 기기 기록·인증·친구·순위 책임과 제외 규칙은 [실제 메뉴 기능](../ui/menu-features-v01.md)을 따른다. 기존 개발용 매칭 경기는 실제 LAN 통계와 분리한다.
