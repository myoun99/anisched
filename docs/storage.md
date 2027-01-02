# 저장 — 문서 파일 하나(`.anisched`)

> 다른 기기에서 같은 파일을 열어 보는 게 핵심(유저 2026-11-27). Anicel 의 의도(단일 파일 · 형제 파일 없음 ·
> 클라우드는 「읽힌다≠최신, 써졌다≠올라갔다」)를 따른다.

## 원칙

| | |
|---|---|
| 작업 DB | 앱 컨테이너의 `anisched.db` (SQLite, WAL). **문서 파일에 SQLite 를 직접 열지 않는다** — `-wal`/`-shm`/`-journal` 형제 파일 · 잦은 부분 쓰기 · 잠금이 iOS 보안 스코프와 클라우드 동기화에서 깨진다. |
| 문서 파일 | 사용자가 고른 곳의 `*.anisched` 한 개. 내용은 SQLite 파일 하나(롤백 저널 모드, `application_id = 'ANSC'`). **통째로 쓰고 통째로 읽는다.** |
| 쓰기 | `VACUUM INTO` 로 앱 컨테이너 staging 에 만든 뒤 교체(데스크톱: 옆에 temp + rename / Apple: 코디네이터 `.forReplacing` / Android: SAF 스트림 `"wt"`). |
| 읽기 | 문서를 staging 으로 통째 복사(Apple: 코디네이터 읽기 — 파일 공급자에게 최신본을 받는 유일한 방법) → 검사·마이그레이션 → 작업 DB 의 행을 한 트랜잭션에 교체. 작업 DB 파일은 바꿔치지 않으므로 백그라운드 리더 연결이 그대로 유효하다. |
| 변경 판정 | 지문 = 크기 + 수정시각 + 내용 해시(FNV-1a 64). 크기·시각이 같으면 같은 파일, 다르면 읽어서 해시로 판정(동기화 앱이 시각만 건드리는 경우). ⚠️크기·시각을 믿는 것은 **실경로(Windows · Linux)만** — 아래 「클라우드 앱 너머의 문서」. |

앱 컨테이너 배치:

```
<app support>/
  anisched.db          작업 DB (지금 그대로)
  document.json        연결된 문서 · 지문 · dirty · 최근 파일
  staging/             쓰기·읽기 중간 파일 (시작할 때 비움)
  recovery/            복구 스냅샷 (30일 뒤 삭제)
```

## 동작 (유저 결정 1–3)

- **자동 저장**: 작업 DB 에 쓰기가 생기면(update hook) dirty → 마지막 편집 **3초 뒤**(`autosaveDelay`) 문서에 씀.
  앱이 백그라운드로 가거나 닫힐 때 `flush()`. 저장 버튼 없음, 「다른 이름으로 저장」(`saveAs`) 있음.
  dirty 는 `document.json` 에 남으므로 저장 전에 앱이 죽어도 다음 실행에서 다시 저장한다(작업 DB 는 WAL 로 이미 안전).
- **지금 저장**(파일 메뉴 · Ctrl/Cmd+S): `save(force: true)` — 기다리지 않고 바로, **바뀐 게 없어도 실제로 씀**(내보내기 · 쓰기 · 크기 확인, 유저 2026-11-29).
  걸려 있던 자동 저장은 취소. 자동 저장은 `save()`(바뀐 것 있을 때만). 무제 문서면 아무것도 안 함(UI 가 `saveAs`).
- **최근 파일**(`recents`, 새것 먼저 10개): 행마다 `ref`(이름 · 위치) · `openedAt` · `needsReconnect`.
  열려다 문서에 닿지 못하면(`DocumentUnreachableException` — 권한이 사라짐 · 제공자가 거부 · 볼륨 없음) 행을 **지우지 않고 표시**
  (Anicel 최근 프로젝트와 같음: 사용자는 어느 문서인지 안다). 다음에 열기에 성공하면 표시가 지워지고 맨 앞으로. 기기에 남음(`document.json`).
  미리 확인: `needsReconnect(ref)` — 플랫폼에 다시 열기(북마크 · 권한) → stat 만 물음(읽지 않음). 닿지 못하거나 없으면 true, 행 표시도 따라감.
  최근 메뉴를 열 때 행마다 비동기로 한 번. 웹은 늘 true(다시 고르기만 가능).
