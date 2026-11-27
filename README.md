# SAO HUD (Damagocci) — 프로젝트 소스코드

웹캠 기반 온디바이스 AI(YOLO26 + MediaPipe)로 데스크톱 사용자의 행동과 자세를 실시간 분석하고, 게임 HUD(HP/SP/MP/Fatigue) 및 일일 리포트로 시각화하는 프로젝트의 소스코드입니다.

---

## 폴더 구성

| 번호 | 폴더명 | 설명 |
| :---: | :--- | :--- |
| `01` | **`01_yolo_model/`** | 커스텀 YOLO26(6클래스: `person`, `bottle`, `cup`, `snack`, `cocacola`, `pepsi`) 데이터 병합·학습·ONNX 변환 스크립트 및 학습 YAML 설정 |
| `02` | **`02_python_backend/`** | FastAPI + WebSocket + ONNX Runtime + MediaPipe 기반 실시간 비전 분석 백엔드, 최종 학습 모델(`.onnx`, `.task`) 및 비전 판정 트리 문서(`docs/VISION_DECISION_TREE.md`) |
| `03` | **`03_saohud_desktop/`** | Flutter Desktop(macOS/Windows/Linux) 기반 SAO HUD 오버레이·스탯·퀘스트·로컬 저장 및 Firestore 일일 요약 동기화 앱 |
| `04` | **`04_saohud_mobile/`** | Flutter Mobile(iOS/Android) 기반 Firestore 일일 리포트 조회 전용(Read-Only) 모바일 앱 |
| `05` | **`05_run_scripts/`** | 백엔드 및 데스크톱 클라이언트 통합 실행 스크립트(`run_all.sh`) |
| `06` | **`06_docs/`** | 개발 로드맵, 로컬 DB 아키텍처, Firebase 무료 플랜 최적화 전략, 모바일 리포트 MVP 설계 문서 |

---

## 포함 모델 가중치 안내

실행에 필요한 최종 학습 모델은 `02_python_backend/models/`에 포함되어 있습니다.

- **`yolo26n.onnx`** (9.4 MB): 최종 6클래스(`person`, `bottle`, `cup`, `snack`, `cocacola`, `pepsi`) 통합 학습 모델(`yolo26_merged_colacup_v2`, mAP50 **0.751**, mAP50-95 **0.524**)에서 변환한 최종 ONNX 가중치
- **`face_landmarker.task`** (3.6 MB): MediaPipe 얼굴 랜드마크 모델 (하품, 졸음 끄덕임, 목 스트레칭, 저작 감지)
- **`pose_landmarker_lite.task`** (5.5 MB): MediaPipe 포즈 랜드마크 모델 (착석/기립, 팔/허리 스트레칭, 손-입 커버 및 음용 감지)

---

## 빠른 실행 가이드

### 1. Python 비전 백엔드 (`02_python_backend`)
```bash
cd 02_python_backend
# macOS
./setup_mac.sh
./run_mac.sh
# Windows
setup_win.bat
run_win.bat
```

### 2. Flutter 데스크톱 HUD (`03_saohud_desktop`)
```bash
cd 03_saohud_desktop
flutter pub get
flutter run -d macos   # 또는 -d windows
```

### 3. Flutter 모바일 리포트 앱 (`04_saohud_mobile`)
```bash
cd 04_saohud_mobile
flutter pub get
flutter run
```

---

## 제외된 파일 안내

제출 용량 최적화 및 재현성을 위해 가상환경(`.venv`, `venv`), 빌드 산출물(`build`, `.dart_tool`), 캐시(`__pycache__`, `.DS_Store`), 임시/백업 파일 및 대용량 학습 데이터셋(`04. 데이터셋.zip`에 별도 수록)은 제외되었습니다.

---

## Firebase 설정 안내

공개 저장소 보안을 위해 Firebase 클라이언트 설정 파일(`firebase_options.dart`, `google-services.json`, `GoogleService-Info.plist`, `.firebaserc`)은 `.gitignore`로 제외되어 있습니다.  
데스크톱/모바일 앱에서 Firebase 동기화를 사용하려면 각 Flutter 폴더에서 아래 명령으로 본인 프로젝트 설정을 생성해 주세요.

```bash
flutterfire configure --project=<your-firebase-project-id>
```
