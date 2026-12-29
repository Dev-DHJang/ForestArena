# 시험 서비스 계약 v1

- Android 전용 선택 빌드, 공식 익명 인증. API 고정 HTTPS 주소. 클라이언트는 /cloud/v1 아래에 Firebase ID 토큰을 Bearer로 전송한다. POST /session {nickname} 첫 등록, 기존 로그인은 {}. {player_id,profile,revision} 반환. 최초 nickname 누락은 409 nickname_required. 시험 허용 UID만 등록(403 tester_required). GET /profile, POST /profile/actions 기존 request_id,expected_revision,action,payload, 프로필 v3 유지. 기존 계정과 자동 병합 금지.
- POST /rooms/{create,join,resume} (create는 {}, 나머지는 {room_code}) → {room_code,websocket_url,match_ticket}. POST /rooms/cancel {room_code}. 8자리 코드. 대기 5분, 입장권 30초. 오류 {error}. 한 서버에 한 방. LAN 코드와 공개 URL 교환 금지.
- 클라우드 전용 WSS. 기존 LAN6 메시지 구조에 cloud_version:1을 추가. create_room/join_room/resume 요청 모두 room_code와 access_token(일회용 입장권). resume에 기존 reconnect_token도 포함. 클라이언트 begin_cloud(url,room_code,host,selection,nickname,ticket), 기존 access_token_provider()가 복귀권을 반환. room_created.invite_code는 8자리. 서버 60Hz, 상태 20Hz, 60초 재접속과 20초 재대전. 서버 재시작은 진행상태 미복구. 인증 실패 시 새 계정 자동 생성 금지.
- 서버 내부 POST /internal/cloud/v1/{consume,close,matches/<uuid>/register,matches/<uuid>/result}. 기존 x-forest-arena-service-token. consume {access_token,room_code,intent,selection} intent는 create_room/join_room/resume. 응답 {player_id,nickname,canonical_players:{}}. 서버가 소비한 방에만 참가, 선택은 character_id,accessory_id. close {room_code}. register/result는 LAN6의 기존 payload 그대로. 서버가 기록을 디스크에 보존하고 차례로 재시도. 결과와 등록은 경기 ID로 중복 방지. VM이 교체되면 보존 디스크를 다시 연결한다.
- 기존 경로 및 시험 실행은 독립. Firebase 연동 취소 시 클라우드 빌드 중단, VM·API 중지, 기존 앱 사용. 데이터 자동 삭제 금지.

## 시험 권한과 복구

- Firebase 신원·취소 여부와 testers/{uid}의 enabled=true를 매 요청 확인한다. 게스트 승인 후 새 프로필에 자현·나비·요요를 제공한다. 닉네임은 Firestore의 특수 이름을 피하도록 name- 접두어로 예약한다.
- 참가자만 GET /cloud/v1/matches/{id}로 match_id, participants, result를 읽는다. 미확정 결과는 null이다. 다른 참가자 기록은 404로 응답한다.
- 내부 POST /internal/cloud/v1/heartbeat {room_code,state}를 30초마다 보낸다. waiting·playing 중 현재 상태만 허용한다. 대기방은 5분, 전투는 갱신 후 90초까지 유지하며 대기 중 일치하지 않는 방을 정리한다. 전투 도중 일시적 API 실패는 승패 판정에 영향을 주지 않는다. 종료와 등록이 뒤바뀌어도 참여 기록을 남겨 늦은 결과를 처리한다.