- 단축키 id(기기 설정): `fileNew` · `fileOpen` · `fileSave` · `fileSaveAs` — 기본 Ctrl/Cmd+N · O · S · Shift+S.
- **충돌 = 마지막 저장이 덮어씀.** 저장할 때 원격을 확인하지 않는다.
  앱 복귀·열기 때 `resume()`:
  - 다른 기기가 바꿨고 로컬에 안 쓴 변경이 **없으면** → 다시 읽기(`RemoteReloaded`, 화면 전부 다시 읽기 신호).
  - 로컬 변경이 **있으면** → 로컬 유지, 다음 자동 저장이 덮어씀(`RemoteKeptLocal`). 덮일 상대편 판은
    **복구 스냅샷으로 보관**(이미 읽어 온 사본을 옮길 뿐이라 공짜).
  - 파일이 없어짐 → `RemoteMissing` (연결은 유지, 유저가 정함). 권한·네트워크 문제 → `RemoteUnreachable`.
- **무제**: 저장 위치를 정하기 전엔 연결된 문서 없음 = 작업 DB 가 유일한 사본. 「저장」= 위치를 고르는 `saveAs` 로
  그 파일에 쓰고 연결. 앱 폴더에 따로 `무제.anisched` 를 두지 않는다(유저 2026-11-27).
- **열기/새로 만들기**: 행을 바꾸기 전에 안 쓴 변경은 현재 문서에 저장, 무제이거나 저장 실패면 **스냅샷**으로 남긴다.
  열기 실패(문서 아님 · 새 버전 앱의 파일 · 접근 불가)면 아무것도 바뀌지 않는다.
- **복구 스냅샷**: `recovery/<UTC ms>-<replaced|overwritten>.anisched`. 시작할 때 30일 지난 것 삭제.
  `restoreSnapshot` 은 내용을 작업 DB 에 넣고 편집으로 취급(연결된 문서에 다음 저장 때 들어감).
- **설정도 문서에 들어간다**: `settings` 표(반올림 · 하루 시작 · 쉬는 요일 · 레인 수 …)가 작업 DB 안에 있으므로
  다른 기기에서 열면 같은 설정이 따라온다. 기기별 설정은 없다 — 전부 문서에(유저 2026-11-27).
- **최근 파일**: 열기·저장한 문서 10개, 최근 순. 북마크(Apple)도 함께 기억.

## 정해진 것 (유저 2026-11-27)

- 자동 저장: 고치고 몇 초 뒤 + 앱 나갈 때. 저장 버튼 없음, 「다른 이름으로 저장」 있음.
- 충돌: 마지막에 저장한 쪽이 덮어씀. 복귀/열기 때 다른 기기가 바꿨고 로컬 변경이 없으면 다시 읽기.
- 무제 = 작업 DB 그대로. 「저장」(위치 지정) 때 그 파일로.
- 설정은 전부 문서에 들어가 기기를 따라간다 — **작업 규칙**(반올림 · 하루 시작 · 쉬는 요일 · 레인 수 · 주 시작 · 타이머 자동 시작) 얘기.
- **기기 취향은 기기에**(관제 판단, 유저에 알림): 테마(`system`/`light`/`dark`) · 언어(기기/`en`/`ja`/`ko`/`fr`/`zh-Hans`) = 앱 컨테이너 `device.json` (`services/device_settings.dart`). 문서를 다른 기기에서 열어도 그 기기 화면은 안 바뀐다.

## 코드

| 파일 | 내용 |
|---|---|
| `models/document.dart` | `DocumentRef`(위치 · 이름 · 북마크) · `DocumentFingerprint` · `RecentDocument` · `touchRecent` · FNV-1a |
| `services/document_files.dart` | 플랫폼 경계 `DocumentFiles`(reopen · stat · readInto · replaceFrom) + 실경로 구현 `PathDocumentFiles` |
| `services/document_codec.dart` | `exportDocument`(isolate, VACUUM INTO) · `prepareImport`(isolate, 검사 + 마이그레이션) · `importDocumentInto` · `createEmptyDocumentSync` |
| `services/recovery_snapshots.dart` | 스냅샷 만들기 · 목록 · 30일 GC |
| `services/document_session.dart` | 위 전부를 묶는 상태 머신. 작업은 한 줄로 직렬 실행. `changes` 스트림(state / content) |

측정(36,000 태스크, 문서 4.2MB): 내보내기 60ms · 검사 37ms(둘 다 isolate) · 행 교체 250ms(메인 isolate, 열기·다시 읽기 때만).
실사용 규모는 훨씬 작다. 문제가 되면 행 교체를 별도 쓰기 연결의 isolate 로 옮긴다.

