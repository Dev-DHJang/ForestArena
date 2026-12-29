# Firebase 비공개 1대1 시험

[ADR-041](../product/decisions.md#adr-041-firebase-비공개-인터넷-1대1-시험)에서 승인한 별도 시험이다. 일반 APK와 같은 기기에 설치하면 같은 앱을 업데이트하므로 기존 서명을 사용한다. 기기 저장·LAN·개발 DB의 계정과 기록은 복사하지 않는다. 시험 종료 후 일반 APK로 돌아갈 수 있다. 공개 서비스, 8인전, 자동 매칭, 친구·순위·보상은 이 경로에 없다.

## 먼저 로컬에서 검사하기

Node.js 22 이상과 npm, Python 3, JDK 21, Godot 4.7.1이 필요하다. 첫 실행은 Firebase 도구와 Firestore 검사 프로그램을 내려받는다. 결제·로그인 없이 테스트 전용 프로젝트 `demo-forest-arena`의 인증·저장 기능을 로컬에서 실행한다.

```sh
./scripts/verify-firebase.sh
```

- API만 확인하려면 `--api`를 붙인다. 실제 프로젝트에서 모의 토큰을 받지 않도록 두 에뮬레이터와 API·전투 서버가 모두 로컬 주소를 사용한다. 실행마다 포트와 대기 파일을 분리한다.
- `FIREBASE_API_PASS`는 익명 인증, 사용자 허용 목록, 직접 DB 접근 차단, 닉네임 경쟁, 중복 변경·결과와 접근 제한을 확인했다는 뜻이다. `FIREBASE_DUEL_PASS`는 실제 Godot 통신으로 초대·전투·재접속·재대전과 두 참가자의 저장 결과까지 확인했다는 뜻이다.
- `--recovery`를 붙이면 재대전 중 한쪽의 연결을 끊고 판정 직전에 검사 전용 API를 중지한다. 60초 유예 후 이탈 패배, 디스크의 저장 대기 기록, API 재시작 후 양쪽 결과 일치까지 확인하면 `FIREBASE_RECOVERY_PASS`가 표시된다.
- 검사 로그는 `build/firebase-test.*/`에 남는다. 실제 Android SDK 로그인과 통신사 네트워크는 따로 확인한다.

## 서버 구성

Android의 [익명 로그인](https://firebase.google.com/docs/auth/android/anonymous-auth)으로 발급된 권한 증명(ID 토큰)을 HTTPS로 API에 보낸다. [서버용 Firebase 도구](https://firebase.google.com/docs/auth/admin/verify-id-tokens)가 신원과 취소 여부를 확인한다. 플레이어는 Firestore를 직접 열 수 없다. Cloud Run은 기존 TypeScript 검증을 사용하되 클라우드 전용 진입점만 실행한다. 전투 서버는 별도 서비스 비밀값으로 API에 접근한다.

- 데이터는 [서울 지역](https://firebase.google.com/docs/firestore/locations)의 Firestore 기본 데이터베이스를 사용한다. 게임 내부 ID는 `identities/{uid}`, 닉네임은 `players/{playerId}`와 `nicknames/name-{소문자}`에 연결한다. 프로필 v3과 요청별 재시도 응답은 `profiles/{playerId}` 아래에 둔다. 같은 변경 번호에서 중복 저장을 막는다.
- `rooms/{code}`에는 참가자, 장착 정보와 일회용 입장권의 해시만 보관한다. `servers/duel`에서 동시 한 방을 보장한다. 생성·참가 시도는 사용자별 60초에 합계 12회까지 허용한다. 입장권은 30초, 대기방은 5분, 시작 후에는 30초마다 경기 서버가 상태를 알리고 마지막 확인 후 90초까지 자리를 유지한다.
- 일반 LAN6의 사설망 검사와 구분하는 전용 메시지를 쓴다. 암호화된 실시간 연결(WSS)로 초당 60회 판정과 20회 상태 전송을 처리한다. 전투 중 기기가 끊기면 입력을 풀고 승패가 아직 확정되지 않은 동안 같은 참가자가 60초 내에 복귀할 수 있다. 재대전 대기는 20초다.
- 결과는 `matches/{matchId}`에 한 번만 저장한다. 참가자만 조회할 수 있다. 경기 등록·결과는 전송 대기 파일에 먼저 쓰며 API 장애 중에도 전투를 진행한다. 연결 복구 뒤 같은 경기 ID로 재시도한다. VM 자체가 재시작되면 진행 중이던 전투는 복원하지 않는다. 종료된 경기의 대기 파일과 이전 방 정보는 늦은 전송을 위해 보존한다.
- 요청과 응답의 자세한 형태는 [공용 계약](../../_workspace/firebase-duel/01_contract.md)을 따른다.

## 비공개 시험 환경 준비

아래 단계는 비용과 권한이 수반된다. 개발·검증·운영은 서로 다른 프로젝트를 사용한다. 기존 앱이 사용하는 프로젝트에 이 규칙을 배포하면 해당 앱의 모든 직접 DB 접근이 막힌다.

1. 별도 Firebase 시험 프로젝트에서 익명 로그인을 켜고 Android 패키지 `com.forestarena.welllbeing`을 등록한다. `google-services.json`은 저장소 밖에 보관한다. Firestore 기본 DB를 서울(`asia-northeast3`)에 만든다.
2. [Blaze 요금제](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans)와 Google Cloud API 사용을 승인받은 뒤, 월 1만 원을 기준으로 50·80·100% [예산 알림](https://firebase.google.com/docs/projects/billing/avoid-surprise-bills)을 설정한다. 알림만으로는 요금이 차단되지 않는다. 디스크·외부 IP·보관 이미지 비용도 확인한다.
3. 서울의 Artifact Registry에 `duel` 저장소를 준비한다. Cloud Run용 `duel-api` 서비스 계정은 해당 프로젝트의 Firestore 데이터 접근, 인증 사용자 조회(`firebaseauth.users.get`), 해당 비밀값 한 개의 읽기 권한만 갖도록 한다. [서버용 접근 권한](https://firebase.google.com/docs/firestore/security/iam)을 적용하고 서비스 계정 키 파일을 만들지 않는다.
4. Secret Manager에 예측할 수 없는 전용 서비스 비밀값 `duel-service-token`을 준비한다. 32바이트 난수를 64자리 16진수로 인코딩해 줄바꿈 없이 보관한다. 특정 버전 번호를 API와 VM에 함께 사용한다. 운영자·API·전투 서버 외에는 제공하지 않는다.
5. 서울 Compute Engine에 전투 서버 한 대(`e2-medium`, Linux x86-64, Docker Compose)를 준비한다. [자동 종료](https://docs.cloud.google.com/compute/docs/instances/limit-vm-runtime)는 생성 시 `--max-run-duration=2h --instance-termination-action=STOP`을 기본으로 한다. 외부에서 접속할 도메인과 인증서를 발급하고 TCP 443만 게임 접속에 개방한다. VM에는 경기 이미지 읽기와 해당 비밀값 읽기만 부여한다.

## 배포와 접속

gcloud·Docker 인증이 준비된 환경에서 진행한다. 아래 예시는 변수의 의미를 보여 준다. 실제 프로젝트와 도메인을 지정해야 한다.

```sh
export FIREBASE_TEST_PROJECT=your-test-project
export GAME_HOST=duel.example.org
export DUEL_SECRET_VERSION=1
registry="asia-northeast3-docker.pkg.dev/$FIREBASE_TEST_PROJECT/duel"
tag=$(git rev-parse --short=12 HEAD)
docker buildx build --platform linux/amd64 -t "$registry/api:$tag" --push server/api
docker buildx build --platform linux/amd64 -f server/game/Dockerfile -t "$registry/game:$tag" --push .
export API_IMAGE="$registry/api@$(gcloud artifacts docker images describe "$registry/api:$tag" --format='value(image_summary.digest)')"
export GAME_IMAGE="$registry/game@$(gcloud artifacts docker images describe "$registry/game:$tag" --format='value(image_summary.digest)')"
./scripts/deploy-firebase-api.sh --check
./scripts/deploy-firebase-api.sh --deploy
export API_ORIGIN=$(gcloud run services describe forest-arena-duel-api --region=asia-northeast3 --project="$FIREBASE_TEST_PROJECT" --format='value(status.url)')
curl -fsS "$API_ORIGIN/health/live"
```

`--check`는 입력 형식만 검사한다. `--deploy`는 서울 DB를 확인한 뒤 [보안 규칙](../../server/firebase/firestore.rules)을 배포하고 Cloud Run을 최소 0대·최대 2대로 설정한다. HTTPS 요청은 서비스에 도달할 수 있으며 앱이 Firebase 토큰과 허용 목록을 확인한다. 기존 개발용 API나 관리자 웹을 외부에 열지 않는다.

VM에는 [전투 서버 구성](../../server/firebase/game.compose.yml)과 같은 폴더의 [연결 설정](../../server/firebase/websocket.conf)을 함께 둔다. 위에서 확인한 `GAME_IMAGE`, `API_ORIGIN`, `FIREBASE_TEST_PROJECT`, `DUEL_SECRET_VERSION`을 VM 환경에도 설정한다. 보존 디스크의 전송 대기 폴더는 사용자 번호 10001에 쓰기를 허용한다. 인증서 폴더에 `fullchain.pem`과 `privkey.pem`을 준비한다.

```sh
export DUEL_STATE_DIR=/mnt/duel/state DUEL_TLS_DIR=/etc/duel/tls
export FOREST_ARENA_SERVICE_TOKEN=$(gcloud secrets versions access "$DUEL_SECRET_VERSION" --secret=duel-service-token --project="$FIREBASE_TEST_PROJECT")
docker compose -f game.compose.yml config --quiet
docker compose -f game.compose.yml up -d --wait
unset FOREST_ARENA_SERVICE_TOKEN
```

서비스 비밀값은 출력하거나 로그에 남기지 않는다. Docker 제어 권한이 있는 사용자만 서버를 관리한다. 대기 파일을 다른 API 주소로 재전송하지 않는다.

빌드 컴퓨터에서 다음 명령으로 시험 APK를 만든다.

```sh
./scripts/export-firebase-android.sh /outside/repository/google-services.json "$API_ORIGIN"
```

`build/android/ForestArena-firebase.apk`에서 **일반대전 → 인터넷 1:1 → 새 시험 게스트 만들기**를 선택한다. 신뢰할 수 있는 시험 참가자가 전달한 사용자 ID를 확인하고 운영자가 Firestore의 `testers/{uid}`에 불리언 필드 `enabled`를 참으로 설정한다. 앱에서 승인 확인 후 닉네임을 등록한다. 게스트마다 자현·나비·조약돌 요요가 주어진다. 앱 삭제·기기 변경 시 익명 계정 복원은 보장되지 않는다.

## 시험 종료와 복구

- 수동 재검사 **서로 다른 네트워크의 두 Android**에서 Wi-Fi와 모바일 데이터로 방 생성, 8자리 초대, 재접속·기한 초과, 재대전, 두 기기의 최종 승패와 서버 기록을 대조한다. 네트워크 변경과 백그라운드 전환, 지연·전송량·CPU·메모리·경기당 비용도 기록한다. 실행 전까지 미확인으로 둔다.
- 장애가 나면 `x-request-id`와 상태 코드로 API 오류를 확인한다. `failed`는 원인을 고친 뒤 보존 디스크를 유지한 상태로 전투 서버를 재시작하고, `save_failed`는 디스크 권한·용량과 백업 파일을 먼저 확인한다.
- 종료 시 참가자의 `enabled`를 끄고 추가 입장을 막는다. 진행 중인 경기를 끝내고 `duel-queue.json`의 `jobs`가 비었는지 확인한다. VM을 중지하고 API의 외부 접근을 닫는다. 재가동 시 같은 환경·비밀값·대기 파일을 사용한다. 앱은 같은 서명의 일반 APK로 업데이트한다. DB와 보존 디스크를 자동 삭제하지 않는다.
