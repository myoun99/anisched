# 데이터 모델

> 데이터 담당. 스키마 v10 + 보기용 쿼리 + 백그라운드 리더. **❓ = 아직 유저 답이 필요한 것.**

## 저장 원칙 (기술 결정)

- 시각은 **UTC epoch 밀리초 INTEGER**. 예외: 쉬는 날(`days_off`)은 하루 단위라 **현지 날짜 텍스트 `YYYY-MM-DD`**(시간대가 바뀌어도 날이 밀리지 않게).
- 마감도 날짜가 아니라 시각으로 저장(화면이 날짜로 보여 줌).
- **돈은 없음**(v28, 유저 2026-12-01 — 스케줄 확인용 앱). 단가 · 금액 · 통화 · 반올림 · 마감일(정산)을 저장하지도 계산하지도 않는다. 아래 「돈 없음 (v28)」.
- 경과 시간은 저장하지 않는다 — 타이머는 시작·정지 시각만, 경과는 계산.
- 스키마 버전 = `PRAGMA user_version`. 앞으로만, 한 단계 = 한 트랜잭션, 더 새 파일은 거부.
- 삭제는 **소프트 삭제**(`archived_at`).

## 설정 (`settings` 테이블, 키 하나 = 행 하나, 없으면 기본값)

| 키 | 뜻 | 기본 |
|---|---|---|
| `day_start_minutes` | 하루가 시작하는 시각(자정 뒤 분) | `0`(자정) |
| `rest_weekdays` | 쉬는 요일(1=월 … 7=일), 하루 몇 컷 계산에서 뺌. 빈 값 = 매일 일함 | **토·일** |
| `parallel_lanes` | 달력의 병행 레인 수 | `2` |
| `lane_names` | 레인 이름(레인 수만큼, 비면 번호로 표시) | 없음 |
| `week_start` | 주가 시작하는 요일(이번 주 막대) | `1`(월) |
| `recent_pace_days` | 「최근 평균」 속도가 보는 날 수 | `28` |
| `pace_end` | 하루 몇 컷의 끝: `plan`(내 계획 끝 → 없으면 마감) / `due`(제작 마감) | `plan` |
| `timer_auto_start` | 컷 바꾸면 타이머 자동 시작(`timerAutoStart`): `1` 컷을 고르면 그 컷으로 시작(멈춰 있었어도) / `0` 고르면 멈춤(돌던 중이어도) | `0`(멈춤) |

## 구조 (v18)

```
공정 프리셋 stage_presets → stage_preset_items (여러 개, 이름·목록 편집, 기본은 정확히 하나)
   작품 등록 때 프리셋을 골라 복사(안 고르면 기본) → 이후 프리셋을 고치거나 지워도 기존 작품은 안 바뀜
   기본 프리셋은 지울 수 없음 — 다른 것을 기본으로 바꾼 뒤 지움

거래처 clients (이름 · 색)
 └< 작품 works (제목 · 색 · 신 사용)
     ├< 공정 목록 work_stages (작품마다 편집 가능, 순서 있음 — 만들 때 프리셋에서 복사)
     └< 화수 episodes
         ├< 담당 파트 parts (라벨 「B」, 예정 컷 수 — 컷 목록보다 먼저 적을 수 있음)
         │    ├< 파트 × 공정 착수 part_stage_kickoffs  (제작 착수 — 작화회의 등 실질 작업 시작)
         │    ├< 파트 × 공정 마감 part_stage_dues      (제작 마감)
         │    └< 파트 × 공정 내 계획 part_stage_plans  (시작 예정 · 끝낼 예정, 둘 중 하나만도 됨)
         ├< 컷 cuts (번호 텍스트 + 자동 정렬 키, 길이 length_ms, 소속 파트 part_id — 없어도 됨)
         └< 콘티 storyboards (컷이 아닌 하나의 단위)

내 작업 tasks = (공정 1개) × (컷 1개 또는 콘티 1개)
   상태: 받음 → 작업중 → 제출 → 리테이크
   마감: 작업에 직접 넣은 마감 → 없으면 그 컷이 속한 파트의 그 공정 마감 (뷰 task_dues)
   착수: 작업 kickoff_at → 없으면 파트 착수 (kickoffFromPart 로 출처 표시)
   내 계획: 작업 plan_start_at / plan_end_at → 없으면 파트 계획 (칸마다 따로 덮어씀)
 ├< 리테이크 retakes (테이크 2, 3, … 제한 없음 · 받은 날 · 마감 · 완료 · 메모)
 └< 작업시간 work_intervals.task_id (비워도 됨, 타이머는 한 번에 하나)

쉬는 날 days_off (단일 날짜 또는 기간, 메모 — 여행·병원 등)
```

처음 기본 프리셋 16개(v14): 콘티 · 콘티/감독 · LO · LO/연출 · LO/작감 · LO/총작감 · 원화 · 원화/연출 · 원화/작감 · 원화/총작감 ·
동화 · 동화/동검 · 시아게 · 시아게/셀검 · 리테이크 · 캐릭터디자인 (이름 규칙은 아래 「공정 이름」).
유저 역할(원화맨 / 작감 / 연출)은 따로 저장하지 않고, **어느 공정에 내 작업이 있는가**로 드러난다.

### 담당 파트 흐름

1. 파트를 만든다 — 「작품 A · #05 · B파트 · 11컷」(컷 목록은 나중이어도 됨).
2. 파트에 공정 마감을 넣는다 — 「B파트 LO 12/10까지」.
3. 컷이 들어오면 파트에 넣고 그 공정의 작업을 만든다(등록 화면 `register`).
4. 컷 작업은 기본으로 파트 마감을 따른다. 파트 마감을 옮기면 따라 움직인다.
   컷에 직접 마감을 넣으면 그 컷만 따로 간다(옵션 — 세세한 수정).

### 돈 없음 (v28, 유저 2026-12-01)

- 이 앱은 스케줄 확인용 — 보수 · 정산은 다루지 않는다. v28 이 문서에서 지움: `episode_rates`(화 × 공정 단가) · `tasks.rate_unit/rate_amount` ·
  `retakes.paid/amount` · `works.currency/seconds_rounding/default_rate_unit` · `clients.closing_day` · 설정 `seconds_rounding`. 계산(`pay` · `earned` · 시급 · 월 합계 · 정산 기간)도 없음.
- **남는 것**: 컷 길이(`cuts.length_ms`, 화면에 길이 표시) · 리테이크 기록(테이크 · 날짜 · 메모) · 작업 시간(`work_intervals`).
- 이행: `tasks` · `retakes` 는 표 다시 만들기(돈 칸에 걸친 CHECK 때문에 열만 지울 수 없음), 나머지는 `DROP COLUMN`. 한 트랜잭션 — 실패하면 문서 그대로(테스트).
  표를 다시 만드는 단계는 외래 키를 끄고 돌고(`Migration.rebuildsTables` — 켜 두면 옛 표를 지울 때 자식 행이 같이 지워짐) 커밋 전에 `foreign_key_check` 로 전부 확인.
  인덱스 · 뷰는 `sqlite_master` 에 있던 그대로 다시 만듦(사본 없음). 작업 2만 건 = 42ms(벤치).
- 래칫: 「no money」 규칙이 화면(`one_place_test`)과 데이터 층(`data_one_place_test`) 모두에서 0 — 같은 패턴 하나.
- 「등록은 한 번의 쓰기」(`register` = `store.batch`, 던지면 아무것도 안 남음, undo 한 단계)는 그대로.
- **프리셋 · 담당**: `presets()` 는 공정 목록까지(`PresetRow.stages`) · `roles()` 도 같음. 기본 프리셋은 못 지움(다른 것을 기본으로 한 뒤), 이름을 바꾸면 `seedKey` 가 사라져 그 이름 그대로 남음, 담당을 지워도 작품 · 작업은 그대로, 마지막 담당은 못 지움.

## 두 축 일정 — 제작 일정(착수 ~ 마감) vs 내 계획(시작 ~ 종료)

- 제작 착수 `kickoffAt`(v9): 작화회의 등으로 실질 작업이 시작된 날. 마감과 같은 패턴(파트 × 공정 + 컷 덮어쓰기).
  **기본값 = 등록한 날**(작업을 만들 때 파트 × 공정 착수가 비어 있으면 그날로 채움; 파트 없는 컷은 작업 자신에).
  하루 몇 컷: **내 계획(실 작업) 시작/끝이 비어 있으면 제작 착수/마감으로 계산**(유저 결정). D 는 늘 마감만.
  「파트 없음」 묶음은 가장 이른 착수.
- 타임라인 드래그: 놓을 때 한 번 쓴다 — 제작 막대 `setPartSchedule(파트, 공정, kickoffAt:, dueAt:)`(한 트랜잭션, 마감이 착수보다
  앞서면 거부), 내 계획 막대 `setPartPlan(start:, end:)`, 컷 하나는 `setTaskKickoff` · `setTaskDue` · `setTaskPlan`.

### (이전 절) 제작 마감 vs 내 계획

| 축 | 누가 정하나 | 저장 | 비슷한 개념 |
|---|---|---|---|
| **제작 마감** `dueAt` | 제작진행 | 파트 × 공정 + 컷 덮어쓰기 | Todoist *deadline*, OmniFocus *due*, MS Project *Deadline* |
| **내 계획** `planStartAt` · `planEndAt` | 나 | 같은 패턴(파트 × 공정 + 컷 덮어쓰기) | Todoist *date*(언제 할지), OmniFocus *defer*(그 전엔 회색), MS Project *Start/Finish*(일정) |

- 근거: 세 도구 모두 「바깥에서 정한 끝」과 「내가 정한 일정」을 다른 필드로 두고, 마감이 지나면 계획과 상관없이 지연으로 본다
  (OmniFocus: 지연은 defer 와 무관하게 지연 표시. MS Project: 일정이 Deadline 을 넘으면 경고 표시).
  MS Project 의 *기준선*(처음 계획의 사본)은 지금 넣지 않음 — 1인 툴에는 무겁다.
- 파생값: `slackDays` = 마감 − 끝낼 예정(일). 음수면 「계획이 마감을 넘음」. 파트·컷·「파트 없음」 묶음 모두에 있음.
- 유저 결정: 입력은 **시작 + 끝 날짜**. 「오늘」은 계획 시작 전인 일을 숨기지 않고 `beforePlan`(흐리게 + 「12/7 시작」),
  마감 지남/4일 안이면 계획과 상관없이 보임. **계획이 시작된 일**(`planStarted`, 계획 끝이 지났어도)도 「오늘」에 들어감.
- 저장은 시작·끝 두 칸(각각 비워도 됨). 「시작만」, 「시작 + 작업일 수」는 이 두 칸으로 다 표현된다
  (작업일 수 입력 → 화면이 끝 날짜로 바꿔 저장). 그래서 무엇을 입력받을지는 화면의 결정으로 남는다.

## 작업 예상 = 구간 여러 개 (v23, 유저 2026-11-29)

