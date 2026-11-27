# 모바일 일일 리포트 MVP 계획서

작성일: 2026-11-27  
결정: Auth보다 **요약 열람 앱을 먼저** 만든다.  
대상 앱: 기존 `saohud_mobile` (신규 생성 불필요)  
데이터 공급: `saohud_desktop` → Firestore `damagocci-saohud`

---

## 1. 목표 / 비목표

### 목표
- 폰에서 `users/{userId}/days/{yyyy-MM-dd}` 일일 요약을 읽어 **오늘·과거 하루 책상 리포트**를 보여준다.
- 데스크톱이 이미 올리는 필드만 사용한다. 스키마 변경 최소화.

### 비목표 (1차에 안 함)
- Firebase Auth
- 실시간 HUD / 라이브 스탯 미러링
- `records` 전체 타임라인 UI
- 카메라·YOLO·퀘스트 조작
- 푸시 알림·위젯

Auth는 리포트 화면이 검증된 뒤, 데스크톱·모바일에 함께 붙인다.

---

## 2. 전제 (이미 된 것)

| 항목 | 상태 |
|------|------|
| Firebase 프로젝트 | `damagocci-saohud` |
| Firestore 리전 | `asia-northeast3` |
| 데스크톱 업로드 | 기록 + 일일 요약 동작 확인됨 |
| 샘플 userId | `강승헌` |
| 모바일 프로젝트 | `saohud_mobile` 스캐폴드 존재 (Firebase 미연결) |

콘솔: https://console.firebase.google.com/project/damagocci-saohud/overview

---

## 3. 데이터 계약

### 경로
```
users/{userId}/days/{yyyy-MM-dd}          ← 일일 요약 (1차 읽기 전용)
users/{userId}/days/{yyyy-MM-dd}/records/{recordId}  ← 2차(상세)용, MVP 미사용
```

### 요약 문서 필드 (`DailySummary.toJson`)

| 필드 | 타입 | 모바일 용도 |
|------|------|-------------|
| `day` | string | 날짜 표시 |
| `userId` | string | 디버그/헤더 |
| `level` | int? | 레벨 |
| `sessionCount` | int | 세션 횟수 |
| `totalSessionSeconds` | int | 총 이용 시간 |
| `awaySeconds` | int | 자리비움 합 |
| `lastStats` | map? | HP/SP/MP/fatigue 스냅샷 |
| `eventCounts` | map\<string,int\> | 행동 횟수 TOP |
| `statusSeconds` | map\<string,int\> | 상태이상 지속 시간 |
| `sittingSampleCount` | int | (선택) 앉아있음 샘플 |
| `sampleCount` | int | (선택) |
| `recordCount` | int | (선택) 기록 건수 |
| `firstAt` / `lastAt` | int? | 활동 구간 |
| `updatedAt` | int | 마지막 동기화 시각 |
| `schema` / `config` | int | 호환 체크 |

### 표시 규칙
- 초 → `분` 또는 `시:분`으로 포맷
- `eventCounts` / `statusSeconds`는 값 내림차순 TOP 5~8
- 액션·상태 id는 한국어 라벨 맵 유지  
  예: `drink_water` → 물 마시기, `yawn` → 하품, `drowsy` → 졸음
- 문서 없음 → “이 날 기록이 없습니다” 빈 상태

### userId (Auth 전)
- 앱 첫 실행 시 이름 입력 (기본값 `강승헌`)
- `shared_preferences`에 저장
- 나중에 Auth uid로 교체할 때 이 키만 바꾸면 됨

---

## 4. 화면 구성 (MVP)

### A. 시작 / userId
- 이름 한 칸 + 시작 버튼
- 이미 저장돼 있으면 바로 오늘 리포트로

### B. 일일 리포트 (메인)
한 화면에 위에서 아래로:

1. **날짜 헤더** — 오늘 / 이전·다음 화살표 (또는 간단한 날짜 선택)
2. **요약 줄** — 레벨 · 세션 N회 · 이용 Xm · 자리비움 Xm
3. **스탯 스냅샷** — HP / SP / MP / 피로 (`lastStats`)
4. **행동 TOP** — `eventCounts` 리스트
5. **상태이상 시간** — `statusSeconds` 리스트
6. **푸터** — `updatedAt` (“데스크톱 동기화: HH:mm”)

### C. (선택, 1.1) 날짜 목록
- `users/{userId}/days` 컬렉션 list → 최근 N일 칩/리스트  
- 없어도 화살표로 날짜 ±1 하면 동작 가능

---

