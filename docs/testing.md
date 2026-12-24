# 테스트 원칙과 감사 기록 (데이터 쪽: core · models · services · platform · controllers)

## 기준

- **Khorikov 『Unit Testing Principles』의 4기둥** — 회귀 보호 · 리팩터링 내성 · 빠른 피드백 · 유지보수성.
  구현 세부(내부 SQL 문자열 · private 순서 · 호출 횟수)를 핀하지 않고 **관찰 가능한 동작**을 본다.
  대역은 **관리되지 않는 의존**(사용자 파일 · 플랫폼 채널)에만. SQLite 는 관리되는 의존이라 실DB(메모리/임시 파일) 그대로.
  채널 테스트(`document_channel_test`)가 메서드 이름·인자를 확인하는 것은 네이티브와의 **계약**이라 예외가 아니다.
- **Google SWE Book** — 동작을 테스트, DAMP(읽히게) > DRY, 작은 테스트 중심.
- **Anicel 규칙** — 한 법은 **가장 싼 층에서 한 번만** 핀(중복 핀 금지). 「통과는 증거가 아니다 — 제품 코드를 끄면
  빨개지는지가 증거」 ⇒ 손 뮤턴트로 확인(아래). 뮤테이션은 커밋 뒤에, 되돌리기는 `cp` 왕복(`git checkout` 금지).

## 파일별 「무엇을 지키나」 (2026-11-28 감사)

| 파일 | 지키는 법 |
|---|---|
| `schema_test` | 마이그레이션: 처음부터 최신 · 두 번 해도 그대로 · 실패 단계 롤백 · 새 버전 파일 거부 · 버전 구멍 거부 · v1 파일 업그레이드 · 외래 키 켜짐 |
| `catalogue_test` | 순수 규칙(자연 정렬 · 단가 · 초 반올림 · 하루 범위 · 정산 기간) + 카탈로그 쓰기(작품/공정/프리셋/파트/보관/검색/설정) |
| `progress_test` | 묶음 집계 · 정렬 · 오늘 목록 · 계획 · **하루 몇 컷**(쉬는 날 · 시작/끝 경계) · 평소 속도 · 신호 · 착수 · 드래그 순서 |
| `rules_edges_test` | 뮤턴트가 살아남았던 경계(아래 표) — 순수 함수 층에서 한 번씩 |
| `lanes_test` | 레인 배치(겹침 · 한도 넘침 · 동점 · 핀) + 달력 레인 설정 |
| `cut_numbers_test` | 컷 번호 읽기/쓰기(범위 · 패딩 · 겸용 하이픈 · 오류 · 왕복) |
| `bulk_cuts_test` | 컷 일괄 입력 · 겸용 · 역할 · 컷 형식 · 1500컷 성능 |
| `catalogue_reader_test` | 백그라운드 리더: **모든 읽기 + 인자(필터 · 빠짐 · 버킷)가 스토어와 같은 답** · 오래된 답 재질문 · 실패/종료/죽은 isolate 에서 안 걸림. **리더 대조는 여기 한 곳뿐** |
| `work_timer_test` | 구간 계산 · 한 번에 하나 · 재실행 생존 · 거꾸로 간 시계 · 재생/일시정지 · 컷 바꿈 설정 · 제출하면 멈춤 · 옆 컷 · 손 편집(겹침 · 미래 · 거꾸로) |
| `stage_names_test` | 공정 이름: 작업마다 검수자 · 이름 읽기(남의 이름 = null) · 기본 프리셋·옛 이름 대응이 모두 허용 이름 |
| `stats_test` | 통계 정의(기간 · 합계 · 시급 · 마감 준수 · 테이크 · 히트맵 · 동시 진행 · 직전 기간 · 진행률) · 첫 제출 보존 |
| `due_wait_test` | 마감 차수(연장 · 고치기 · 지우기/번호 당김 · 컷이 파트 차수를 이음 · 통계) · 대기(보유/대기 · 덮어쓰기 · 하루 몇 컷 유지) · v12 이행 |
| `handed_off_test` | 빠짐: 목록·속도·합계에서 빠지고 시간은 통계에 남음 · 통계 회사/작품 필터 |
| `document_test` | 문서 파일: 단일 파일 형식 · 열기(검사·마이그레이션·행 교체) · 세션(무제 · 자동저장 · 재실행 · 다른 기기 · 마지막 저장 우선 · 지문 · 스냅샷 30일) · 큰 문서 |
| `document_channel_test` | 플랫폼 채널 계약(답 해석 · 인자) · 놓는 쪽이 파일을 옮기는 다른 이름으로 저장 |
| `device_settings_test` | 기기 설정 기본값 · 다시 읽기 · 깨진 파일 |
| `architecture/import_direction_test` | 의존 방향(아래) — 일부러 심은 잘못된 import 를 잡는지도 확인 |
| `architecture/web_imports_test` | 웹 갈래에서 기기 전용 라이브러리(`dart:io` 등)에 닿는 파일 0개 · 기기 갈래에선 찾아냄(검사가 실패할 수 있음) |
| `architecture/data_one_place_test` | 데이터 쪽 「한 곳」 래칫(번호 앞 0 · 대문자화 · 하루 시작 · 불투명 색 · 작업 생성 · 막대 겹침) + 데이터 층의 언어 글자 파일 장부 + 스토어 읽기 ↔ 리더 대조. 규칙마다 심은 위반을 잡는지 확인. 한계: 겹침은 `isBefore`/`isAfter` 로 쓴 꼴만, 하루 시작은 `Duration(minutes: …dayStart…)` 꼴만 잡음(다른 꼴로 쓴 사본은 못 잡음) |
| `no_money_migration_test` | v28: 돈 칸 · 표가 빠지고 작업 · 리테이크 · 길이 · 시간은 그대로 · 실패하면 문서 그대로 · 자식이 가리킬 곳을 잃으면 거부 · 파일에서 제자리 이행 |
| `number_style_test` | 번호 값 저장 · 표시(앞 글자 대소문자 · 앞 0 · 꼬리 글자 · 너무 긴 숫자 · 왕복) |