- 카드(파트×공정 · 파트 없는 컷 화×공정 · 콘티) 하나에 **작업 예상 구간이 여럿**. 표 `plan_spans`(part_id · episode_id · stage_id · task_id, start_at · end_at 둘 다 필수, lane).
  컷 하나의 자기 계획(파트 안 덮어쓰기)·콘티는 `task_id`. 같은 카드 구간끼리 겹쳐도 그대로 둠(합치지 않음).
- 작업 탭(`board()` 의 `layout`): **막대 = 내가 세운 구간 하나씩**, 키 `span:<id>` · `Span.group` = 카드 키. **구간 없는 카드는 막대가 없다**(유저 2026-12-24) — 착수·마감이 있어도 아래 띠로.
  **아직 예정에 없는 작업** = `board().unplaced`: 손에 있는 일이 있고(대기·빠짐·보관·완료가 아님) 구간이 없는 카드(`PartGroup.unplanned`), 마감 빠른 순 · 마감 없음은 끝. 화면은 다시 거르지 않는다.
  라인 핀은 구간마다(`plan_spans.lane`) — `pinLane`, `holdPlaces`·`clearLanePins`·라인 지우기. 카드 키로 된 옛 핀(`lane_pins`)은 화면에 안 쓰지만 문서에 남긴다(다른 기기의 옛 앱이 읽고 쓴다).
  하루 몇 컷 · 신호 · 오늘은 그대로 — 구간이 비면 착수·마감으로 센다.
- **예정에 놓기** `placeInPlan(카드 키들)`(띠 누르기 · 「모두 놓기」 · 「마감에 맞춰 놓기」가 모두 이것, 법은 models/auto_plan.dart):
  남은 컷 ÷ 평소 속도(신호가 쓰는 최근 속도)를 올림한 일수를 마감에 끝나게(쉬는 날은 세지 않고 건너뜀, 마감이 쉬는 날이면 그 앞 일하는 날), 시작은 오늘부터.
  속도 없음 = 착수(지났으면 오늘)~마감. 마감 없음·지남 = 오늘부터 같은 일수(속도 없으면 하루).
  자리 = 그 기간이 빈 첫 라인 → 마감 안에서 같은 일수가 비는 가장 늦은 기간 → 넘침(마감이 없으면 바로 넘침). 여러 장은 마감 빠른 순, 쓰기 · 되돌리기 한 번.
  이미 구간이 있거나 열린 일이 없는 카드는 건드리지 않는다.
- API: `addPlanSpan(card, start, end, {lane})` · `updatePlanSpan(id, start, end)` · `deletePlanSpan(id)` (구간 레인은 `pinLane('span:<id>', lane)`).
  `setPartPlan`/`setTaskPlan` 은 남김 = 「구간 하나로 바꾸기」(둘 다 null = 지우기, 한쪽만 주면 다른 쪽은 카드 계획 → 착수/마감에서). 파트 없는 컷의 `setTaskPlan` 은 그 카드의 계획.
- 하루 몇 컷(작업 예상 기준): 남은 컷 ÷ **모든 구간의 남은 작업일**(겹친 날은 한 번, 쉬는 날 뺌). 첫 구간 전 · 구간 사이(`Pace.outsidePlan`) 오늘 몫 0, 마지막 구간이 지나면 남은 전부.
- 대시보드 `todayPlan`: 오늘이 구간 안에 있는 카드(구간 · 작업 예상 pace · 구간의 n번째 작업일/전체) — 제작 기준 `today` 와 따로.
- 이행: 옛 계획 하나 → 구간 하나(빈 끝은 착수/마감에서), 카드의 라인 핀은 구간으로. 파트 없는 컷의 컷별 계획 → 카드 구간 하나(가장 이른 시작 ~ 가장 늦은 끝). `part_stage_plans` · `tasks.plan_*` 는 남겨 두고 안 씀.
- 카드가 지워지면 구간도(외래 키 연쇄 + 카드 정리), 실행 취소도 그대로.

## 하루 몇 컷 (`Pace`, `signals()[key].pace`)

- 남은 컷 = 아직 손에 있는 컷(받음 · 작업중 · 리테이크). 제출은 뺌.
- 남은 날 = **오늘(또는 내 계획 시작이 더 뒤면 그날)부터 끝나는 날까지, 양 끝 포함**, 쉬는 요일 뺌.
  끝나는 날 = 설정 `pace_end`. 날짜 경계는 하루 시작 설정을 따름.
- 쉬는 날 = 쉬는 요일(기본 토·일) + 쉬는 날 표(`addDaysOff(시작, end:, note:)`, 단일 날짜·기간).
  계획 시작이 쉬는 날이면 다음 작업일부터 셈. 끝까지 쉬는 날뿐이면 남은 날 0 · `behind`.
- `perDay` = 남은 컷 ÷ 남은 날. 끝이 지났으면 남은 날 0 · `behind` · 오늘 몫 = 남은 컷 전부.
- 오늘 몫 `today` = `perDay`, 단 계획 시작 전이거나 오늘이 쉬는 요일이면 0.
- `today()` 의 `cutsToday` = 아직 손에 있는 모든 묶음의 오늘 몫 합(목록에 안 보이는 묶음 포함) — 겹치는 파트가 더해짐.
- `PartStageRow` 의 고정 필드가 아니라 읽을 때 계산(`paceFor`) — 「지금」과 설정에 따라 바뀌는 값이라서. 카드의 신호(`signals()` · `board().signals`)에 실려 옴(스토어의 `paceOf` 는 2026-12-01 에 지움 — 같은 값의 둘째 읽기였음).

## 읽기 경로 — `CatalogueReader` (앱은 `BackgroundCatalogueReader`)

- 보기는 `CatalogueReader`(Future)로만 읽는다: 스케줄은 `board`(카드 · 신호 · 레인 · 속도 한 번에), 오늘은 `dashboard`, 나머지는 화면마다 하나씩.
- `BackgroundCatalogueReader.open(경로, writer: 메인 연결)` — 오래 사는 isolate 하나가 같은 파일을
  **읽기 전용**으로 따로 열고(WAL이라 메인이 쓰는 중에도 읽힘) 요청을 순서대로 처리. 쓰기는 메인 isolate 의
  `CatalogueStore` 그대로. 리더의 isolate 는 읽기 조각만 묶은 `CatalogueReads` 를 쓰므로 쓰기를 부를 수 없다.
- **낡은 응답 버림:** 메인 연결의 모든 쓰기(`updatesSync`)가 세대 번호를 올린다. 읽기가 오가는 사이에
  세대가 바뀌었으면 자동으로 다시 묻는다(최대 3번, 그 뒤엔 마지막 답) — UI 가 따로 챙길 것 없음.
- 실패: 쿼리 오류 → 그 읽기만 `CatalogueReadException`, 리더는 계속 동작. isolate 가 죽으면 기다리던 읽기는
  모두 `StateError`. `close()` 뒤 읽기도 `StateError`. 끝나지 않는 Future 없음(테스트로 확인).
- 「지금」은 메인 쪽 시계를 요청마다 실어 보냄(마감·하루 몇 컷 계산이 메인 시계 기준).
- `SyncCatalogueReader` 는 테스트 전용.

## 평소 속도 · 빠듯함 · 날짜 신호

- 속도는 **공정 이름마다**(작품이 달라도 「LO」는 하나), 넘긴 컷(제출일) ÷ 작업일
  (쉬는 요일·쉬는 날 뺌). `stagePaces()` 가 둘 다 돌려줌:
  - **최근 평균** `recent` — 최근 N일(오늘 포함), N = 설정 `recent_pace_days`(기본 28).
  - **지금까지 평균** `overall` — 그 공정에서 처음 넘긴 날부터 오늘까지.
- 빠듯함 판정 `paceLevel(필요 pace, 기준)` — 기준 = **공정별 최근 평균**(유저 결정). 초과 `tight`, 1.5배 초과 또는 남은 작업일
  0 이면 `over`, 기록 없음 `unknown`.
- 날짜 신호는 **둘로 나뉜다**(유저: D 자리는 내 계획과 완전히 무관, 제작 마감만):
  - `dueSignal` → `DueDone` · `DueSubmitted` · `DueNone`(마감 없음) · `DueLate(일)` · `DueDaysLeft(일)` — **dueAt 만** 봄.
  - `planSignal` → 우선순위 `PlanOver`(계획 끝 > 마감) > `PlanLateStart`(계획 시작이 지났는데 받음 그대로) > `PlanHard` >
    `PlanTight` > `PlanNotStarted(시작일)` > `PlanNone`. 손을 떠난 묶음(제출)은 `PlanNone`.
    속도 비교는 하루 몇 컷(`Pace`, 끝 = 내 계획 끝 → 없으면 마감) vs 그 공정의 최근 평균.
  - UI 는 종류 → 글자·색만. `today()` 항목에 `due` · `plan` 이 들어 있고, 다른 보기는 `signals()`(묶음 키 → 신호 둘 + pace).

## 달력 — 병행 레인

- 설정 `parallel_lanes`(동시에 하는 일 수, 기본 3 — 임시 ❓).
- `layoutLanes(막대들, 레인 수)`(models/lanes.dart, 순수 함수 — **배치 규칙은 여기 하나, UI 는 사본 없음**, 시안 v9 규칙):
  실 작업 시작 이른 순(같으면 긴 것 먼저)으로, 앞 줄부터 「그 줄 마지막 막대 끝 다음 날 이후에 시작하면」 그 줄, 아니면 넘침 —
  가장 바쁜 날만큼의 줄만 씀. 줄이 모자라도 배치는 하되 `overflow`(넘친 막대) · `overflowRanges`(넘친 날 구간)로 알려 줌.
  `busyDays` = 날짜별 동시 작업 수.
- **수동 줄 지정**(v10 `lane_pins`): `pinLane(묶음 키, 줄)` — 줄 사이로 끌어 놓은 막대. 배치는 고정된 막대를 먼저 그 줄에 놓고,
  나머지를 남은 자리에 자동 배치. 고정끼리 겹치면 한쪽이 넘침(아래 「겹치면 넘침」), 병행 수 밖의 줄(`overflowPin`)이면 넘침. `clearLanePins`(전부 자동으로).
- 막대 배치(`board(basis:)` 의 `layout`) — `work`(기본) = 세운 구간만, `production` = 착수 ~ 마감(양 끝이 없는 묶음은 `unplaced`; 화면에서는 안 씀).

## 스토어의 조각 (`services/catalogue/`)

`CatalogueStore` 는 조각을 **모으기만** 한다. 조각 = 파일 하나 = `mixin … on 쓰는 조각들` — `on` 에 적지 않은 조각은
부를 수 없고(컴파일러), 적은 것만 모아 따로 세워 테스트할 수 있다(`test/catalogue_pieces_test.dart`).
**누가 누구를 쓰는지의 지도는 `test/architecture/catalogue_pieces_test.dart` 하나**(순환 · 읽기 조각의 쓰기 · 손수 연 트랜잭션 · 같은 이름 두 조각도 잡음).

- `reads/` — SELECT 만. 모은 것이 `CatalogueReads`.
- `writes/` — 전부 `Transactions.transaction` 하나를 지난다. 날짜를 바꾸는 쓰기는 `PlaceWrites.holdBeforeDates` 를 먼저 부르고,
  겹친 막대는 트랜잭션이 끝나기 직전 훅(`beforeCommit`)에서 한 번에 정리된다 — 같은 되돌리기 한 단계.
