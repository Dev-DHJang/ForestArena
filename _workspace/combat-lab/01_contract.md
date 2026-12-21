# 전투 실험장 데이터와 경계

- 개발용 실험장에만 한 판용 CharacterData와 RuntimeCombatProfile, MoveSetData v2, AttackData v4를 조립한다. 기본 캐릭터와 장비의 원본은 바꾸지 않는다. 장면 내부 인형 식별자는 lab-dummy이다. 정식 등록용 이름·ID는 정하지 않는다.
- 세트 번호 01~12는 순서대로 연타, 중량, 공중, 돌진, 거리 조절, 투사체, 광역, 설치, 독립 추적, 반격, 회복과 강화, 상태 제어이다. 기술은 지상 약 연계, 강, 특수, 공중 약·강과 특수 변형으로 고른다. 특수의 반격·설치물·회복 등은 실험장 전용 고정 계산에서만 처리한다.
- 프레임 입력은 CombatIntent, 중복 적중과 피해는 MatchController와 HitResolver를 이용한다. 접촉점은 실제 겹친 영역에서 읽는다. 연출은 결과를 읽기만 한다. 기존 LAN5 이벤트·저장 형식과 동작은 유지한다.
- 인형은 scripts/combat_lab/wooden_dummy.gd의 Node2D다. 부모는 FighterController이며 set_index(int, 0부터), enhanced(bool), impact(ticks: int, direction: Vector2, receiving: bool)를 제공한다. 피격 방향은 실제 밀려나는 방향, 공격 방향은 타격 방향이다. visual_state_id는 jab, cross, finish, heavy, special, alternate, air_light, air_heavy이다. 실험장이 각 전투 계산 뒤 advance_visual()을 한 번 호출한다. 표현은 고정 단계 진행을 따르며 장면 교체 시 폐기한다.
- 번호·변형·조작자 변경 시 경기를 처음부터 재구성한다. 같은 시작 설정과 입력 순서면 모든 전투 상태가 같아야 한다. 실험장 데이터와 기술 조사표는 저장·서버·정식 선택 목록에 들어가지 않는다.