## 이번 라운드에서 지우거나 옮긴 것

| 테스트 | 처리 | 이유 |
|---|---|---|
| `due_wait_test` · the reader agrees | 삭제 → 리더 대조 테스트로 합침 | 같은 법(리더가 스토어 답을 그대로 준다)을 기능마다 다시 핀 |
| `handed_off_test` · 리더 `includeHandedOff` 확인 | 리더 대조로 이동 | 〃 (실제 백그라운드 isolate 에서 확인하도록 오히려 강해짐) |
| `stats_test` · 리더 stats/runningTimer/workedOn | 리더 대조로 이동 | 〃 |
| `stats_test` · 타이머 그룹 | `work_timer_test` 로 이동 | 지키는 법의 집으로 |
| `database_test` (파일) | `schema_test` 로 합침 | 테스트 하나짜리 파일 |
| 큰 문서 저장·열기 | 36,000 → 9,000 태스크 | 가장 느린 테스트(1.1초). 법(큰 문서도 왕복·비용 출력)은 그대로 |

수: 187 → 199 (지움 1 · 뮤턴트 보강 +11 · 의존 방향 +2 · 합침/이동은 수 변화 없음).
시간(내 범위, 컴파일 포함 벽시계): 14.4초 → 약 10초(러너 안 7초). 가장 느린 것: 리더 대조(실 isolate ≈0.3초), 자동저장(타이머 대기 ≈0.25초).

## 손 뮤테이션 (2026-11-28)

핵심 로직 46개 뮤턴트(조건 뒤집기 · 경계 ±1 · 리턴 바꾸기). **1차: 29 잡힘 · 17 생존** → 15개는 테스트 보강, 2개는 동등 뮤턴트.

| 생존 뮤턴트 | 처리 |
|---|---|
| `behind`: `remaining > 0 &&` 빼기 | 보강 — 남은 컷 0 은 지연 아님 |
| `dueSignal`: `days < 0` → `<= 0` | 보강 — 오늘 마감 = D-0 |
| `planSignal`: `slack < 0` → `<= 0` | 보강 — 계획 끝 = 마감일은 초과 아님 |
| `planSignal`: `toStart <= 0` → `< 0` | 보강 — 오늘 시작 예정 · 미착수 = 늦은 시작 |
| `PartGroup.waiting`: `isOpen` 빼기 | 보강 — 넘긴 컷은 대기 아님 |
| 레인 `fits`: 같은 날 끝/시작 | 보강 — 같은 날이면 다른 레인 |
| 정확 반올림 `+500` 빼기 | 보강 — 1.5초×3 = 5 |
| 범위 한도 `>=` → `>` · 일련 번호 한도 빼기 | 보강 — 한도 정확히 / 한도+1 |
| 시급: 시간 없는 작업 포함 | 보강 |
| 빠진 작업의 계획이 레인 차지 | 보강 |
| 지문: 수정시각 없음 = 같음 | 보강 |
| 저장 중 편집 → dirty 해제 | 보강(저장을 붙잡는 가짜 파일 층) |
| 스냅샷 30일 경계 | 보강 — 29.5일 것은 남음 |
| 차수 삭제 뒤 번호 당김 한 개만 | 보강 — 첫 차수 삭제 |
| `dueExtensions`: `> 1` → `> 0` | **동등** — 차수 1 이면 어느 쪽도 0 |
| 핀 레인 `< lanes` → `<= lanes` | **동등** — 한도 번호의 핀은 어차피 첫 넘침 레인으로 감 |