- 함께 쓰는 한 곳: 저장 값 `values.dart`(시각 · 날 · id 목록) · 카드 키 `models/card_key.dart` · 컷 세는 키 `unit_sql.dart` ·
  타이머 행 `interval_rows.dart` · 일하는 날 `work_calendar.dart`.

## 보기용 쿼리 (`CatalogueStore`)

- `taskRows({workId})` — 살아 있는 작업 한 줄씩(작품·화·파트·공정·컷 순). 길이·테이크·
  리테이크·타이머 시간을 쿼리 한 번에 계산(N+1 없음).
- `partGroups({workId})` (= `PartStageRow`, 공정 순서는 `stagePosition` = 작품 공정 목록 자리) — 스케줄 단위 = **파트 × 공정**. 파트 없는 컷은 화 × 공정마다
  「파트 없음」 묶음 하나(`GroupKind.noPart`, 마감 = 그 컷들 중 가장 이른 것), 콘티 작업은 혼자서 한 단위.
  **정렬: 드래그 순서(`setGroupOrder(키 목록)`)가 있으면 그 순서, 순서에 없는 묶음은 그 뒤에 마감 순.
  「자동 정렬」 = `clearGroupOrder()`(마감 순으로 돌아감).** 상태·작품 거르기는 UI.
  「파트 없음」 묶음 라벨 = `cutsLabel`(컷 번호 범위, `formatCutNumbers` — 3개 이상 연속이면 `C100~C103`, 아니면 나열).
  **다 제출한 묶음은 기본으로 빠진다**(`includeDone: true` 로 포함). 아직 열린 파트 안의 제출 컷은 남아서 「3/6」에 셈.
  완료 이력이 쌓여도 목록 비용이 늘지 않는 이유가 이것.
  - 상태별 컷 수 `counts`, `handed/total`(제출 / 전체), 계산된 상태 `status`,
    마감(파트 마감 / 혼자면 그 작업 마감), 착수(가장 이른 받은 날), 작업시간 `worked`.
  - 파트 상태 계산: 「상태 — 완료와 제출 합침」 절 참고.
  - 컷 줄 `TaskRow`: 컷 번호/콘티 라벨 `unitLabel`, 길이, 상태, 테이크(T2…), 마감 `dueAt` + 파트에서
    왔는지 `dueFromPart`(반대로 덮었는지 `dueOverridden`), 작업시간 `worked`.
- 오늘 목록(`dashboard(horizonDays:).today`, 기본 4일) — 아직 손에 있는 단위 중 남은 날 ≤ 4(지난 것 포함)이거나
  작업중·리테이크이거나 계획 시작일이 온 것. 항목마다 `pace`, `beforePlan`, `planStarted`. 남은 날 순(마감 없음은 끝), 같으면 리테이크 → 작업중 → 받음.
  `late` = 지난 단위 수 + 자기 마감이 지난 컷 수. 날짜 경계는 하루 시작 설정을 따름.

### 비용 측정 (2026-11-27, 클라우드 컨테이너 · 테스트 모드)

- 작업 19,200건(작품 20 × 화 5 × 파트 4 × 컷 12 × 공정 4) · 묶음 1,600개: `partGroups` ≈ 150ms, 그중 SQL ≈ 90ms.
  실행 계획은 전부 인덱스 조회 + 정렬용 임시 B-tree 하나.
- 상세에만 필요한 값(테이크 · 작업시간 하위 쿼리)을 빼도 SQL ≈ 96ms로 그대로
  ⇒ **목록용 / 상세용 쿼리로 나눠도 얻는 게 없음.** 비용은 행 수(쌓이는 완료 이력)에 비례.
- 줄이는 길: ① 보기 목록에서 오래된 완료분을 빼는 범위 조건(예: 완료 후 N일 지난 묶음 제외)
  ② 읽기를 백그라운드 isolate 로(보고 13 제안). 실사용 규모(손에 든 일 수백 건)에선 둘 다 아직 불필요.

## 마감 차수 (v12, 유저 2026-11-28)

- 마감은 여러 번: 상담해서 늘리면 **1차 → 2차 …**. `due_revisions` 가 파트×공정 마감과 작업(컷 덮어쓰기·콘티) 마감의 차수를 전부 기록(날짜 · 만든 시각).
- **지금 마감 = 마지막 차수**. 기존 `part_stage_dues.due_at` · `tasks.due_at` 는 그 값을 그대로 들고 있어(스토어가 맞춰 둠) D-day · 신호 · 하루 몇 컷 · 달력이 전부 그대로 돈다.
- API(`DueTarget.part(partId, stageId)` / `DueTarget.task(taskId)`): `extendDue`(새 차수 — 마감을 눌러 바꿀 때) · `editDueRevision(n, 날짜)`(1차 자체 고치기 등) · `removeDueRevision(n)`(뒤 차수 번호 당김) · `dueRevisions`(리더에도).
  `setPartDue` / `setTaskDue` 는 **지금 차수 고치기**(없으면 1차 만들기), `setTaskDue(null)` · `clearPartDue` 는 차수 전부 삭제.
- 컷 자체 마감은 파트 차수를 잇는다: 파트 1차 뒤 컷 덮어쓰기 = 그 컷의 2차(`TaskRow.dueRevision`, `firstDueAt` = 파트 1차). `PartGroup.dueRevision` · `firstDueAt`.
- 기존 마감은 v12 에서 1차가 됨.
- 통계: `lateness`(제출 때 마감 = 그때 최신 차수) + `latenessFirst`(1차 기준) · `onTimeFirst`/`lateFirst` · `extensions`(연장 횟수→컷) · `extendedDays`(늘어난 작업일→컷).

## 대기 (v12, 유저 2026-11-28)

- 「작업 가능」은 **대기 하나로**(의존 규칙·착수 조건 없음). 상태 5단계와 별개 축 — 대기 중에도 상태는 그대로.
- 파트×공정에 걸면(`setPartWaiting(part, stage, waiting:, reason:, until:)`, 사유·예상일 선택) 그 컷 전부. 컷별 덮어쓰기(`setTaskWaiting` · 일괄 `setWaitingMany` 한 트랜잭션 · 파트 따르기로 되돌림 `followPartWaiting`) — 마감과 같은 패턴.
- **보유 = 열린 컷 중 대기 아닌 것**(`TaskRow.inHand`, `PartGroup.inHand`, 전체 `holding()` → `(inHand, waiting)`, 리더에도). 대기 수는 `PartGroup.waiting`.
- **하루 몇 컷엔 대기 컷도 넣는다**(마감은 그대로 — 해야 할 양). `paceFor` 는 바뀌지 않음.

## 상태 — 완료와 제출 합침 (v22, 유저 2026-11-28 · 이름 정정 2026-11-29)

- 상태는 넷: **받음 → 작업중 → 완료**, 리테이크는 완료 뒤에 돌아오는 것(`TaskStatus` 선언 순서도 이대로).
- **화면 이름 = 「완료」, 내부 이름 = `submitted`**(유저 2026-11-29: 완료는 컷이 끝날 때마다 누르고, 제작진행에 넘기는 「제출」은 모아서 한 번에 하는 일이라 따로 세지 않음).
  enum `TaskStatus.submitted` · DB 값 `'submitted'` · `submitted_at` 은 이행 비용을 피하려고 이름만 그대로 둠 — 뜻은 「완료」.
- `isOpen`(내 손 = 보유 = 하루 몇 컷이 세는 남은 컷) = 완료 아닌 것 · `isHanded`(「3/6」의 3) = 완료.
- `submitted_at` = 처음 완료한 때 = 통계 · 평소 속도 · 마감 지킴의 기준. `done_at` 열은 남아 있지만 읽지도 쓰지도 않음.
- 묶음 상태: 전부 완료 → 완료 · 리테이크 하나라도 → 리테이크 · 전부 받음 → 받음 · 그 밖 → 작업중. 다 완료한 묶음은 기본 목록에서 숨김(`includeDone: true` 로 포함).
- 마감 신호: 전부 완료 → `DueSubmitted` · 그 밖 D-n/지연.
- v22 이행: 옛 'done' 행 → 'submitted'(= 완료), 시각 = 옛 완료 시각(없으면 받은 시각), 그때 마감 = 지금 마감, 돌던 타이머는 멈춤.
- (v14~v21 에선 「완료」= 끝났지만 내 손, 「제출」= 넘김 의 두 상태였다 — 지난 기록.)

## 공정 이름 = 「작업/검수자」 (v14, 유저 2026-11-28 · `models/stage_names.dart`)

- 작업 축 = Anicel `LayerProcess`(**용지 뺌**): 콘티 · LO · 러프원 · 원화 · 동화 · 시아게.
  검수자 축 = Anicel `LayerRevise`: 연출 · 작감 · 총작감 · 감독 · 총감독 · 액션(액션작감) · 동검 · 셀검.
  작업마다 고를 수 있는 검수자는 Anicel `revisesFor` 그대로(콘티 = 감독·총감독, 동화 +동검, 시아게 +셀검, 나머지 6개).
- 저장 이름 = 한국어 약칭 `LO` · `LO/작감`(「수정」 없음). `stageLabelOf(name)` 가 (작업, 검수자) 또는 따로 공정(캐릭터디자인 · 리테이크)으로
  읽어 줌 → 화면은 Anicel 키(`layerProcess.*` · `layerRevise.*`)로 5개 언어 표시. 읽히지 않는 이름 = 유저가 친 이름, 그대로.
  고르기용 전체 목록 `allStageNames`.
- v14 이행: 옛 이름 → 새 이름(`legacyStageNames`: 「LO 작감 수정」→ `LO/작감` …, 「콘티 체크」→ `콘티/감독`)을 작품 공정 · 프리셋 · 역할에서 바꿈.
  기본 프리셋에 없던 것(동화 · 동화/동검 · 시아게 · 시아게/셀검 · 리테이크 · 캐릭터디자인)은 **끝에** 붙임 — 이미 복사된 작품 공정 순서는 그대로.
- 역할(직급) 추가: 동화 [동화] · 시아게 [시아게] · 캐릭터디자인 [캐릭터디자인]. 리테이크는 **역할에 묶지 않음**(유저 2026-11-28 — 체크박스로 직접).

## 라인(작업 탭) 편집

- `lanes()` = 라인 이름 목록(이름 없으면 null, 리더에도) · `addLane(name:)` → 새 번호 · `renameLane(i, name)` · `removeLane(i)`:
  그 라인에 고정한 막대는 풀리고 뒤 라인 고정 번호는 하나씩 당겨짐, 마지막 하나는 못 지움.
- 저장은 기존 설정(`parallel_lanes` · `lane_names`) 그대로 — 설정 화면의 병행 수는 이 API 로 대체.

## 빠짐(이관) (v13, 유저 2026-11-28)