## 5. 기술 구성

### 패키지 (`saohud_mobile`)
- `firebase_core`, `cloud_firestore`
- `shared_preferences` (userId)
- (선택) `intl` 날짜/시간 포맷
- Riverpod는 데스크톱과 맞추고 싶으면 추가, MVP는 `StatefulWidget`/`FutureBuilder`로도 충분

### Firebase 연결
```bash
cd saohud_mobile
flutterfire configure --project=damagocci-saohud --platforms=ios,android --yes
```
- iOS/Android 앱을 같은 프로젝트에 등록
- `lib/firebase_options.dart` 생성

### 코드 뼈대 (권장 파일)
```
lib/
  main.dart                 # Firebase.initializeApp
  models/daily_summary.dart # Firestore map → 모델 (데스크톱과 필드명 동일)
  services/day_repository.dart
  screens/user_setup_screen.dart
  screens/day_report_screen.dart
  ui/labels.dart            # action/status 한국어 맵
```

### 읽기 예시
```dart
FirebaseFirestore.instance
  .collection('users').doc(userId)
  .collection('days').doc(day) // 'yyyy-MM-dd'
  .get();
```

쓰기 없음. 모바일은 **read-only**.

---

## 6. 작업 순서 (체크리스트)

### Phase 0 — 준비
- [ ] `saohud_mobile`에서 `flutterfire configure` (ios/android)
- [ ] `firebase_core` / `cloud_firestore` 의존성 추가
- [ ] 시뮬레이터 또는 실기에서 Firebase 초기화 성공 확인

### Phase 1 — 데이터 층
- [ ] `DailySummary` 모델 + `fromFirestore`
- [ ] `DayRepository.fetchDay(userId, day)`
- [ ] userId를 prefs에 저장/로드

### Phase 2 — UI
- [ ] userId 입력 화면
- [ ] 오늘 리포트 화면 (요약·스탯·이벤트·상태)
- [ ] 날짜 ±1 이동
- [ ] 로딩 / 빈 날 / 에러 상태

### Phase 3 — 다듬기
- [ ] 한국어 라벨 맵
- [ ] 시간·초 포맷
- [ ] 데스크톱에서 동기화 직후 당겨서 새로고침(수동 refresh) 확인

### Phase 4 — 검증
- [ ] `강승헌` / `2026-11-27` 문서가 앱에 표시되는지
- [ ] 과거일 `2026-11-26` 등 전환 확인
- [ ] 없는 날짜 빈 상태 확인

---

## 7. 수락 기준 (Done)

1. 앱 실행 → userId `강승헌` → 오늘 날짜 리포트가 Firestore와 숫자가 일치한다.  
2. 날짜를 바꾸면 해당 `days/{day}` 요약이 바뀐다.  
3. 모바일에서 Firestore에 **쓰기가 없다**.  
4. Auth 없이도 데모 가능하다.

---

## 8. Auth는 언제 / 어떻게 (후속)

리포트 MVP 검증 후:

1. Firebase Auth (이메일 또는 익명→계정 연결)
2. 데스크톱·모바일 모두 `request.auth.uid` 사용
3. Firestore 규칙:
   ```
   match /users/{userId}/{document=**} {
     allow read, write: if request.auth != null && request.auth.uid == userId;
   }
   ```
4. 기존 `users/강승헌` 데이터를 `users/{uid}`로 마이그레이션하거나,  
   `users/{uid}` 아래 `profile.displayName = 강승헌` 매핑

이 단계 전까지 규칙은 개발용으로 `users/**` 오픈 상태를 유지하되, **프로젝트 ID·데이터가 외부에 노출되지 않게** 주의한다.

---

## 9. 비용·동기화 메모

- 모바일은 화면 열 때 **문서 1건 get** (+ 날짜 바꿀 때마다 1건).
- 실시간 `snapshots()`는 MVP에서 필수는 아님. `get` + pull-to-refresh면 충분.
- 데스크톱은 기존처럼 30분 주기 + 세션 종료 시 업로드 유지.
- 예전 기획의 `live/status` 1분 스냅샷은 **이번 MVP 범위 밖** (원하면 리포트 다음 단계).

---

## 10. 바로 시작 명령

```bash
cd /Users/hayoung/Desktop/ToyProject/damagocci/saohud_mobile
flutter pub add firebase_core cloud_firestore shared_preferences intl
dart pub global activate flutterfire_cli
flutterfire configure --project=damagocci-saohud --platforms=ios,android --yes
```

이후 Phase 1~2 구현으로 들어가면 된다.