**2차**(생존 17개 재실행): 15 잡힘 · 2 생존 = 위의 동등 뮤턴트 둘뿐.

## 인지 복잡도 15 초과 (경고 — 게이트 아님, 이해가 나빠지는 분할은 하지 않음)

근사 측정(중첩 가중 분기 수, 스크립트 · 정확한 Sonar 값 아님).

| 함수 | 점수 | 판단 |
|---|---|---|
| `models/stats.dart` `computeStats` | 122 | 한 번의 접기에 모든 통계 — 단계별 지역 함수로 나눌 여지 있음(다음 라운드 후보) |
| `controllers/registration.dart` `register` | 49 | 입력 해석 → 쓰기 순서가 한눈에 보이는 편. 유지 |
| `models/lanes.dart` `layoutLanes` | 38 | 지역 함수(`fits` · `put` · `overflowPut`)로 이미 나뉨. 유지 |
| `services/catalogue_store.dart` `today` | 37 | 유지 |
| `models/progress.dart` `groupRows` | 28 | 유지 |
| `models/cut_numbers.dart` `formatCutNumbers` | 16 | 유지 |

## 코드 정리

- 사본: 스토어의 「밀리초 → UTC」 변환 10곳(지역 함수 3벌) → `_utc` · `_utcOrNull` 하나. 통계의 작업일 차이 계산은 두 벌이라 3의 규칙대로 둠.
- 죽은 코드: `DocumentRef.isPath` · `DocumentRef.withBookmark` · `WorkInterval.isRunning` 삭제(호출 0).
  앱에서 아직 안 부르는 스토어 쓰기 API(이름 바꾸기 · 프리셋 · 역할 등)는 UI 연결을 기다리는 기능이라 남김.

## 의존 방향 (자동 검사)

`core < models < services < controllers` — 안쪽만 import. `platform/` 은 services 위 · ui 아래, flutter 는
`services` · `foundation` 까지. 이 다섯 층은 `ui/` · material · widgets · cupertino 를 import 하지 않는다.
예외 장부는 0개로 시작(`test/architecture/import_direction_test.dart` 의 `_ledger`).

## 2회차 (2026-11-28) — 성능을 숫자로 + 정리

측정: `flutter test tool/bench/bench_test.dart`(테스트 스위트 밖). 합성 문서 = 작품 20 × 화 5 × 파트 4 × 컷 25 = **컷 1만 · 작업 2만**
(LO · 원화), 상태 섞음 · 타이머 구간 5천 · 이벤트 · 쉬는 날. 파일 DB(WAL), 5회 중앙값, 컨테이너(실행마다 ±15% 흔들림).

| 측정 | 전 (ms) | 후 (ms) | 무엇을 |
|---|---:|---:|---|
| taskRows (기본 목록) | 549 | 291 | 제출 작업마다 하던 상관 검색 → 열린 묶음을 CTE 로 한 번 |
| partGroups | 503 | 298 | 〃 |
| calendarLayout | 568 | 322 | 〃 |
| today | 663 | 382 | 〃 |
| signals | 604 | 361 | 〃 |
| stats (1년 · 월별) | 2521 | 473 | 작업일 변환 캐시 · 2벌 만들던 날짜 줄이기 · 계획 동시 진행 = 스윕 · 사실을 이번/직전 기간에 한 번만 읽기 |
| **날짜 쓰기 1회 (자리 굳힘 포함)** | **571** | **23** | `holdPlaces` 전에 싼 확인 쿼리 — 다 굳어 있으면 건너뜀 |
| 날짜 쓰기, 처음(굳힐 것 있음) | 623 | 335 | taskRows 개선 몫 |
| 저장 (VACUUM INTO) | 51 | 44 | — |
| 열기 (검사 · 이행 · 행 교체) | 404 | 408 | — (대부분 SQLite 안 INSERT SELECT) |
| 시작: DB + 리더 준비(첫 프레임 전) | — | 2 | 첫 프레임을 막는 데이터 작업 없음 |
| 시작: + 첫 partGroups(리더) | 696 | 427 | taskRows 개선 몫 |
| 리더 partGroups(isolate 왕복) | 670 | 410 | 〃 — 메인 isolate 가 아니라 리더에서 |