- 작업자가 바뀌어 내가 안 하게 된 작업(컷×공정). 삭제(휴지통)와 별개, 상태 5단계와 별개 축. `tasks.handed_off_at`(빠진 시각) · `handed_off_note`(메모, 선택).
- `handOffPart(part, stage, note:)` → 그 파트×공정의 작업 id 들 · `handOff(ids, note:)` 한 트랜잭션 · `undoHandOff(ids)`.
- 빠지는 곳: `taskRows`/`partGroups`(→ today · signals · 달력 · 하루 몇 컷 · 보유), 평소 속도, 월 합계. `includeHandedOff: true` 로 다시 보임(`TaskRow.handedOff` · `handedOffNote`, 리더 `partGroups` 에도).
- 통계: **시간은 남김**(작업 시간 · 히트맵 · 공정·작품별 시간), **결과는 뺌**(넘김 · 완료 · 마감 준수 · 테이크 · 진행률 · 계획 동시 진행). `Stats.handedOff` = 범위 안에 빠진 작업 수.
- 같은 컷의 다른 공정 작업은 그대로.

## 타이머 = 작업 시간 기록 (유저 2026-11-27)

- 일시정지/시작 토글만 — 정지·리셋 없음. `WorkTimerStore.toggle(taskId:)`: 같은 작업이면 멈춤, 다른 작업이 돌고 있으면 그쪽을 멈추고 이 작업으로.
- 컷을 고르면 `selectionChanged(taskId, autoStart: settings.timerAutoStart)` — 이전 상태와 무관하게 설정값만 따름(같은 컷을 다시 고르면 도는 그대로, 선택 없음 = 멈춤).
- 누적: `workedOn(taskIds)`(리더에도) = 모든 구간 합 + 도는 구간은 지금까지. `TaskRow.worked` 도 같은 값. 도는 타이머 = `runningTimer()`.
- `submitted_at` 은 **첫 제출**만 기록(속도·통계가 컷을 한 번 셈). 리테이크 재제출은 그 테이크의 `retakes.submitted_at`.
- 제출(`setStatus(…, submitted)`)하면 그 작업에서 도는 타이머는 **멈춤**(대상 컷은 그대로).
- 손으로 고치기(「켜 두고 자 버렸다」): `intervalsOf(taskId)`(리더에도) = 그 작업의 구간 목록 · `WorkTimerStore.editInterval(id, start:, stop:)` ·
  `addInterval(taskId:, start:, stop:)` · `deleteInterval(id)`. 끝 < 시작 · 미래로 가는 구간 → `ArgumentError`,
  다른 구간과 겹침(도는 구간은 지금까지) → `IntervalOverlapException(otherId)`. 끝과 시작이 맞닿는 건 겹침 아님.
- 타이머 컷 바꾸기: `tasksBeside(taskId)`(리더에도) = 같은 화의 다른 살아 있는 작업(제출 포함, 표시 순서, 행에 파트가 있음). 다른 작품/화는 `works()` · `episodes()` · `taskRows`.

## 통계 (`stats(from, to, bucket)` — 리더에서)

`models/stats.dart` 의 `computeStats` 가 작업 사실 + 타이머 구간을 한 번에 접는다. 범위는 로컬 작업일(하루 시작 설정) `[from, to)`. 필터 `clientId` · `workId`(선택, 목록 공통 필터와 같은 범위 — 직전 기간에도 같이 적용, 작업 없는 타이머 시간은 빠짐).

| 항목 | 정의 |
|---|---|
| 기간 막대 (`periods`, 일·주(주 시작 설정)·월) | 넘김(첫 제출) · 완료 · 작업 시간 |
| 합계 (`total`) | 넘김 · 완료 · 작업 시간 · 컷당 평균 시간(넘긴 컷 중 시간 기록 있는 것, 작업 전체 시간) · 리테이크율 |
| 공정·작품·회사별 (`stages` · `works` · `clients`) | 위 합계와 같은 칸, 넘김 많은 순 |
| 마감 준수 (`lateness`) | 넘긴 컷: **제출 시각 vs 그때의 마감**(`tasks.submitted_due_at`, v11 — 첫 제출 때 기록, 나중에 마감을 고쳐도 안 바뀜). 작업일 차이 → 컷 수; 마감 시각을 넘기면 같은 날이어도 1, 안 넘기면 ≤0. 마감 없음 = `noDue` |
| 테이크 분포 (`takes`) | 넘긴 컷의 최고 테이크 → 컷 수 |
| 히트맵 (`heatmap[요일][시]`) | 작업 시간, 벽시계 기준 |
| 진행률 (`cuts` · `finished` · `progress`, 작품·회사·공정별) | 범위와 무관한 지금 상태: 살아 있는 컷 수 · 넘김/완료한 컷 수 |
| 지난 기간 대비 (`previous`) | 같은 길이 직전 범위의 같은 `Stats`(그 안의 `previous` 는 없음) |
| 공정별 속도 (`stagePaces`) | 기존 `stagePaces()` 를 같이 실음 |
| 동시 진행 (`days`) | 작업일마다 시간 기록한 묶음 수 · 계획 기간이 걸친 묶음 수, `lanes`(레인 수)와 비교 |

측정: 36,000 태스크 1년 범위 ≈ 0.5초 × 2(직전 기간 포함, 리더 isolate).

## 쓰기 API 메모

입력 화면용(쓰기는 메인 isolate 의 `CatalogueStore`, 목록 읽기는 리더):

| 할 일 | 쓰기 | 목록(리더) |
|---|---|---|
| 거래처 | `addClient(이름, color:)` | `clients()` · 검색 `searchClients(글자)` |
| 작품 등록 | `createWork(제목, clientId:, presetId:, color:)` | `works()` · 검색 `searchWorks(글자, clientId:)` · 프리셋 `presets()` |
| 화 | `addEpisode(작품, 번호, title:)` | `episodes(작품)` · 검색 `searchEpisodes(작품, 글자)`(번호·제목) |
| 파트 | `addPart(화, 라벨, plannedCutCount:)` · `renamePart` | `parts(화)`(살아 있는 컷 수 포함) |
| 컷 여러 개 | `parseCutNumbers(입력)` → `addCuts(화, 번호들, partId:, lengthMs:)`(이미 있는 번호는 건너뛰고 알려 줌) | `cuts(화)` |
| 컷 손보기 | `setCutsPart(컷들, 파트 또는 null)`(같은 화의 파트만) · `setCutLength` | `cuts(화, includeArchived:)` → `CutRow`(겸용 `sharedHeadCutId` · `sharedLabel`, 보관된 결번 `archived`) |
| 파트 × 공정 | `setPartDue` · `clearPartDue` · `setPartPlan(start:, end:)` | |
| 컷 × 공정 | `addTask` · `setTaskDue` · `setTaskPlan` · `setTaskRate` · `setStatus` / `setStatusMany` · `requestRetake` | |
| 쉬는 날 | `addDaysOff` · `removeDaysOff` | `daysOff`(스토어) |
| 거래처·작품·화 고치기 | `renameClient` · `setClientClosingDay` · `renameWork` · `setWorkClient` · `setWorkCurrency` · `renameEpisode(번호, title:)` | |
| 한 번에 등록 | `register`(controllers/registration.dart) — 화면 한 블록을 한 트랜잭션으로 | |
| 컷 대량 손보기 | 시작 번호 + 개수 `cutNumberRun(start:, count:, prefix:, width:)` → `addCuts` · 격자에서 고른 결번 `removeCutIds(컷들)`(보관) · 겸용 `linkSharedCuts(컷들)` / `unlinkSharedCut(컷)` · `renumberCuts({컷: 새 번호})`(맞바꾸기 가능) | |
| 역할 | `createRole` · `renameRole` · `setRoleStages` · `reorderRoles` · `deleteRole` | `roles()` |
| 번호 = 값 (v16) | 컷 · 화수 번호는 **값으로 저장**(`C012A` → `12A`, `#07` → `7`), 화면에는 지금 표기로만(`shownNumber`). 입력은 표기의 앞 글자(대소문자 무관)나 앞 글자 없이 · 앞 0 무시 · 꼬리 글자는 대문자(`storedNumber`, 스토어 `cutKey` · `_episodeKey`). 숫자로 못 읽는 이름(`BANK1` · `SP`)은 친 그대로. 중복 · 정렬 · 검색 · 겸용 라벨 · 휴지통 라벨 모두 값 기준, 표기를 바꾸면 모든 읽기가 바로 새 표기 | — |
| 컷 · 화수 표기 (v15) | **문서 설정 하나씩**(작품별 없음): `settings.cutStyle`(기본 `C`·3) · `settings.episodeStyle`(기본 `#`·2), 자릿수 1~8 · 입력 숫자 → `formatCutNumber(1, 표기)` = `C001` · `formatEpisodeNumber(7, 표기)` = `#07` · 표시 함수 `formatCutNumber` · `formatEpisodeNumber`(models/number_style.dart) | `numberStyles()` |
| 작품의 공정 목록 | `addStage(작품, 이름, beforeStageId:)` · `renameStage` · `reorderStages(작품, 전체 id 순서)` · 숨김 = `archive(stage)` | `stages(작품)` |
| 보관(지우기) · 되살리기 | `archive(종류, id)` · `restore(종류, id)` — 작품·화·파트·컷·콘티·작업·공정 | `archived()`(휴지통, 최근 순) |

보관 규칙: 위가 보관되면 아래가 모두 보기에서 빠진다(뷰 `live_tasks`) — 아래 행은 손대지 않으므로 되살리면 그대로 돌아온다.
월 합계·평소 속도도 보관된 것은 세지 않는다. 공정 숨김만 예외: 선택지에서 빠질 뿐 그 공정의 작업은 계속 보인다.
되살릴 자리를 이미 다른 것이 쓰고 있으면(같은 컷 번호를 새로 만든 경우 등) `StateError`.

검색(등록 화면): 이름 일부가 들어 있으면 찾음(대소문자 무시, `%` `_` 도 글자 그대로). 거래처·작품은 **최근 쓴 순**
(그 작품 작업의 가장 최근 받음·제출·완료, 없으면 만든 날), 화는 번호 순. 빈 글자 = 전체.

컷 번호 입력(`parseCutNumbers`): 쉼표·`、`·공백으로 나눔. 범위는 `~` `〜` `–` `—` `..`(`C100~C110`, `C100~110`, 앞자리 0 유지).
**하이픈 `-` 은 범위가 아니라 겸용 컷 번호 하나**(`C012-014`). 분할 `C012A` 는 그대로. 거꾸로 된 범위·3000개 넘는 범위·접두어가
다른 범위는 오류 목록으로.

컷 1500개(극장판) 측정: 만들기 ≈ 30ms · 한 공정 작업 1500개 ≈ 20ms · 목록 읽기 ≈ 30ms(컨테이너 테스트 모드).

작업시간: `workTime(from:, to:)`(날마다 · 공정 / 작품 / 거래처로 나눔) · `workDay(day:)`(하루의 구간과 카드별 합). 하루 시작 설정 적용, 도는 타이머 포함.

- 일괄 상태 변경 `setStatusMany(작업 id 목록, 상태)` — 한 트랜잭션, 하나라도 실패하면 전부 그대로.
  화면은 「선택(여러 개) → 동작」 방식(유저 결정).

## 나중에 (기록만, 구현 안 함)