## 네이티브 (2단계, ⚠️iOS · macOS · Android 는 이 환경에서 컴파일 검증 불가)

채널 `anisched/documents` 하나, 모든 플랫폼이 같은 답 모양
`{status: granted|cancelled|missing|unavailable, location?, name?, bookmark?, size?, modifiedMs?, message?}`.
Dart 쪽은 `lib/src/platform/documents.dart` (`platform` 층: services 위, ui 아래 — 위젯 import 없음).

| 메서드 | 뜻 |
|---|---|
| `pick` | 열 문서 고르기 → 위치 · 이름 · 북마크 |
| `saveAs {sourcePath, name}` | 다 쓴 staging 파일을 사용자가 고른 곳에 **놓고** 위치를 답함 (`DocumentSession.saveAsPlaced`) |
| `reopen {location, bookmark}` | 재실행 후 권한 되살리기(Apple 북마크 → 새 북마크 / Android 영구 권한 확인) |
| `stat {location}` | 크기 · 수정시각, 없으면 `missing` |
| `readInto {location, destinationPath}` | 통째 복사해 오기 |
| `replaceFrom {location, sourcePath}` | 통째 교체 |

| 플랫폼 | 구현 (Anicel `qa_storage` 에서 옮김) |
|---|---|
| iOS (`ios/Runner/AppDelegate.swift`) | `UIDocumentPicker` 열기 · **내보내기(파일을 옮김 — iOS 엔 저장 패널이 없다)**, 보안 스코프 + `.minimalBookmark`, 코디네이터 읽기(`.withoutChanges`) · 쓰기(원본 `.forMoving` + 대상 `.forReplacing`) · 메타데이터(`.immediatelyAvailableMetadataOnly`) |
| macOS (`macos/Runner/MainFlutterWindow.swift`) | `NSOpenPanel`/`NSSavePanel`(시트), 저장 패널은 **쓴 뒤에** `.withSecurityScope` 북마크 발급, 같은 코디네이터. 샌드박스가 옆 temp 를 막으면 제자리 쓰기로 물러남. 권한: `files.user-selected.read-write` · `files.bookmarks.app-scope` |
| Android (`MainActivity.kt`) | `OPEN_DOCUMENT`/`CREATE_DOCUMENT` + `takePersistableUriPermission`, 스트림 복사(`.part` → rename), 쓰기 `"wt"`→`"w"` + `ftruncate`, stat = `SIZE` + `COLUMN_LAST_MODIFIED` |
| Windows · Linux | `file_selector` 열기/저장 대화상자 + `PathDocumentFiles` |

- 문서 형식 UTI `com.myoun.anisched.document`(확장자 `anisched`)를 iOS · macOS `Info.plist` 에 내보냄.
- UI 담당 몫: `AppLifecycleListener` hide/pause → `flush()`, resume → `resume()`; `changes` 의 `content` 에 화면 전부 다시 읽기;
  `lastSaveError` 표시; 열기 = `pickDocument()` → `openDocument`, 다른 이름으로 저장 = `saveAsPlaced(placeNewDocument, name: …)`;
  최근 파일 · 스냅샷 목록 화면. 작업 DB 경로와 같은 폴더에 `DocumentSession.open(files: platformDocumentFiles())`.
- 나중에: OS 가 건네는 `.anisched`(파일 앱/Finder 에서 열기 · 파일 연결) — Anicel `handed_files.dart` 참고.

## 웹 빌드 (미리보기 · 피드백용, 유저 2026-11-28)

- **갈래는 파일 이름으로**: 기기만의 것(`dart:io` · `dart:ffi` · `dart:isolate` · 네이티브 sqlite3 · path_provider)은 `*_io.dart` 에만.
  같은 이름의 파일이 `export '…_io.dart' if (dart.library.js_interop) '…_web.dart'` 로 고른다.
  `test/architecture/web_imports_test.dart` 가 `lib/main.dart` 에서 웹 갈래를 따라가며 위 라이브러리에 닿는 파일이 0개인지 확인(래칫).
