# **💾 SAO HUD 데이터 저장 & 로컬 데이터베이스 아키텍처**

데스크탑(macOS/Windows) 앱 환경에서 카메라 AI 처리 부담을 최소화하면서 실시간 스탯, 행동 기록, 퀘스트, 일일/주간 리포트 데이터를 **어떤 구조로 어떻게 저장하는지** 정리한 데이터베이스 아키텍처 문서입니다.

## **1\. 데이터 저장 방식 선택 (Why Isar DB?)**

Flutter 데스크탑 개발 시 **Isar DB** (또는 Hive) 사용을 강력히 추천합니다.

* **초고속 성능:** C++ 엔지니어링 기반 NoSQL DB로, 초당 수천 건의 AI 감지 이벤트를 렌더링 병목(Lag) 없이 실시간 기록할 수 있습니다.  
* **크로스 플랫폼:** 별도의 SQLite 바이너리 설치 없이 데스크탑 앱 내부에 단일 파일 형태로 가볍게 포함됩니다.  
* **직관적인 Dart 객체 매핑:** Dart Class 위에 @Collection() 어노테이션만 붙이면 곧바로 DB 스키마가 생성됩니다.

## **2\. 저장 데이터 구조 (Database Schema)**

데이터베이스는 역할별로 총 4개의 메인 컬렉션(테이블)으로 구성됩니다.

       \[Isar Local Database\]  
         ├── 1\. StatHistory      (실시간 스탯 변화 & 피로도 타임라인)  
         ├── 2\. BehaviorEvents   (YOLO / MediaPipe가 감지한 개별 행동)  
         ├── 3\. QuestProgress    (일일 퀘스트 및 달성 현황)  
         └── 4\. DailySummaries   (로그아웃 시 정산되는 일일 종합 리포트)

### **ⓐ StatHistory (스탯 및 피로도 추이)**

**용도:** 일일/주간 리포트에서 HP/SP/MP/Fatigue 그래프를 그리기 위한 시계열 데이터

import 'package:isar/isar.dart';

part 'stat\_history.g.dart';

@collection  
class StatHistory {  
  Id id \= Isar.autoIncrement;

  late DateTime timestamp; // 기록 시간 (예: 10초\~1분 단위)

  late double hp;          // 엉덩이 체력 (0\~100)  
  late double sp;          // 수분 (0\~100)  
  late double mp;          // 스트레칭/자세 유지도 (0\~100)  
  late double fatigue;     // 피로도 (0\~100)  
    
  List\<String\>? activeDebuffs; // 해당 시점에 발동 중이던 평행사변형 디버프 목록  
}

### **ⓑ BehaviorEvents (AI 감지 행동 로그)**

**용도:** "언제 물을 마셨는지", "몇 시에 하품했는지", "부재 사유가 무엇이었는지" 기록

@collection  
class BehaviorEvent {  
  Id id \= Isar.autoIncrement;

  late DateTime timestamp;

  @Index()  
  late String eventType;   
  // 종류: 'DRINK\_WATER', 'STRETCH\_ARM', 'STRETCH\_NECK',   
  //      'YAWN', 'DROWSY', 'AWAY\_START', 'AWAY\_END', 'EAT\_SNACK'

  String? detail;        // 예: AWAY\_END 시 선택한 사유 ('MEAL', 'RESTROOM', 'MEETING')  
  double? confidence;    // AI 감지 신뢰도 (예: 0.88)  
}

### **ⓒ QuestProgress (일일 퀘스트 상태)**

**용도:** 오늘 달성해야 할 미션들의 진행도 관리

@collection  
class QuestProgress {  
  Id id \= Isar.autoIncrement;

  @Index()  
  late String dateKey;   // 날짜 키 (예: "2026-11-11")

  late String questId;   // 예: "HYDRATION\_4\_TIMES"  
  late int currentCount; // 현재 달성 수치 (예: 3\)  
  late int targetCount;  // 목표 수치 (예: 4\)  
  late bool isCompleted; // 완료 여부  
}

### **ⓓ DailySummaries (일일 정산 리포트)**

**용도:** LOG OUT 시 최종 생성되는 하루 종합 성과표

@collection  
class DailySummary {  
  Id id \= Isar.autoIncrement;

  @Index(unique: true)  
  late String dateKey;       // 예: "2026-11-11"