- **구속 계약** — 보수를 다루지 않으므로(v28) 해당 없음.
  넣게 되면 작품(또는 계약)에 「월정액」을 두고 월 합계에 더하는 식이 될 것.

## 남은 질문

(없음)

정해진 것(위험): 「계획 끝 > 마감」(`slackDays < 0`)만 위험으로 본다. 속도 예측은 나중에.

정해진 것(하루 몇 컷): 남은 날은 계획 시작일(오늘보다 뒤면)부터 · 끝은 내 계획 끝(없으면 마감) ·
쉬는 요일 기본 토·일 + 쉬는 날 표 · 계획이 시작된 일은 끝이 지나도 「오늘」에 남김.


정해진 것(입력·보관): 컷 번호는 `~` 가 범위, 하이픈은 겸용 · 분할 컷 범위는 필요할 때 추가 ·
보관 = 삭제(휴지통)라서 월 합계에서도 뺀다.


정해진 것(v9): 착수일 기본 = 등록한 날 · 실 작업 기간이 비면 제작 기간으로 하루 몇 컷 계산 · 드래그 순서가 있을 때 새 묶음은 맨 뒤.
정해진 것(v14, 유저 2026-11-28): 리테이크 공정은 역할에 묶지 않음(체크박스로 직접) · 「콘티 체크」→ `콘티/감독`(유저 확정).
정해진 것(v16, 유저 2026-11-28): 표기 = 표시만 — 번호는 값으로 저장. 꼬리 글자는 대문자로 통일(`c12a` = `12A`, 유저 확정). 이행: 문서 표기의 앞 글자(또는 없음) + 숫자 + 글자면 값으로,
못 읽으면 그대로; 한 화(작품) 안에서 두 살아 있는 이름이 같은 값이 되면(`C1` · `C001`) 둘 다 그대로(휴지통 것은 살아 있는 값과 겹치면 그대로).
감독 = 콘티/감독 · LO/감독 · 원화/감독, 총감독 = 콘티/총감독 · LO/총감독 · 원화/총감독(Anicel 에서 LO · 원화도 두 검수자를 고를 수 있음).
정해진 것(v15, 유저 2026-11-28): 컷 표기 · 화수 표기는 문서 설정 하나씩(따로). 작품별 컷 형식(`cut_prefix` · `cut_digits`)은 지움 —
이행: 작품들이 가장 많이 쓴 형식(같으면 가장 최근 작품 것)이 기본(C · 3)과 다르면 그걸 문서 설정으로, 아니면 기본값.
역할 추가: 감독[콘티/감독] · 총감독[콘티/총감독] · 액션작감[LO/액션 · 원화/액션] · 동화검사[동화/동검] · 셀검사[시아게/셀검] · 러프원[러프원]. 리테이크는 역할에 안 묶음.

## 겸용 컷 (v10)

유저: 「컷 길이는 각각 독립적」 ⇒ 겸용은 컷을 합치지 않고 **링크**한다(`cuts.shared_with` → 그 묶음의 첫 컷). 컷마다 자기 행 · 길이 ·
작업 · 길이가 그대로이고, 보기에서는 `TaskRow.sharedLabel`(`C012-014`)로 함께 보인다. 첫 컷이 빠지면
다음 컷이 묶음을 이끌고, 하나만 남으면 묶음이 풀린다. (이전의 `mergeCuts` — 하나만 남기고 나머지 보관 — 는 지웠다.)

**셈 (유저 2026-11-28 결정 변경 — 「보이는 것·진행은 한 컷, 돈은 각각」)**: 같은 공정의 겸용 묶음은 진행에서 **1컷**이다 —
카드 컷 수 · 진행(done/total) · 남은 컷(toSubmit) · 보유 · 대기 · Pace(남은 컷 · 평소 속도 · 최근 평균) · 오늘 · 신호 · 통계의 컷 수/처리량.
판정은 `TaskRow.unitKey` 하나(SQL 집계는 같은 키 `unitKeySql`), 세기는 `unitCount`. 작업 시간은 **각 컷**
— 통계에서 컷 수 = 1, 시간 = 각각. 상태 바꾸기(`setStatus` · `setStatusMany`)는 묶음 안 한 컷을 바꾸면 같은 공정의 묶음 전체가 같이 바뀐다.
리테이크도 **묶음째**(유저 2026-11-28 「전부 묶음째」): `requestRetake` 를 한 컷에 하면 같은 공정 묶음의 살아 있는 컷 모두에 다음 회차가 붙는다.
(이전 결정 「겸용은 다른 컷 취급, 단가도 2컷, 컷 수도 안 줄어듦 · 상태는 컷마다 따로」는 이것으로 교체.)

## 역할 프리셋 (v10)

유저: 「등록할 때 원화 · 작감 같은 역할을 고르고, 고르는 게 프리셋 적용. 실제로 등록하는 건 공정 기준.」
- **역할 = 직급만**(유저): 원화(LO · 원화) · 연출(LO 연출 수정 · 원화 연출 수정) · 작감(LO 작감 수정 · 원화 작감 수정) ·
  총작감(LO 총작감 수정 · 원화 총작감 수정) · 콘티(콘티). 이름은 한국어. 「LO만」 같은 건 역할이 아니라 공정 체크로 고른다 —
  역할은 체크 묶음의 바로가기일 뿐.
- 공정 프리셋은 「기본」 하나만, 화면에서 감춤(유저) — 작품 공정 목록 = 전체 공정.
- 등록 화면에서 역할을 누르면 그 공정들이 체크된다. 작품의 공정 목록은 전체 공정 하나(「기본」 공정 프리셋에서 복사)로 두고, 역할은 그중
  어느 것을 내가 맡는지만 고른다 — 작품에 없는 공정 이름이면 작품 목록 끝에 추가.

### 화면 이름 = 키 (v24, 2026-11-29)

- 앱이 심은 역할 14개와 공정 프리셋 「기본」은 `seed_key` 를 가진다 → 화면은 저장 이름(한국어)이 아니라 **키를 언어 표로** 보여 준다.
- 키 = 공정 축 id(`models/stage_names.dart`): 원화 `key` · 연출 `direction` · 작감 `animation-director` · 총작감 `chief-animation-director` ·
  콘티 `conte` · 동화 `inbetween` · 시아게 `finish` · 캐릭터디자인 `character-design` · 감독 `director` · 총감독 `chief-director` ·
  액션작감 `action-animation-director` · 동화검사 `inbetween-check` · 셀검사 `cell-check` · 러프원 `rough-key`. 프리셋 「기본」 = `basic`.
- `renameRole` · `renamePreset` = 유저가 정한 이름 → 키를 지움, 그 뒤로는 저장 이름 그대로. 새로 만든 역할·프리셋은 키 없음.
- 읽기: `roles()` → `RoleRow`(id · name · seedKey · stages), `presets()` → `PresetRow`(id · name · seedKey · isDefault).
- 이행: v24 가 심은 이름과 같은 행에 키를 붙임(유저가 같은 이름으로 만든 행도 키를 받음 — 파일로는 구별 불가, 보이는 뜻은 같음).

## 작업 시간 카드 (유저 2026-11-30)

- `workTime(from:, to:)` → `WorkTime`: 작업일 `[from, to)` 의 **모든 날**(빈 날 포함) × 나눔 기준 셋(`WorkTimeBy.stage · work · client`)을 한 번에 —
  보기 전환은 다시 읽지 않음. `days[i].total` · `days[i].split(by)`(키 → Duration) · `keys(by)`(`WorkTimeKey`: id · label · color · total, 시간 많은 순) · `total` · `goal`.
  키 id: `stage:<공정 이름>` · `work:<id>` · `client:<id>` · `none`(작업 없는 타이머 시간, 거래처 기준에선 거래처 없는 작품도).
  날마다 `kind`(`WorkDayKind` plain · rest · off · holiday — 차트 `DayKind` 와 같은 규칙: 쉬는 날 > 공휴일 > 쉬는 요일, 공휴일은 문서가 보일 때만) · `holiday`(이름).
  쌓는 막대용 `workTime.parts(day, by)` → `[(key, worked)]`(범례 순서 그대로). 작품 키의 `color` = 작품 색 → 없으면 그 작품 거래처 색 → 없으면 null(UI 배정) — 아래 「작품 색」.
- 하루 경계 = 설정 「하루 시작」(`dayRange` — 대시보드 「오늘」과 같은 함수). 하루 시작 계산은 models/catalogue.dart 한 곳(`workDayStart` · `workDayOf` · `dayRange`) — 밖에서 `+ Duration(minutes: dayStart)` 를 직접 쓰면 래칫이 잡음. 그 시각을 넘는 구간은 `splitByWorkDay` 로 날짜마다 쪼갬.
  작업일의 이름 = **시작한 날짜**(토 02:00 은 금요일 작업일) — 쉬는 날 · 공휴일의 날짜와 같은 달력 날짜라 그대로 맞춰 씀.
  합 = `stats(from, to).total.worked`(테스트). 도는 타이머는 지금까지.
- `workDay(day:)` → `WorkDayDetail`: 그 작업일의 `start`·`end`(하루 시작부터 24시간), `stretches`(잘린 구간 — 시작·끝·running · 카드 key · 컷/항목 이름 ·
  공정 · 작품 · 화 · 거래처·색), `cards`(카드별 합, 많은 순 · 작업 없는 시간은 맨 뒤 `card: null`), `total`.
- 하루 목표: 문서 설정 `daily_goal_minutes`(`settings.dailyGoalMinutes`, 분 · 기본 없음 · null 로 지움) — 「하루 시작」과 같은 곳(일의 규칙 = 문서). undo 는 다른 쓰기와 같이.
- 필터: `workTime(from:, to:, clientId:, workId:)` · `workDay(day:, clientId:, workId:)` — `stats` 와 같은 인자 · 같은 뜻.
  걸리면 그 거래처/작품의 **살아 있는 작업** 시간만(작업 없는 타이머 시간 · 보관한 작업은 빠짐), 날은 그대로 전부. 합 = 같은 필터의 `stats().total.worked`(테스트).
- 예시 데이터(`fillSample`): 어제까지 13일의 타이머 기록(공정 · 작품 · 거래처 섞임, 하루 시작을 넘는 밤 구간 하나, 작업 없는 30분, 5일 전 = 쉬는 날 · 기록 없음).
  `WorkTimerStore.addInterval` 로 넣고, 이미 기록이 있는 자리는 건너뜀. 오늘은 비워 둠. 테스트의 `sampleCatalogue(now)` 는 기본으로 뺌(`timer: true` 로 켬).
- 리더: `reader.workTime` · `reader.workDay` — 답 기억(`ReadMemo`) 대상(필터마다 따로). 12개월 · 구간 5천 = 98ms(벤치), 하루 = 1ms.

## 작품 색 (v27, 유저 2026-11-30)