- 시작: `lib/boot.dart` → 기기 `boot_io.dart`(앱 폴더 · 백그라운드 리더 · 파일 세션) / 웹 `boot_web.dart`. `main.dart` 는 공통.
- DB: `services/sqlite_backend.dart` 한 곳. 기기 = FFI + WAL, 웹 = `web/sqlite3.wasm`(sqlite3 3.9.2, `tool/fetch_sqlite_wasm.sh` 가 해시 확인)
  + **IndexedDB** VFS(이름 `anisched`, 파일 `/anisched.db`). OPFS 가 아니라 IndexedDB 인 이유: 워커 없이 한 스레드에서 동기 API 로
  되고 모든 브라우저(사파리 포함)에 있음 — 미리보기용으로 충분. 나머지 코드는 `CommonDatabase`(`package:sqlite3/common.dart`).
- 리더: 웹은 isolate 가 없어 `SyncCatalogueReader`(같은 스레드). 기기는 그대로 백그라운드.
- 문서: 웹 = `BrowserDocumentSession`. 작업 DB 가 브라우저에 남아 그 자체가 자동 저장(`flush` = IndexedDB 에 다 썼는지 기다림).
  「다른 이름으로 저장」 = `.anisched` **다운로드**, 「열기」 = **업로드**(file_selector), 「새로」 = 빈 문서. 다른 기기 비교 · 스냅샷 없음.
  파일 사이 이동은 메모리 VFS + `copyAllRows`(ATTACH 불가) — 같은 SQL 을 기기 테스트가 확인. 보낸 뒤 고친 것이 있으면 `dirty`.
  File System Access API(받은 파일에 바로 쓰기)는 크롬 계열만이라 **나중에**.
- 기기 설정(테마 · 언어 · 달 보기 `monthView`): 웹은 localStorage `anisched.device`.
- `web/` 의 index.html · manifest · 아이콘은 UI 소유, 데이터 쪽은 `web/sqlite3.wasm` 만.
- 빌드: `flutter build web --release --no-web-resources-cdn` (CanvasKit 을 빌드에 넣음 — CDN 이 막힌 곳 · 오프라인에서도 뜸).
  GitHub Pages 는 `--base-href /anisched/`. 64비트 정수 리터럴은 웹에서 컴파일 안 됨(FNV 시드는 실행 시 파싱 — 해시는 기기에서만).

## 문서가 아닐 때 (유저 2026-11-28 버그 보고 뒤)

`NotADocumentException.kind`: `empty`(0바이트 — 드라이브가 아직 안 내려받은 파일 · 빈 DB) · `notSqlite`(헤더 `SQLite format 3\0` 아님, 100바이트 미만으로 잘림) ·
`foreignApp`(다른 앱의 SQLite) · `damaged`(quick_check 실패 · 열기 실패) · `tablesDiffer` · `migrateFailed`(이행 중 SqliteException, 원래 메시지 보존).
진단: `size` · `head`(앞 16바이트) · `applicationId` · `userVersion` · `check` — `toString()` 에 모두 나온다. 화면은 kind 로 언어 표를 거쳐 보여 줄 것(UI).
v18 문서(겸용 · 빠짐 · 보관 · 리테이크 · 이벤트 · C 붙은 번호와 충돌 · 핀 · 순서 · 구간 · 요율 · 마감 회차)를 v20 으로 여는 테스트: `test/document_upgrade_test.dart`.

## 원본을 잃지 않는 저장 (유저 2026-11-28: 드라이브의 문서가 0바이트)

경위: 저장 상태로 문서를 연 채 앱을 강제 종료 → 종료 순간의 자동 저장이 SAF 로 문서를 "wt"(먼저 0으로 자름)로 연 뒤 프로세스가 죽음 → 하나뿐인 원본이 0바이트.
- `DocumentFiles.replacesAtomically`: Windows/Linux(임시파일 + rename) · iOS/macOS(NSFileCoordinator `.forReplacing` + `replaceItemAt`) = 원자 교체. Android SAF 스트림 = 아님.
- `flush()`(화면을 떠남 · 종료): 원자 교체가 아니면 **문서를 건드리지 않는다** — 작업은 로컬 DB 에 있고 dirty 가 디스크에 남아, 돌아올 때(`resume` 이 자동 저장을 건다) · 다음 시작 때 저장.
- 쓰기 직전 쓸 바이트 전체를 로컬 `last-written/<위치 해시>.anisched` + 메모(위치 · 크기 · 해시 · 쓰는 중)로 먼저 고정. 쓴 뒤 stat 크기 == 쓴 크기 확인(0.5초 뒤 한 번 더) — 다르면 `DocumentWriteMismatchException`, dirty 유지, 자동 재시도 2번.
- `resume()`(시작 직후 · 돌아올 때): 바인딩된 문서가 0바이트이거나, 이 기기가 쓰던 중이었고 크기가 다르며 문서로 읽히지 않으면 → 로컬 사본을 다시 써서 복구, `RemoteRepaired`. 다른 기기가 그 뒤 정상 저장한 문서(문서로 읽힘)는 건드리지 않는다.
- 열기에서 `NotADocumentKind.empty` 등이 나면 `restoreLastWritten(ref)` — 그 위치에 이 기기가 마지막으로 쓴 사본이 있으면 다시 쓰고 연다(없으면 false). 스냅샷(`snapshots`)도 그대로 쓸 수 있다.