- 인덱스: 쿼리 계획(EXPLAIN QUERY PLAN)상 남은 검색은 모두 인덱스/자동 인덱스 — 새 인덱스 불필요.
- N+1: 없음(목록은 쿼리 한 번 + 설정 읽기). 통계가 같은 목록을 두 번 읽던 것 하나 → 한 번.
- 무거운 계산 위치: 화면 읽기는 전부 리더 isolate. 메인 isolate 에 남은 것은 쓰기뿐이고, 그중 자리 굳힘이 이번에 23ms 로.

### 손 뮤테이션 (이번에 바꾼 곳)

| 뮤턴트 | 1차 | 처리 |
|---|---|---|
| 자리 확인 SQL 의 그룹 키 모양 바꾸기 | 잡힘 | `placesHeld` 테스트(키가 `TaskRow.groupKey` 와 같아야 굳힘 후 true) |
| 계획 스윕: 끝 다음 날 −1 → 끝 날 | 생존 | 보강 — 범위 앞/뒤로 걸친 계획 · 끝 날 포함(`rules_edges_test`) |
| 계획 스윕: 범위 밖 계획 건너뛰기 빼기 | 생존 | 〃 |
| 계획 스윕: 앞에서 시작한 계획 0 으로 자르기 | 생존 | 〃 |
| `workDayOf`: 하루 시작 전 → 전날 빼기 | 생존 | 보강 — 4:59 / 5:00 경계 |
| 「굳히기 끄기」(날짜 쓰기 전 holdPlaces 안 부름) | 잡힘 | 라인 · 행 순서 테스트 |

2차: 5개 모두 잡힘.

### 인지 복잡도 15 초과 (경고 — 게이트 아님)

| 함수 | 전 | 후 | 판단 |
|---|---:|---:|---|
| `models/stats.dart` `computeStats` | 126 | 단계 함수로 — `timer` 24 · `days` 23 · `_handed` 16 | 나눔: 사실 · 제출 · 완료 · 시급 · 타이머 · 하루 · 정렬이 각자 이름을 가짐 |
| `models/lanes.dart` `layoutLanes` | 38 | 50 | 유지 — 겹침 표시가 더해짐, 지역 함수로 이미 나뉨 |
| `controllers/registration.dart` `register` | 49 | 49 | 유지(1회차 판단) |
| `services/schema.dart` `_v16NumbersAsValues` | — | 38 | 유지 — 한 번 돌고 끝나는 이행, 리터럴 사본 규칙상 묶어 둠 |
| `services/catalogue_store.dart` `today` | 37 | 36 | 유지 |
| `models/holidays.dart` `_korea` · `_japan` | — | 33 · 24 | 유지 — 법 조문 순서대로 읽히는 편이 낫다 |
| `models/progress.dart` `groupRows` | 28 | 28 | 유지 |

### 정리 · 감사

- 테스트: 전체 401 → 403(경계 보강 +2, 자리 확인은 기존 테스트에 덧붙임). 실행 시간(전체, 컨테이너) 약 1분 40초로 변화 없음. 가장 느린 테스트 0.46초(리더 대조, 실 isolate) — 데이터 양이 아니라 법 때문이라 유지.
- 중복 핀: 새로 넣은 테스트는 각자 가장 싼 층 하나(스윕 경계 = 순수 함수, 자리 확인 = 스토어).
- 안 쓰는 API: 앱에서 아직 안 부르는 스토어 쓰기 API(이름 바꾸기 · 프리셋 · 역할 · 단가 등)는 1회차 결정대로 UI 연결 대기 — 유지.
- 조사용 임시 프로브는 지움. 벤치는 `tool/bench/` 에 남김(다시 돌릴 수 있게).

## 3회차 (2026-11-29) — v19~v23 · 완료/제출 합침 · 작업 예상 구간 뒤 점검

### 성능 (`tool/bench`, 컷 1만 · 작업 2만, 5회 중앙값)

벤치를 먼저 고침: 채우기가 v23 뒤로 안 읽히는 `part_stage_plans` 에 계획을 넣고 있어 **계획이 하나도 없는 채로** 재고 있었다 → `plan_spans` 로.
새 측정: `dashboard` · 「카드마다 구간 3개(2400구간)」 레이아웃 · partGroups.