- `works.color`(ARGB, null = 안 정함 — 정해도 되고 안 정해도 됨). 회사 색과 같은 길.
- 쓰기: `createWork(..., color:)` · `setWorkColor(workId, color)`(null = 지움). **불투명 ARGB 만**(`0xFF000000`–`0xFFFFFFFF`), 아니면 `ArgumentError`. 실행 취소 한 단계.
- 읽기: `works()`/`searchWorks` 행(`WorkRow.color`) · `TaskRow.workColor` · `PartGroup.workColor` · `StatsFact`/`StatsNode.workColor`(작품 층부터 아래, 거래처 층은 null) · 통계 줄 `Stats.works[i].workColor`/`.clientColor` · `Stats.clients[i].clientColor`(`StatsSlice` — 공정 줄 · 합계는 null) · `WorkStretch.workColor`.
  어디서나 `clientColor` 는 그대로 따로 실림 — 무엇을 쓸지는 화면이 고름.
- 작업 시간만 합쳐서 줌: `keys(WorkTimeBy.work)` 의 `color` = 작품 색 ?? 거래처 색 ?? null.

## 신 (v26, 유저 2026-11-29)

- 신마다 컷 번호가 1부터인 작품만 켬: `works.scenes`(작품 설정 — 한 번 켜면 그 작품의 모든 화) · `workUsesScenes` / `setWorkUsesScenes`.
- 컷 = **(신, 번호)**: `cuts.scene`(NULL = 신 없음). 값 저장은 번호와 같은 규칙(`storedScene`: `S1` · `s01` · `1` → `1`, `S12a` → `12A`).
  살아 있는 컷 유일 인덱스가 (화, 신, 번호). 신 없는 작품은 전과 완전히 같음.
- 표기 `S1 C001`(`cutShown`) — `TaskRow.cutNumber` · 겸용 라벨(`S1 C004-005`) · 범위(`S1 C001~S1 C003`) · 통계 잎 이름이 모두 이걸 씀.
  따로 필요하면 `TaskRow.scene` · `CutRow.scene`(저장값).
- 순서: 화 안에서 신 → 번호(`cutSortKeyIn`).
- 등록: 신 블록마다 `CutDraft(scene: 'S1', start:, count:)` 하나 — `register` 를 블록마다 부름(결번 · 이름 바꾸기 · 겸용은 블록 안에서).
  `registrationPreview` · 재사용/충돌 판정 · `addCuts(scene:)` · `addCut(scene:)` · `removeCuts(scene:)` · 카드 `addCutsToUnit(scene:)` 모두 (신, 번호) 기준.
- 관계: 파트는 신과 따로(한 파트에 여러 신 가능). 겸용은 store 가 막지 않음 — 다른 신끼리 묶으면 라벨이 `S1 C004-S2 C001` 로 길어짐(UI 가 같은 신만 권장).

## 컷 아닌 일 = 항목 (v25, 유저 2026-11-29)

- 콘티(화당 **한 건 이상** — A파트 콘티 · B파트 콘티) · 캐릭터디자인(캐릭터마다)처럼 컷 단위가 아닌 일은 **항목**(`items`):
  id · episode_id · **stage_id**(항목은 한 공정 것 — 같은 캐릭터를 두 공정에서 하면 항목 둘, 유저) · label · sort_key · archived_at.
  일은 그 항목의 task(`tasks.item_id`, 컷 task 와 같은 일생 — 상태 · 마감 차수 · 타이머 · 리테이크 · 통계).
- 공정 종류 `work_stages.kind` = `cut` | `item`(`StageKind`). 만들 때 이름으로 기본값(`defaultStageKind`: 콘티 · 캐릭터디자인 → item),
  `setStageKind` 로 바꿈 · 읽기 `stageKinds(작품)`. 「화 단위」 공정은 따로 두지 않음 — 항목 1건 자동은 등록 화면의 기본값일 뿐(같은 길, 사본 없음).
- 카드 = **화 × 공정** `items:<화>:<공정>`(`GroupKind.items`), 항목 n개 · 진행 = 완료 항목 수. 날짜는 파트 없는 컷 카드처럼 task 마다,
  카드는 가장 이른 마감/착수. 카드 구간 · 이벤트는 (episode_id, stage_id) 행 — 파트 없는 컷 카드와 같은 자리.
  제출한 항목도 카드에 열린 항목이 있으면 목록에 남음(컷과 같음). 카드 안 행 이름 `PartGroup.itemLabels` · `TaskRow.itemLabel`.
- 쓰기: `addItem(화, 공정, 이름)`(그 화 × 공정 끝에) · `addTask(공정, itemId:)` · 읽기 `items(화, 공정)`(id · label · hasWork).
  등록: `registerItems(store, ItemDraft(workId, episodeId, stage: 공정 이름, items: [ItemEntry(이름, memo?)], kickoffAt?, dueAt?))` →
  항목마다 메모(`tasks.note` → `TaskRow.note`, `setTaskNote`)를 등록 화면에서(유저 2026-11-29). 콘티 나누기는 이름만 자유(따로 모델 없음).
  →
  `Registered`(tasks · skipped). 일이 이미 있는 이름 · 목록 안 중복은 건너뜀, 일 없는 기존 항목은 재사용. 공정이 없으면 item 공정으로 만듦.
- 이행 v25: `storyboards` → `items`, `tasks.storyboard_id` → `item_id`. 항목의 공정 = 그 task 의 공정(여러 공정에 task 가 있던 콘티는 공정마다 항목 복사).
  콘티 · 캐릭터디자인 · 항목이 있는 공정은 kind=item. 카드 키 `storyboard:<task>` → `items:<화>:<공정>`(핀 · 순서 — 겹치면 첫 핀 · 앞 순서),
  콘티 task 의 자기 구간 → 카드 구간. `ArchiveKind.storyboard` → `item`.

## 공정 프리셋 초안 (지난 안 — 역할 프리셋으로 대체됨)

역할·작품 형태별 후보. 이름·구성은 추측이므로 유저가 고치거나 지운 것만 넣는다.

| 프리셋 | 공정 |
|---|---|
| 원화맨 | LO · 원화 |
| 원화맨(LO만) | LO |
| 원화맨(원화만, 타인 LO) | 원화 |
| 2원 | 2원 |
| 작감 | LO 작감 수정 · 원화 작감 수정 |
| 총작감 | LO 총작감 수정 · 원화 총작감 수정 |
| 연출 | 콘티 체크 · LO 연출 수정 · 원화 연출 수정 |
| 콘티 | 콘티 |
| 동화 | 동화 · 동화 체크 |
| 전체(지금 「기본」) | 콘티 · 콘티 체크 · LO · LO 연출/작감/총작감 수정 · 원화 · 원화 연출/작감/총작감 수정 |



정해진 것(v10): 공정 프리셋 「기본」 하나 · 겸용 컷은 진행 1컷 · 돈 각각 · 상태는 묶음째(2026-11-28 변경) · 역할 = 직급 5개 · 컷 번호 형식은 작품별(기본 C · 3) — v15 에서 문서 설정 하나로 바뀜.

## 회사 색 · 공정 색 · 이벤트 · 남은 컷 (v17, 유저 2026-11-28)

- 회사 색: `clients.color`(ARGB, null = 기본 회색). `addClient(name, color:)` · `setClientColor(id, color)` · `clients()`/`searchClients` 행(`ClientRow`)에 `color`.
  `TaskRow`/`PartStageRow` 에 `clientName` · `clientColor`(작품의 회사).
- 공정 색: `stageColorOf(name)` 하나(models/stage_names.dart). 검수 공정은 **검수자 색**(`LO/작감` = `원화/작감` = 작감 색), 아니면 작업 색,
  캐릭터디자인 · 리테이크는 따로. 값 = Anicel `layer_mark_palette.dart` 크림 열. 액션 · 동검 · 셀검 · 캐릭터디자인 · 리테이크는 **제안값**(Anicel 에 없음).
  유저가 친 공정 = null(기본색). 나중 공정 편집(기본 공정 숨기기 · 유저 공정 추가·편집) 때 유저 색은 이 함수가 먼저 찾게 하면 됨.
- 이벤트: `events(id, episode_id NULL 가능, day 'YYYY-MM-DD'(현지 날짜), time_min NULL=하루 종일, title, note)`.
  `addEvent` · `updateEvent`(전부 다시 씀) · `deleteEvent` · `events(from:, to:)`(리더에도) = 화별로 묶은 목록(null 키 = 화 없는 이벤트),
  날짜 → 하루 종일 먼저 → 시각 순. 보관된 화·작품의 이벤트는 빠짐. 화 없는 이벤트를 둘지는 유저 확인 전(둘 다 받음).
- 남은 컷: `PartStageRow.toSubmit` = 아직 제출 안 한 컷(완료 포함) — 타임라인 행 오른쪽 숫자.
- 예시 데이터: `fillSample(store, now, lang:)`(services/sample_data.dart) — 웹 첫 화면 「예시 데이터 넣기」와 테스트(`test/support/sample_catalogue.dart` 는 이걸 부르기만)가 같은 하나를 씀.
  작품 5 · 카드 11장(콘티 · 캐릭터디자인 항목 카드 포함, 받은 날이 달라 5라인에 넘침 없이 놓임 — 사이트 샷의 계획 기간이 더해지면 넘침 1개). 이름(거래처 · 작품 · 극장판 화 · 콘티 · 캐릭터 항목 · 이벤트)은 언어별(유저 2026-12-02) — 표는 `sampleWords` 한 곳, 모두 가상. 숫자 · 날짜 · 구조는 언어마다 같음(`test/sample_words_test.dart`). 공정 이름은 시드 그대로(화면이 번역). 앱은 지금 화면 언어(`Lang.choice`)로 넣음.

## 공휴일 (유저 2026-11-28, 오프라인 · `models/holidays.dart`)

- `holidaysOf(country, year)` → (날짜, 그 나라 말 이름). 나라: **일본(기본)** · 한국 · 프랑스 · 중국 · 없음. `holidayTest(country)` = 날짜 판정(해마다 한 번 계산).
- 일본: 법 규칙(고정일 · 해피먼데이 · 춘분/추분 공식 — 2000~2099 천문 계산과 대조 · 振替休日 · 国民の休日) + 특례년 표(2019 즉위 · 2020/2021 올림픽). 2000년부터.
- 한국 · 중국: 양력 휴일은 규칙, 음력 명절(설날 · 부처님오신날 · 추석 / 春节 · 端午 · 中秋)과 清明은 **2020~2040 표**
  (Meeus 삭 · 태양 황경으로 KST/CST 계산해 공표 날짜와 대조). 표 밖은 양력 휴일만. 한국 대체공휴일은 법 적용 연도대로(설·추석 · 어린이날 2014~,
  광복·개천·한글 2021~, 삼일절 2022~, 부처님·성탄 2023~), 임시공휴일 · 선거일은 없음. 중국은 법정 휴일만(调休 없음, 春节 2025~ 4일 · 劳动节 2025~ 2일).
- 프랑스: 고정일 + 부활절 월요일 · 승천일 · 성령강림 월요일(그레고리력 부활절).
- 작업 규칙(문서 settings): `holidayCountry`(기본 JP) · `showHolidays`(기본 켬) · `restOnHolidays`(기본 끔).
  쉬는 날 판정은 `isRestDay`(쉬는 요일 · 쉬는 날 · 공휴일) **하나** — `paceFor` · `workDaysBetween` 이 모두 이걸 씀. 스토어 `_restHoliday()` 가 설정대로 넘김.