  late int totalWorkMinutes; // 총 착석 작업 시간 (분)  
  late int focusScore;       // 종합 몰입 점수 (0\~100)  
    
  late int waterCount;       // 물 마신 횟수  
  late int stretchCount;     // 스트레칭 횟수  
  late int yawnCount;        // 하품/졸음 감지 횟수  
  late int awayCount;        // 자리 비움 횟수  
}

## **3\. 데이터 기록 흐름 (Data Life Cycle)**

\[1. AI / 센서 감지\] ➔ YOLO/MediaPipe에서 "물 마심" 또는 "하품" 이벤트 발생  
        │  
        ▼  
\[2. 메모리 상의 스탯 변경\] ➔ Provider/Riverpod으로 HP/SP/Fatigue 실시간 계산  
        │  
        ├──► (실시간 UI 업데이트: HUD 게이지/디버프 아이콘 반응)  
        │  
        ▼ (Throttling 적용: 30초\~1분 주기 또는 주요 이벤트 발생 시)  
\[3. Isar DB 비동기 저장\] ➔ \`BehaviorEvent\` & \`StatHistory\` 레코드 추가  
        │  
        ▼  
\[4. LOG OUT / 일과 마감\] ➔ 오늘 하루치 기록을 집계하여 \`DailySummary\` 1건 생성

## **4\. Flutter 서비스 구현 코드 예시**

Isar DB를 초기화하고 스탯 변화 및 이벤트를 비동기로 저장하는 헬퍼 클래스입니다.

import 'package:isar/isar.dart';  
import 'package:path\_provider/path\_provider.dart';

class LocalStorageService {  
  static late Isar isar;

  // DB 초기화 (앱 시작 main.dart에서 실행)  
  static Future\<void\> init() async {  
    final dir \= await getApplicationDocumentsDirectory();  
    isar \= await Isar.open(  
      \[  
        StatHistorySchema,  
        BehaviorEventSchema,  
        QuestProgressSchema,  
        DailySummarySchema,  
      \],  
      directory: dir.path,  
      name: 'sao\_hud\_db',  
    );  
  }

  // 1\. AI 감지 이벤트 저장 (예: 물 마심, 하품 등)  
  static Future\<void\> logEvent(String eventType, {String? detail}) async {  
    final event \= BehaviorEvent()  
      ..timestamp \= DateTime.now()  
      ..eventType \= eventType  
      ..detail \= detail;

    await isar.writeTxn(() async {  
      await isar.behaviorEvents.put(event);  
    });  
  }

  // 2\. 주기적 스탯 스냅샷 저장 (1분 간격)  
  static Future\<void\> saveStatSnapshot({  
    required double hp,  
    required double sp,  
    required double mp,  
    required double fatigue,  
    required List\<String\> debuffs,  
  }) async {  
    final snapshot \= StatHistory()  
      ..timestamp \= DateTime.now()  
      ..hp \= hp  
      ..sp \= sp  
      ..mp \= mp  
      ..fatigue \= fatigue  
      ..activeDebuffs \= debuffs;

    await isar.writeTxn(() async {  
      await isar.statHistorys.put(snapshot);  
    });  
  }

  // 3\. 오늘 하루의 스탯 데이터 읽기 (리포트 차트용)  
  static Future\<List\<StatHistory\>\> getTodayStatHistory() async {  
    final now \= DateTime.now();  
    final startOfDay \= DateTime(now.year, now.month, now.day);

    return await isar.statHistorys  
        .filter()  
        .timestampGreaterThan(startOfDay)  
        .findAll();  
  }  
}

## **5\. 요약 및 데이터 백업 전략**

1. **저장 위치:** 사용자의 데스크탑 문서 폴더 내 sao\_hud\_db.isar 파일에 단일 로컬 데이터베이스로 저장됩니다.  
2. **부하 최소화:** 매 프레임마다 DB에 쓰지 않고, **메모리에 들고 있다가 30초\~1분 주기 혹은 특이 이벤트(물 마시기, 일어남, 부재 복귀) 시에만 DB에 비동기 수집**하여 CPU/디스크 부하가 전혀 없습니다.  
3. **개인정보 보호:** 외부 서버로 카메라 영상이나 기록이 전송되지 않고 **100% 사용자 기기 로컬**에만 안전하게 보관됩니다.