| 측정 | 2회차 후 | 3회차 전 | 3회차 후 | 메모 |
|---|---:|---:|---:|---|
| taskRows | 291 | 226 | 246 | 컨테이너 흔들림 안(빌드 자체가 2.6 → 3.4초로 느렸던 실행) |
| partGroups | 298 | 232 | 260 | 〃 |
| calendarLayout | 322 | 252 | 262 | 구간마다 막대여도 그대로 |
| calendarLayout (2400구간) | — | 248 | 280 | 카드당 구간 3개 = 1개와 같은 급 |
| today | 382 | 325 | 334 | — |
| signals | 361 | 286 | 297 | — |
| stats (1년 · 월별) | 473 | 406 | 477 | — |
| statsTree (1년) | — | 410 | 513 | — |
| **dashboard** | — | 884 | 890 | 같은 실행 안 A/B(프로브): **1024 → 747 (−27%)** — 「대기 중」 수를 위해 목록 전체를 한 번 더 읽던 것(`holding()`) → 이미 읽은 묶음에서 셈 |
| 날짜 쓰기(자리 굳힘) | 23 | 23 | 17 | — |
| 저장 / 열기 | 44 / 408 | 30 / 329 | 31 / 342 | — |
| 리더 partGroups / statsTree | 410 / — | 364 / 431 | 405 / 468 | — |

- 회귀 없음: 2회차보다 모두 같거나 빠름(v22 로 `done` 이 빠져 열린 묶음 CTE 가 가벼워진 몫).
- 대시보드에 남은 것: 묶음 읽기(≈220) + 통계 사실 읽기(완료·빠짐 포함 목록 ≈200) + 셈. 사실 읽기를 묶음 읽기와 합치려면
  「끝난 묶음은 목록에서 빠짐」 SQL 규칙을 Dart 로 한 벌 더 써야 해서 안 함(사본 금지) — 다음 후보.

### 점검

| 항목 | 결과 |
|---|---|
| v19~v23 이행 연쇄 | 옛 문서(v18) 열기 테스트가 이제 v22(완료 → 제출, 제출 시각 = 완료 시각) · v23(파트 계획 → 구간 하나, 고정 레인 그대로)까지 확인. 새 문서는 `schema_test` 처음부터 최신. 이행 테스트 중복 없음(같은 버전 두 개는 서로 다른 면) — 테스트 하나짜리 `done_merge_test` 는 `schema_test` 로 합침 |
| 안 쓰는 열·표 | `tasks.done_at` · `tasks.plan_*` · `part_stage_plans`: 이행 밖 읽기·쓰기 0. 열·표는 남김(1회차 규칙). `part_stage_plans` 는 카드 정리 목록에만 남음 — v23 이 남긴 옛 행을 카드와 함께 치우는 일이라 유지 |
| plan_spans ↔ 옛 계획 경로 사본 | 없음 — `setPartPlan` · `setTaskPlan` 은 구간 하나로 바꾸는 `_replacePlan` 하나를 거침, 계획 날짜 4개는 구간에서 파생 |
| undo 트리거 대상 | 표 목록을 `sqlite_master` 에서 매번 읽음 ⇒ `plan_spans` 포함(구간 테스트의 undo/redo 가 확인) |
| 안전 저장 | 판정(`_repair`) 경계 3개가 무방비였음 → 테스트 3개(아래 뮤턴트) |
| 의존 방향 | 래칫 그대로 초록, 장부 0 |

### 손 뮤테이션 (24개, 이번 이후 들어온 로직)

**1차: 13 잡힘 · 11 생존** → 보강 8 · 죽은 코드 삭제 1 · 동등 2. **2차: 생존 = 동등 2뿐.**