- 보기용: `holidays(from:, to:)`(스토어 · 리더) = 설정 나라의 그 기간 공휴일(표시 여부는 `showHolidays` 로 UI 가 판단).

## 라인 · 행 순서는 저절로 안 바뀜 (유저 2026-11-28 버그)

- 규칙: 작업 탭 라인과 타임라인 행 순서는 **유저가 옮길 때나 「자동 정렬」 때만** 바뀜. 날짜 · 길이를 고쳐도 그대로.
- `holdPlaces()`: 지금 보이는 대로 굳힘 — 핀 없는 막대는 지금 라인에 핀, 순서 없는 묶음은 저장 순서 끝에(보이는 순서대로).
  날짜를 바꾸는 쓰기(마감 · 차수 · 착수 · 계획 · `setPartSchedule`)가 **바꾸기 직전에** 스스로 부름(바깥 트랜잭션당 한 번).
  그래서 새 일은 처음 나타날 때 빈 라인 / 목록 끝에 놓이고, 그다음부터 굳음.
- **겹치면 넘침**(유저 2026-12-01, 앞의 「겹쳐도 그대로 + `overlapping` 표시」를 대체 — `overlapping` 은 없앰): 한 라인에서 두 막대가 같은 날을 나눠 쓰지 않음.
  - 쓰기 때: 날짜를 바꾼 막대(늘림 · 옮김 · 새 스팬 · 착수/마감 수정)가 자기 라인의 다른 막대와 겹치게 되면 **바꾼 막대**의 핀을 넘침(`overflowPin` = 2^30, 라인 수와 무관)으로 — 같은 쓰기 안이라 되돌리기 한 단계.
    한 쓰기에서 둘 다 바뀌었으면 시작이 늦은 쪽. 다른 빈 라인으로는 안 감.
  - `pinLane` 으로 겹치는 자리에 놓으면 **놓은 막대**가 넘침. 라인 수 이상의 줄에 놓으면 넘침 핀.
  - 넘침에 간 막대는 다시 줄여도, 상대가 비켜도 **넘침에 그대로**(막대는 저절로 안 움직임) — 라인에 끌어 놓을 때(`pinLane`)만 돌아옴.
  - 배치 규칙(`layoutLanes(…, moved:)`): 핀 막대가 자기 라인에 자리가 없으면 넘침 줄로. 먼저 놓는 순서 = `moved` 아닌 것 → `moved`, 각각 시작 이른 순.
  - 옛 규칙으로 저장된 겹친 핀: 이행 없음 — 열면 배치 규칙대로 시작 늦은 쪽이 넘침 줄에 보이고, 다음 날짜 쓰기 때 그대로 넘침 핀으로 굳음.
  - `addLane` 은 라인 수 이상의 옛 핀을 넘침 핀으로 바꿔 둠(새 라인으로 끌려 들어가지 않게), `removeLane` 은 넘침 핀을 안 건드림. `holdPlaces` 도 넘침 줄의 막대를 넘침 핀으로 굳힘.
- 「자동 정렬」: 라인 = `clearLanePins()`, 순서 = `clearGroupOrder()` — 모두 새로 배치되고 다음 날짜 수정 때 다시 굳음.
- 예시 데이터는 넣은 뒤 두 가지를 비워 「자동 정렬」 상태로 보임.
- 비용(작업 2만 건 벤치): 날짜 쓰기가 이어지면 48ms(건드린 작품만 다시 읽고 나머지 막대는 앞 쓰기 것을 씀 — `revision` 이 그대로일 때),
  다른 쓰기(상태 · 타이머 …) 뒤 첫 날짜 쓰기는 전체 읽기 한 번 ≈380ms(겹침을 보려면 모든 막대의 날짜가 필요). 겹침 규칙 전에는 31ms 였음.

## 쉬는 날 = 전역 이벤트 (v18, 유저 2026-11-28)

- 화 없는 이벤트(`episode_id` NULL) = **전역 이벤트**(확정). 그중 `rest` 인 것이 「쉬는 날」. 화에 매단 이벤트는 rest 불가(ArgumentError).
- `days_off` 테이블 · API(`addDaysOff` · `removeDaysOff` · `daysOff`) 삭제. v18 이 기존 기간을 **날마다 하나씩** rest 이벤트로 옮김(메모 → 제목, 없으면 빈 제목 — UI 가 기본 이름).
- 쓰기: `addRestDays(start, end:, title:)`(하루씩 이벤트, id 목록) · 지우기는 `deleteEvent(id)` · 일반 `addEvent(rest: true)` 도 됨.
- 읽기: `restDays(from:)` · `events(from:, to:)` 의 null 키 + `EventRow.rest`.
- 판정: `isRestDay` 의 `daysOff` = rest 이벤트 날짜(정기 쉬는 요일 · 공휴일과 함께, 함수 하나 그대로).
- 타이머 대상 기억(유저 2026-11-28): 문서 settings `timer_target`. `setTimerTarget(id?)` · `timerTarget()`(스토어 · 리더) — 지워졌거나(보관) · 빠짐 · 제출된 작업이면 null 로 읽힘.

## 카드 보관 · 완전 삭제 (유저 2026-11-28, 스키마 변경 없음)

선택 단위 = 선택 도구가 고른 task 들(카드 = 파트×공정 묶음의 task).

- **보관** `archiveTasks(ids)` / `restoreTasks(ids)`: 기존 `tasks.archived_at` 그대로. 보관된 task 는 `live_tasks` 판정 하나로
  모든 뷰·통계·Pace·타이머 대상에서 빠진다. `partGroups(includeArchived: true)` 는 보관된 task 도 묶음으로 읽고
  행에 `archived`, 묶음에 `archived`(전부 보관일 때) 표시. 되돌릴 때 같은 컷×공정에 살아 있는 task 가 생겼으면 `StateError`, 전부 안 됨.
- **완전 삭제** `deleteTasks(ids)`, 한 트랜잭션:
  - 그 task 의 타이머 구간 · 리테이크 · 마감 회차 · timerTarget.
  - task 가 하나도 안 남은 묶음(파트×공정 등)의 마감 · 회차 · 예정 · 킥오프 · 대기 · 라인 핀 · 순서.
  - task 가 없는 컷 → 컷 삭제(겸용 표시 `shared_with` 는 풀림) → 컷 없는 파트 → 컷·콘티 없는 화(요율 · 이벤트 함께)
    → 화 없는 작품(공정 함께). **회사는 남김.** 보관된 task 도 task 로 친다 — 하나라도 남으면 그 컷은 남는다.
  - 다른 카드는 자리를 지킨다(바꾸기 전 `holdPlaces`).
- **확인창 요약** `deletionSummary(ids)` → `(tasks, cuts, episodes, works, timerMinutes)`. 삭제와 같은 계획(`_DeletionPlan`)을 읽으므로
  확인창 숫자 = 실제로 지워지는 것.

## 실행 취소 · 다시 실행 (유저 2026-11-28, `services/undo_history.dart`, 스키마 변경 없음)

- **방식**: sqlite.org 「Automatic Undo/Redo」. 문서 테이블마다 TEMP 트리거(INSERT/UPDATE/DELETE)가 **이 기기의 변경 기록**
  `local_changes`(seq · 표 · i/u/d · 전후 rowid · 전후 행 JSON · 시각 `local_now()`)에 한 행씩 적는다 — 되돌리기와 (다음 단계)
  여러 기기 합치기가 같이 쓰는 기록 하나(유저 2026-12-02). 되돌릴 때 전 이미지로 행을 다시 씀(`json_extract`).
  순수 SQL 이라 기기 SQLite 와 웹 WASM 이 같다(session 확장은 WASM 빌드에 없음).
- **이 기기 전용 표** `local_*`(`local_changes` · 번호 `local_seq` — 번호는 재사용 안 함): 작업 DB 에 편집과 같은 트랜잭션으로.
  문서가 아님 — `tableNames` 에서 빠지고, 내보내기(VACUUM INTO 뒤 out 파일에서 DROP + VACUUM)·`copyAllRows`·
  가져오기에서 빠지며, 쓰기 신호는 `documentUpdates`(dirty · 리더 세대)만 듣는다. 래칫: `updatesSync` · 표 목록은 한 곳.
- **보관 · 정리**(v29 와 함께): 기록은 문서에 아직 없는 동안(`local_sync.synced` 이후) 남고 재시작을 넘는다. 저장이 성공하면
  `markSynced` → 되돌리기 단계가 쓰지 않는 것은 지움. 문서가 지정 안 됨(무제 · 웹) = `syncing` 꺼짐 → 되돌리기 몫만.
  되돌리기한 단계의 행도 동기화 전엔 남김(되돌림 자체가 변경). 문서 통째 교체 = 기록 비움(새 기준).

## 여러 기기 (유저 2026-12-02, v29)

- **`changed_at`**: 모든 문서 표의 열. 편집 때가 아니라 **저장 때** 그 저장에 든 기록의 행만 마지막 변경 시각으로 찍음
  (`UndoHistory.stamp` — 기록·되돌리기에 안 잡힘). 안 바뀐 행은 0바이트. 합치기에서 「같은 칸을 둘 다 고침」의 시각 비교용.
- **`devices`**: 기기당 한 행(id · 이름 · 플랫폼 · 마지막 편집 · 마지막 저장), 저장 때 덮어씀, 90일 저장 없는 기기 행은 지움.
  기기 id 는 세션 상태(document.json)에 한 번 만든 무작위 값. 되돌리기 대상 아님.
- 숫자(벤치, 20k 태스크 문서 3.1MB): 내보내기 33ms → 기록 표 빼기(DROP + VACUUM) 포함 53ms. 1,000 행 찍기 +4KB,
  모든 행 찍힘(최악) +244KB(+8%).
- **합치기** `rebaseOnto(db, remotePath:, localPath:)`(services/document_merge.dart — 문서 모양은 document_shape.dart, 변경 모으기는 row_changes.dart): 행이 원격판으로 바뀌고, 기록의 변경을 행마다
  모아(처음 이미지 = 이 기기가 알던 값, 마지막 = 지금 값, 칸마다 마지막 시각) 그 위에 다시 씀 — 다시 쓴 것은 기록에 남아
  「이 기기가 원격판에 더한 것」이 됨(그래서 다시 해도 같고, 실패 후 재시도도 같은 기록으로). 한 세이브포인트: 실패하면 그대로.
  | 경우 | 결과 |
  |---|---|
  | 여기서만 고친 칸 | 여기 값 |
  | 둘 다 고친 칸 | 늦은 쪽(기록 시각 vs 원격 행 `changed_at`) |
  | 저기서 지움 · 여기서 고침 | 살림 + 매달린 부모를 이 기기 판(`localPath`)에서 |
  | 여기서 지움 · 저기서 고침/아래 새 행 | 남김 |
  | 여기서 만든 행의 id 가 저기 다른 행 | 새 id, 외래키·카드 키 글자(`textColumns` 의 id 칸)도 따라감 |
  | 고유 키가 같음(컷 번호 · 공정×컷 태스크 · take · 작품 안 공정 이름 `appKeys`) | 같은 행으로 |
  | 기본 프리셋 | 늦게 정한 쪽만 |
  | 같은 태스크·같은 마감 차수를 양쪽이 연장(유저) | 하나로, 값은 나중에 정한 쪽 |
  | 타이머가 양쪽에서(유저) | 나중에 켜진 쪽이 이김 — 앞 구간은 그 시작에서 닫음(`WorkTimerStore.settleOverlaps`) |
  | 레인 | `store.settleLanes()` — 겹치면 늦게 시작한 막대가 넘침. 이 기기 변경이 막대를 못 움직이면(이름·메모·색 등만) 생략 |
  래칫: 문서의 TEXT 칸은 전부 `textColumns` 에(새 칸은 테스트 실패). 벤치(20k 태스크): 메모 1,000 변경 합치기 0.24초,
  마감 변경(레인 다시 정리) 0.46초 — 행 교체는 다른 행만(`replaceRowsFrom`, 가져오기도 같음).
