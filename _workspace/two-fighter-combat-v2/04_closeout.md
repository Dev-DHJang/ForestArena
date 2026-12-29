# 자현·나비 전투 개편 마무리 상태

## 현재 결과

최신 상태(2026-10-27): 실사용 새모션36종은 대표10종·자현특수1종·남은25종 모두 개별 사용자 승인과 등록을 마쳤다. 마지막25종의 실제 로딩2256검사/416프레임 및 독립 최종 등록 검토가 통과했다. 아래 초기 미승인 표기는 당시 기록이다. 최종 전체검사의 잔여 구간과 PR109 통합을 마무리하며, 실제Android는 명시적으로 별도 수동 재검사로 남긴다. 최신 근거는 [모션 마무리](../motion-naturalness-v1/04_closeout.md)와 [등록 독립QA](../motion-naturalness-v1/03_qa_registration_r01.md)다.

전투·제품·저장·LAN코드를구현했고전체verify r04·문서·리소스·실제LAN/DB검사가통과했다. 실사용모션36개독립QA도pass이며기록완전성검사를통과했다. 새모션은후보와검토자료를만들었으며사용자승인전이라게임자산에등록하지않았다. 새전투/모션/실기기개발전체가완료됐다고표시하지않는다.

- 작업브랜치: `codex/two-fighter-combat-v2`, 시작origin/develop95e1fe4.
- 구현/공용인터페이스:01_contract.md,02_combat.md,02_ui_product.md,02_motion_tools.md.
- 독립검사:03_qa_combat_r01.md,03_qa_product_r01.md와모션QA기록.
- 통합검사:03_integration.md 및qa폴더의원시로그/DB실조회/실제화면·영상.
- 사용자검토:review/approval.html(새5개),review/index.html(실사용36개),review/live-special/index.html(실제특수3경기).
- Draft PR: https://github.com/Dev-DHJang/ForestArena/pull/109
- 구현커밋:34edb0f0f8e60714a3c6c9f1592ae262443f12dd. 리소스/검사기록추가:ef51f4091e287e0ae500d17cec99cec5bce0f685.
- 승인전draft를유지하며아직develop병합하지않았다. 병합SHA는없다.

## 승인 대상

1. 자현약4전방발차기:attack_light_combo_04/r01n02.
2. 자현공중강목도리내려치기:attack_air_heavy/r01n02.
3. 자현좌·우·위목도리특수:special_scarf_sweep/r01n02.
4. 나비약2오른손위할퀴기:attack_light_up/r02n02.
5. 나비공중강올려치기:attack_air_heavy/r04n02.

실제파일과해시는candidate-catalog.json/scope.json과정식motion-review.json에고정한다. 새그림은기존승인idle과정체성·안무를대조하되표정/머리폭에조금차이가있을수있어최종사용자결정이필요하다.

## 미확인·다음 절차

- 위5개모션별사용자명시승인→원본보존/자산등록→동일버전전체검사→기존범위PR검토/병합.
- 최신물리Android의엄지접근성·가독성·멀티터치·중단/복귀·성능·LAN두기기는미실행. 기기연결뒤이름을붙인수동재검사로별도기록한다.
- APK배포·스토어등록은이번범위밖이다.

## 롤백

이번PR의전투Resource·새선택정책·UI·LAN서버/클라이언트를한묶음으로되돌린다. 보유/전적/프리셋원본과DB볼륨은삭제하지않는다. LAN protocol2와3을섞지않고동일버전서버/클라이언트로복귀한다.

## 2026-10-21 공격 효과 후속 수정

자현 공중 강·좌우위 특수와 나비 공중 강의 효과를 개선했다. 실제 착용 목도리 원화의 재질·흰 무늬를 쓰고 손/착용 위치에 연결하며 나비는 위로 휘는 발톱 궤적을 쓴다. 기존 QA/영상은 당시 기록으로 보존하고 최신36모션 검토·전체 검사·LAN 결과는 [효과 후속 마무리](../two-fighter-vfx-quality/04_closeout.md)와 [독립 QA](../two-fighter-vfx-quality/03_qa_final.md)를 따른다. 새5모션은 계속 승인 대기이며 runtime 등록·병합·실기기 통과를 기록하지 않았다. 승인 페이지는 `review/vfx-r05` 영상으로 갱신했다.

## 2026-10-23 새 모션 승인 범위 갱신

위의 새5모션 대기는 당시 상태다. 자현 약4(`attack_light_combo_04`)와 나비 약2(`attack_light_up`)는 이후 새로 제작한 대표10종 버전으로 사용자 명시 승인과 등록을 마쳤다. 예전5종 페이지의 두 PNG를 따로 승인하거나 설치한 것은 아니다. 나머지 자현 공중 강·좌우위 목도리 특수·나비 공중 강의 예전16장 시안은 새로 제작한 남은26종 후보의 해당 동작으로 교체됐다. 특히 자현 특수는32장 새 그림이다. 현재 승인 대상은 [남은26종 후보](../motion-naturalness-v1/qa/remaining-candidate-review-r03/index.html)의 정확한 목록과 버전이며 독립 QA와 사용자 명시 승인이 남았다. 예전5종 시안은 이력 비교용으로만 보존한다.

## 2026-10-25 자현 특수 승인·등록

자현 특수기의 새32장 자세·교차 잔상r09 한 종을 사용자가 명시 승인했다. 실제 등록과 설치 후 전체 검사를 마쳤으며 [전용 기록](../ja-scarf-barrage-v1/04_closeout.md)을 따른다. 대표10종과 합쳐 새 모션11종이 등록됐고 나머지25종은 교정·독립 QA 중이다. 예전5종 페이지는 승인 요청으로 사용하지 않는다. 최신 나비 발톱 공통 코드의 후속 검사는 [연결 기록](../nabi-claw-vfx-v2/04_closeout.md)에 분리한다. PR109는 계속 Draft이며 전체 모션 완료·병합·실제 Android 통과는 미완료다.


## 2026-10-27 최종 통합 확인

새실사용36종의승인·등록과전투개편·잔상·연속피격·모션자연스러움의개발/독립QA를마쳤다. 마지막등록버전의전체검사는보존한앞구간+재개뒷구간으로완료했고, 변경자산과맞지않던옛기대값3개만검사에서바로잡았다. 상세로그·경고·남은실기기범위·롤백은 [최종모션기록](../motion-naturalness-v1/04_closeout.md)을 따른다. PR109의develop병합을마무리하며 APK배포·스토어등록·물리Android통과는포함하지않는다.


최종 병합 확인(2026-10-27): PR109는 closed/merged이며 develop 병합 SHA는 `ece8fe62ae87ffd151938af5ab4b9bdb5332e299`다. 검증한 최종 head는 `602b57c9f3028fd3d28baa5a354cbcf35c2fd383`이고, 원격 develop을 fetch한 뒤 두 Git tree의 전체 diff가 0임을 확인했다. 이 병합 결과는 로컬 마무리 기록이며 GitHub PR의 병합 기록에서도 확인할 수 있다. 사용자 원래 작업과 로컬 원본·이전 실패/검토 자료를 보존했다. 남은 것은 명시적으로 별도 이연한 실제 Android 수동 재검사다.