## 클라우드 앱 너머의 문서 (유저 2027-01-01: 컴퓨터에서 고친 것이 폰에 안 보임)

원인: iOS · macOS · Android 의 `stat` 은 클라우드 앱이 **기억하는** 크기·시각이라 다른 기기의 저장 전 것일 수 있다. 「같음」이면 읽지 않아서 새 판을 받으러 가지 않았고, 저장 직전 확인도 같은 식이라 못 본 판을 덮어쓸 수 있었다.
- 「다른 기기가 저장했나」는 `DocumentSession._news` **한 곳**(돌아왔을 때 · 주기 확인 · 쓰기 직전이 모두 이것). `DocumentFiles.statIsCurrent` 가 아니면 stat 이 같아도 **내용을 읽어** 해시로 판정. 실경로도 돌아왔을 때와 쓰기 직전엔 읽는다(같은 초 · 같은 크기의 저장). 읽기가 안 되거나 10초 넘으면(오프라인) 바뀐 것 없음으로 본다.
- **내 저장이 빠진 판이 들어오면 그만큼 다시 얹는다**(유저 2027-01-02, 두 기기가 같은 순간 저장 · 공급자가 내 저장 전 판을 늦게 줌): 저장마다 변경 기록을 하루 남기고(`local_saves`, `UndoHistory.keepSavesFor`), 들어온 판의 `devices` 표에서 이 기기의 `saved_at` 을 보고 그 뒤 저장들을 다시 「안 쓴 변경」으로 돌려(`missedBy`) 합친다. 내 저장이 든 판을 읽은 뒤에도 하루는 지닌다(세 번째 기기가 옛 판으로 덮을 수 있다). 저장 시각은 기기 시계와 상관없이 늘 앞으로만 간다. 같은 문서를 손으로 다시 열 때도 같다. 스냅샷 되돌리기는 `devices` 표를 그대로 두므로 다른 기기가 자기 저장을 다시 얹지 않는다. ⚠️드라이브 웹에서 옛 버전을 되돌리면 하루 안의 저장은 다시 얹힌다 — 되돌리기는 앱의 스냅샷으로.
- 대답 없는 공급자: 읽기는 한 번에 하나, 기다림은 10초(stat 이 다르면 60초), 포기한 읽기가 늦게 오면 다시 확인. 저장은 막히지 않는다.
- 확인: `test/document_provider_test.dart`(순서별) · `test/document_cloud_walk_test.dart`(기기 3대 + 늦는 클라우드, 무작위 순서 — 끝나면 셋이 같고 빠진 작업이 없음).
- ⚠️남은 것: 세 기기가 거의 동시에 새 항목을 만들고 클라우드가 늦으면 드물게 같은 항목이 두 번 생길 수 있다(없어지는 것은 아님). 새 행 번호를 기기마다 「마지막+1」로 매기기 때문 — 겹치지 않는 번호로 바꾸면 없어진다.
- 이 기기가 전에 읽거나 쓴 판(`document.json` 의 `seen`, 최근 32개)을 stat 은 그대로인 채 다시 주면 새 소식이 아니다 — 올리는 중인 내 저장을 옛 판으로 되돌리지 않는다.
- 바뀌면 시스템이 알려 준다(`DocumentFiles.changes`, 화면 앞에 있을 때만): Apple `NSFilePresenter`(UIDocument 와 같은 방식, 공급자에게도 「보고 있음」이 전해짐) · Android `ContentObserver` + 읽기 전 `ContentResolver.refresh` · Windows/Linux 폴더 감시. 채널: `watch` · `unwatch {location}`, 거꾸로 `changed`. 안 알려 주는 공급자를 위해 30초 확인은 그대로.
- 한계: 컴퓨터의 클라우드 앱이 올리고 폰의 클라우드 앱이 받는 시간은 앱이 줄일 수 없다.