- **세션**(document_session_io): 제자리 쓰기 전 확인(`_takeTheirs`) — 지문(크기·mtime, 다르면 해시)이 마지막으로 읽거나 쓴 것과
  다르면 그 판을 먼저 들임(`_bringIn`): 미저장 없음 → 다시 읽기(`RemoteReloaded`) · 기록된 변경 있음 → 양쪽 스냅샷
  (`merged` = 저쪽 판, `premerge` = 이쪽 판, 30일 규칙) 뒤 합치기 → 저장(`RemoteMerged`) · 미저장이 변경이 아님(스냅샷 복원)
  → 이쪽이 이김, 저쪽은 스냅샷(`RemoteKeptLocal`). 「저장」을 눌러도 바뀐 게 없으면 덮지 않고 읽어 들임.
  앱이 앞에 있는 동안 `watchEvery`(부팅 30초)마다 `resume()`, 뒤로 가면(`flush`) 멈추고 돌아오면 다시.
  알림: `DocumentChange.merged` 한 번(쌓이지 않음). 기기 목록 읽기: `reader.devices()` → `DeviceRow`.
- **한 단계** = 앱의 동기 한 턴에 쓴 것 전부(UI `_write` 한 번, 그 안의 `holdPlaces` 포함). 다음 마이크로태스크에서 닫는다.
  값이 그대로인 UPDATE 는 적지 않는다. 상한 200단계(오래된 것부터 버림). 새 단계 → redo 비움.
- **undo**: 그 단계의 로그를 거꾸로 실행(외래키 지연), 트리거가 적은 것이 redo 단계. redo 도 같은 방식.
- **제외**: `settings.timer_target`(선택만 바뀐 것). 타이머는 진행 중에 쓰는 것이 없다 — 시작 · 멈춤 · 구간 편집만 단계.
- **문서 통째 교체**(열기 · 새 문서 · 스냅샷 · 다시 읽기, `copyAllRows` / `importDocumentInto`)는 기록하지 않고 스택을 비운다.
- **연결**: 부팅 때 `UndoHistory.attach(db)`, UI 는 `UndoHistory.of(db)` 로 `canUndo` · `canRedo` · `undo()` · `redo()` ·
  `changes`(스트림). 되돌린 쓰기도 쓰기라 리더 generation 이 오르고 문서가 dirty 가 된다.
- **단축키**: `DeviceSettings.shortcuts(apple:)` — 동작 id(`ShortcutAction`) → 키 조합 목록. 기본 undo `Ctrl+Z`/`Cmd+Z`,
  redo `Ctrl+Shift+Z`·`Ctrl+Y` / `Cmd+Shift+Z`. 이 기기의 선택만 저장(`setShortcut`, null = 기본으로).

## 카드 이벤트 (v19, 유저 2026-11-28 정정)

- 이벤트는 **카드 하나**(PartGroup = 화 × 파트? × 공정)에 붙는다. `events.part_id` · `events.stage_id` 추가(둘 다 CASCADE).
  카드 이벤트 = (episode_id, part_id 또는 NULL(파트 없는 묶음), stage_id). stage_id NULL = 기존 화 이벤트 · 전역(episode NULL) — 이행은 기존 행 그대로.
- 쓰기: `addEvent(card: PartGroup.key, …)` — 키 → 화 · 파트 · 공정 풀이는 store 한 곳(`_eventPlace`). `part:` · `nopart:` 키만(콘티 키는 ArgumentError).
  `updateEvent` 는 `card:` 를 안 주면 같은 화 안에서 카드를 그대로 둔다.
- 읽기: `cardEvents(from, to)` → `Map<groupKey, List<EventRow>>`(묶은 행은 안쪽 카드 키로 찾음). `events()` 는 화 · 전역만(카드 이벤트 빠짐).
  `EventRow.card` = 그 카드 키 또는 null.
- 완전 삭제: 카드의 task 가 다 지워지면 그 카드 이벤트도(파트×공정 행 표에 `events` 포함). undo 로그 대상(트리거는 모든 테이블).

## 번호 = 값, 다시 (v20, 유저 2026-11-28 버그)

- 입력 정규화 함수 하나: `storedNumber`(별칭 `parseCutInput` · `parseEpisodeInput`, models/number_style.dart). 공백 제거 →
  앞의 `C` · `#` · 설정의 접두어(대소문자 무시, 뒤에 숫자가 올 때만) 제거 → 앞 0 제거 → 꼬리 글자 대문자. `C012` · `c12` · `012` · `12` → `12`,
  `12a` → `12A`, `#7` → `7`. 숫자로 못 읽는 이름(`BANK1` · `CAM1`)은 친 그대로. store 의 모든 컷 · 화 이름 쓰기가 store 안에서 이걸 거친다.
  (이전 규칙은 설정의 접두어만 떼서, 접두어를 바꾼 뒤 `C012` 를 치면 이름 그대로 들어갔다.)
- 이행 v20: 기존 컷 · 화 이름을 같은 규칙으로. 같은 화(화는 같은 작품) 안의 살아 있는 두 행이 같은 값이 되면 **둘 다 원래 이름 유지**(조용히 합치지 않음),
  충돌 목록은 설정 `number_clashes` → `SettingsStore.numberClashes`.
- 중복 검사: `CutDraft.clashes` 는 이미 있는 이름(화면 표기)과 칸 이름을 둘 다 값으로 바꿔 비교(기본 = 기본 표기 규칙, store 는 문서 표기 `cutKey`).
- **이미 있는 컷에 다른 공정 등록**(유저 2026-11-29 — 작감도 하고 원화도 함): 등록에서 화에 이미 있는 번호 = **그 컷을 재사용**,
  고른 공정 중 그 컷에 아직 없는 공정의 task 만 추가(`store.cutStageNames` — 살아 있는 task, 빠짐·제출 포함).
  - 판정 `registrationPreview(store, episodeId:, cuts:, stages:)` → 칸마다 `CellNew` · `CellReuse(cutId, 추가될 공정들)` ·
    `CellClash(twice:)`(그 컷에 고른 공정이 **전부** 이미 있음, 또는 칸 이름이 그리드에 두 번). `register` 도 이걸 씀.
  - 충돌 칸은 **건너뛰고 나머지만 등록**(유저 2026-11-29). `register` → `Registered`(`tasks` 새 task id · `skipped` 건너뛴 칸 이름) — UI 가 등록 뒤 짧게 알림.
    건너뛴 칸이 낀 겸용 쌍은 묶지 않음. (`CutNameClash` 는 없어짐.)
  - **카드의 「컷 추가」도 같은 규칙**(`addCutsToUnit(store, 카드, 이름들)` → `Registered`, 미리 보기 `unitAddPreview(store, 카드, 이름들)` —
    둘 다 `register` · `registrationPreview` 를 그 카드 공정 하나로 부름). 새 컷은 카드의 파트로, 파트 없는 카드면 카드의 마감·착수를 task 에.
  - 파트: 재사용 컷은 **원래 파트에 그대로**(컷은 한 파트에만). 등록 파트 라벨은 새 컷에만.
  - 날짜: 새 카드(파트×공정)는 이번 등록 날짜(착수 없으면 오늘). 이미 일이 있던 카드는 **이번에 준 날짜만** 덮고 비워 둔 건 그대로.
  - 겸용 · 번호 정규화 · 컷 순서는 그대로 적용.

## 통계 드릴다운 (유저 2026-11-28)

- `statsTree(from, to, clientId?, workId?)` → `StatsNode` 루트(리더 isolate 에서 계산). 계층(`StatsLevel`): all → client → work → episode → **unit**(파트×공정 · 파트 없는 컷의 화×공정 · 콘티 task 하나 = `TaskRow.groupKey`) → cut(잎 = 그 공정의 task 하나).
  `key` = `client:3`(`client:none`) · `work:5` · `episode:9` · `unit:<group key>` · `cut:88`(`cut:s<task>` 콘티). 노드마다 `clientId` · `clientColor`, unit · cut 은 `stageName`.
- 노드 = `StatsSlice` 그대로(컷 수 · 완료 · 제출 · 기간 안 작업시간 · 컷당 평균 · 리테이크 수/율 · 진행) + `withDue`/`onTime`/`onTimeRate`(= `dueTotal`/`dueKept`) · `retakes` · `firstWorkAt` · `lastHandedAt`.
- **정의 한 벌**: `computeStats(tree: true)` 가 통계 탭과 같은 fact · 구간 목록을 같은 한 번의 접기에서 노드에도 넣는다 ⇒ 루트 = 통계 total. 겸용 묶음은 잎 위에서 1컷, 잎은 자기 task 를 그대로 센다.
- 잎: `workedByStage`({공정: 시간}) · `intervals`(기간 안 구간 수) · `retakeRound` · `status` · `handedOff`.
- 기기 설정 `DeviceSettings.statsDetail`(기본 off) — 컷별 보기 전환.
- 크기(벤치, 컷 1만 · 작업 2만 · 1년): 스토어 588ms(대부분 taskRows), 리더 왕복 709ms ⇒ 트리를 한 번에 준다(레벨별 lazy 는 펼칠 때마다 같은 계산을 다시 해야 해서 더 느림).

## 컷 순서 (v21, 유저 2026-11-28)

- 규칙 하나: 번호는 값으로 자연 정렬(7 < 12 < 12A < 12B < 13), **숫자가 아닌 이름(BANK1 · CAM)은 맨 뒤, 추가된 순서대로**.
- models/number_style.dart: `cutSortKey(번호[, 표기])` · `compareCutNumbers` · `sortedByCutNumber(항목, 번호를 꺼내는 함수[, 표기])`(안정 정렬 — 이름끼리는 들어온 순서). 표기를 주면 화면 표기(`C012A`)도 값으로 읽어 비교.
- 저장: `cuts.sort_key = cutSortKey(값)` (이름은 모두 같은 키 → 쿼리의 다음 키 `id` = 추가 순서). 이행 v21 이 기존 컷의 키를 같은 규칙으로 다시 씀.
- 읽기: `cuts()` · `taskRows`(→ 카드 칩 · partGroups · statsTree 잎 · 타이머 피커 소스)가 모두 `c.sort_key, c.id` 순. 등록 초안 `CutDraft.cells` 도 `sortedByCutNumber`.