| 뮤턴트 | 1차 | 처리 |
|---|---|---|
| 구간 pace: 오늘 ∈ 구간 판정 `!isAfter(to)` → `isBefore(to)` | 생존 | 보강 — 마지막 구간의 끝날은 구간 안 |
| 구간 pace: 끝 = 마지막 구간 끝 줄 빼기 | 생존 | 보강 — `Pace.end` 확인 |
| 구간 pace: 바깥 판정 · 지난 날 세기 · 쉬는 날 · 늦은 시작 | 잡힘(4) | — |
| `isOpen` 에서 리테이크 빼기 · pace 남은 컷에서 `isOpen` 빼기 | 잡힘(2) | — |
| 대시보드 「마감 임박」에서 `isOpen` 빼기 | 생존 | 보강 — 열린 컷이 남에게 넘어가 제출 컷만 보이는 카드(상태 = 제출)는 임박 아님 |
| 겸용: 형제에게 상태 안 넘기기 | 잡힘 | — |
| 겸용 형제 SQL 의 `c2.archived_at IS NULL` 빼기 | 생존 | **동등 → 삭제**: `live_tasks` 가 보관 컷의 작업을 이미 뺌. 테스트(보관 컷은 상태 유지)는 남김 |
| 겸용 단위 키에서 공정 빼기 | 생존 | 보강 — 겸용 쌍은 통계에서 공정마다 1컷 |
| 번호: 접두어 길이 `<=` → `<` | 생존 | **동등** — 접두어만 친 것은 뒤 숫자 검사에서 어차피 떨어짐 |
| 번호: 접두어 뒤가 숫자인지 안 보기 | 생존 | 보강 — 겹치는 접두어(`C0` 표기에 `C0X` → `0X`): 「숫자가 남는 첫 접두어」 |
| 번호: 대문자화 · 공백 제거 | 잡힘(2) | — |
| 컷 순서: 이름 키 · 패딩 · 안정 정렬 | 잡힘(3) | — |
| 안전 저장: 「끝난 쓰기」 조건 빼기 | 생존 | 보강 — 내 쓰기가 끝난 뒤 깨진 파일은 남의 것, 손대지 않음 |
| 안전 저장: 같은 크기 지름길 빼기 | 생존 | **동등** — 같은 크기면 다 쓴 것으로 보는 지름길, 빼도 확인 한 번 더 할 뿐 결과 같음 |
| 안전 저장: 온전한 남의 문서도 덮기 | 생존 | 보강 — 끊긴 뒤 다른 기기가 통째로 저장한 문서는 그쪽 것(크기가 달라야 이 길을 타므로 크기 다르게) |
| 안전 저장: 되쓴 크기 확인 빼기 | 생존 | 보강 — 크기가 안 돌아온 복구는 복구로 보고하지 않음 |
| 안전 저장: 원자 교체 판정 뒤집기 | 잡힘 | — |

### 인지 복잡도 15 초과 (근사 스크립트 · 2회차와 스크립트가 달라 숫자 몇 점 차이는 측정 차)

| 함수 | 점수 | 판단 |
|---|---:|---|
| `models/lanes.dart` `layoutLanes` | 51 | 유지(2회차 판단) |
| `controllers/registration.dart` `register` | 40 | 유지(1회차 판단) |
| `services/schema.dart` `_v20NumbersAsValuesAgain` · `_v16NumbersAsValues` | 37 · 33 | 유지 — 한 번 돌고 끝나는 이행, 리터럴 사본 |
| `services/catalogue_store.dart` `_todayOf` | 36 | 유지(옛 `today` 를 대시보드와 나눠 쓰게 뺀 것) |
| `models/progress.dart` `paceFor` | 29 → 15 이하 | **나눔** — 구간 갈래를 `_spanPace`(16)로 |
| `models/stats.dart` `timer` · `_handed` · `days` | 29 · 23 · 18 | 유지(2회차에 나눈 단계) |
| `models/holidays.dart` `_korea` · `_japan` | 25 · 17 | 유지 |
| `models/progress.dart` `groupRows` · `planSignal` | 24 · 17 | 유지 |
| `services/catalogue_store.dart` `_layout` · `deleteTasks` · `dashboard` | 22 · 19 · 17 | 유지 — 순서대로 읽힘 |
| `services/document_session_io.dart` `_writeTo` · `_load` | 20 · 16 | 유지 — 파일 안전 순서가 한눈에 보여야 함 |
| `services/device_settings.dart` `fromJson` · `_save` | (스크립트 과대) · 20 | 유지 — 컬렉션 if 로 된 방어적 JSON 읽기 |
| `controllers/unit_actions.dart` `of` · `models/cut_numbers.dart` `formatCutNumbers` | 19 · 16 | 유지 |

### 죽은 API · 정리

- 스토어 안에서만 쓰던 공개 메서드 4개 → 비공개: `episodeKey` · `rateFor` · `restHoliday` · `moveSpanToLane`(구간 레인은 `pinLane('span:<id>')`).
- UI 가 아직 안 부르는 공개 스토어 메서드(테스트만 부름) 40개, 대부분 쓰기 — 이름 바꾸기(`renameStage` · `renamePreset` · `renameRole`) ·
  프리셋/역할(`createPreset` · `deletePreset` · `setPresetStages` · `setDefaultPreset` · `createRole` · `deleteRole` · `setRoleStages` · `applyRole`) ·
  단가/정산(`setTaskRate` · `setWorkCurrency` · `setWorkRounding` · `setWorkDefaultRateUnit` · `setClientClosingDay`) ·
  컷(`removeCuts` · `setCutsPart` · `setCutLength` · `addCutRun` · `setPlannedCutCount`) · 마감(`clearPartDue` · `removeDueRevision`) ·
  구간(`addPlanSpan` · `deletePlanSpan`) · 그 밖(`handOffPart` · `setTaskWaiting` · `addRestDays` · `reorderStages` · `unpinLane` 등) ·
  읽기(`usualPaces` · `presetStages` · `roleStageIds` 등).
  2026-12-01: 화면도 스토어도 안 부르던 둘째 읽기 5개는 지움(`paceOf` · `dueFor` · `cutNumberFor` · `episodeNumberFor`, `recentPerDay` 는 비공개로) — 테스트는 `test/support/store_reads.dart` 로 살아 있는 읽기를 봄.
  **판단: 유지** — 1회차 결정(UI 연결 대기)과 같고, 모두 테스트가 동작을 지켜 죽은 채로 썩지 않음. 구간 추가/삭제는 작업 예상 화면이 붙일 것.

### 테스트 수 · 시간

- 전체 597 → 601(대시보드 +1 · 겸용 +2 · 안전 저장 +3 · 스위트 안 벤치 2개 → `tool/bench` 로 −2). 이행 확인은 기존 테스트에 덧붙임.
- 전체 실행(컨테이너, 같은 시각 연달아): 2분 37초 → 2분 32초. 데이터 쪽에서 가장 느리던 둘이 그 벤치(0.76 · 0.55초) — 시간 상한은 결정적이지 않고
  `tool/bench` 가 더 큰 데이터로 재므로 옮김. 남은 가장 느린 데이터 테스트: 리더 대조(실 isolate 0.43초) · v18 문서 열기(0.42초) — 법 때문이라 유지.

## 스크롤·쓰기 뒤 무게 점검 (2026-11-30, 유저: 스케줄·작업 예정 탭이 무거워짐)

벤치 문서(컷 1만 · 작업 2만 · 카드 800), 컨테이너.

| 무엇 | ms | 메모 |
|---|---:|---|
| v25/v26 전(85b6d48) → 지금: partGroups · dashboard · statsTree | 264→310 · 870→926 · 526→539 | 실행 흔들림(±15%) 안 — 인덱스 추가 불필요(항목·신 조인은 기존 인덱스 · PK) |
| 쓰기 한 번(막대 끌어 날짜) | 17–29 | 자리 굳힘 확인 포함, 그대로 |
| **쓰기 뒤 다시 읽기(셸 `_loadGroups`)** — 리더 왕복 | **1170** | partGroups 400 + signals 355 + calendarLayout 325: **셋이 각자 작업 목록 전체를 읽음** |
| 같은 것을 `board()` 한 번으로 | **520** (스토어 안 1023 → 386) | 목록 한 번 읽고 카드 · 신호 · 레인 · 속도를 같이 |
| 메인 isolate 에서 부르는 것(`lanes()` · settings · `restDays()` · `stageKinds` · `workUsesScenes`) | 0.005–0.05 / 회 | 빌드마다 불러도 무시할 크기 |

- 스크롤 · 줌 · 끄는 **중**에는 스토어 · 리더 호출 0(셸은 `_write` 뒤와 필터 바꿀 때만 읽음) ⇒ 스크롤 자체의 무게는 데이터 쪽이 아님.
- 데이터 쪽 몫 = 쓰기 뒤 전체 재조회가 세 벌이던 것 → `CatalogueStore.board` / `CatalogueReader.board`(`ScheduleBoard`: groups · signals · layout · unplaced · paces).
- `store.revision`: 이 연결이 쓴 만큼 움직이는 판 번호(같으면 안 바뀜) — 읽은 것을 들고 있다가 번호가 바뀔 때만 다시 읽는 화면용.
- **답 기억**(`ReadMemo`): 리더의 `board` · `dashboard` · `statsTree` 는 「쓴 것이 없고(쓰기 세대 같음) · 같은 질문(인자) · 같은 분」이면
  지난 답을 그대로 줌(같은 객체) — 탭 전환 · 필터 되돌리기 0ms. 쓰기 · undo · 문서 열기는 세대를 올려 버리고, 마감 · 속도 · 도는 타이머는
  시계를 따라가므로 분이 바뀌면 다시 읽음(날짜 넘어감 포함). 최근 8개만. 실패한 읽기는 기억 안 함. 기기 = `BackgroundCatalogueReader`(쓰기 세대),
  웹 = `SyncCatalogueReader(store, remember: true)`(`store.revision`), 테스트용 리더는 기억 없음. 뮤턴트(세대 확인 빼기 · 분 확인 빼기) 둘 다 잡힘.
- **안 바뀐 카드는 같은 객체**(`ScheduleBoard.reusing`, 리더가 `board` 답에 적용): 쓰기 뒤 새 답에서 앞 답과 보이는 것이 같은 카드(`PartGroup.sameAs` =
  모든 `TaskRow` 필드) · 그 카드의 신호(`GroupSignals.sameAs`) · 레인(막대가 안 움직였으면 `LaneLayout.sameAs`)을 **앞 답의 객체로** 돌려줌 —
  화면은 `identical` 이면 건너뜀. 비용: 카드 800 · 행 2만에서 4.8ms(메인 isolate, 답 받은 뒤 한 번). `TaskRow.sameAs` 가 필드를 빠뜨리지 않는지는
  소스 대조 테스트가 지킴(필드 하나 빼는 뮤턴트 잡힘).
- 카드 하나만 다시 읽기는 두지 않음: 날짜 하나가 다른 막대의 레인을 바꿀 수 있어 레인은 전체 계산이어야 함. 대신 화면이 끈 결과를 먼저 그리고(낙관적), 전체는 뒤에서.

## 스토어 나누기 전/후 (2026-12-24)

- `catalogue_store.dart` 4326줄 → 모으는 파일 43줄 + 조각 30개(가장 큰 것 약 280줄). 동작 변화 없음, 테스트 916.
- 성능(10번씩 번갈아, 부분별로 돌아가며 잼 · 20k 작업 · 중앙값 / 최솟값 ms): taskRows 291→267 / 220→218 · partGroups 314→276 / 220→230 ·
  stagePaces 18→20 / 12→12 · board 451→399 / 343→322. 느려지지 않음. 처음 3번만 쟀을 때 board 가 5~9% 높게 나온 것은 흔들림이었다 —
  **한 가지를 연달아 재지 말고 번갈아, 최솟값까지 볼 것**(앞 측정이 남긴 GC 가 뒤 것에 얹힌다).
- 시험용 카탈로그 깔기(`addEpisodeWithCuts` · `addTasksForPart`)와 앱이 안 부르는 읽기(`calendarLayout` · `today` · `signals`)는
  `test/support/store_reads.dart` 의 확장 — 벤치의 build 가 느려진 것은 여기서 작업을 하나씩 만들기 때문.

## 시간대 테스트

- `test/time_zone_test.dart` 가 `test/zones/probe.dart` 를 시간대마다 **따로 띄운 프로세스**(`TZ`)로 돌린다 — UTC · 도쿄 · 뉴욕 · LA · 파리.
  시간대는 프로세스가 시작할 때 한 번 정해지므로 한 테스트 안에서는 바꿀 수 없다. 윈도는 `TZ` 를 읽지 않아 건너뛴다.
- 지키는 법: 순간(마감 · 지금)의 날짜는 `calendarDay`, 이미 날짜인 것(휴무 · 차트의 날)은 `dateOf` — 날짜를 시간대에 태우지 않는다(models/work_day.dart).
  지금은 `systemClock`(사용자 시간대), 날 수는 `daysBetween`(시간 ÷ 24 아님 — 서머타임).

## 웹 백엔드 테스트 (브라우저에서만)

- `test/web/` 는 `@TestOn('browser')` — 그냥 `flutter test` 에서는 건너뛴다(게이트 그대로).
- 돌리기: `flutter test --platform chrome test/web` (컨테이너의 Chromium 으로 된다). `test/web/sqlite3.wasm` 은
  `web/sqlite3.wasm` 으로 가는 심볼릭 링크.
- 실행 취소 오버헤드(벤치, 2만 작업): 날짜 쓰기 1회 22–25ms 그대로(로그 2행, 차이는 측정 잡음 안), 상태 쓰기 0.3 → 0.6ms,
  파트 하나(50 task) 삭제 44ms · 그 undo 6ms.
