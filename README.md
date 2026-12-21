# AnkiWidget

macOS 메뉴바 상주형 우측 하단 플로팅 Anki 스텔스 학습 위젯 (Swift + AnkiConnect).

## 주요 기능
- 맥북 내장 디스플레이 우측 하단 자동 배치 (`LSUIElement` Dock 숨김)
- AnkiConnect(`127.0.0.1:8765`) 연동 카드 학습 및 오디오 재생
- `Again` / `Good` 전용 간소화 평가 및 이전 카드 되돌리기 (`Undo`)
- 투명도 조절 및 마우스 호버 은신 모드
- 3분 주기 및 앱 종료 시 Anki 서버 자동 동기화

## 단축키
- `⌥Space` (`Option + Space`): 위젯 즉시 숨김 / 표시 (전역 Boss Key)
- `2`: 정답 보기 (위젯 표시 중 최우선 적용)
- `1` / `3`: `Again` / `Good` 선택
- `⌘Z` (`Command + Z`): 이전 카드로 되돌리기

## 사전 준비 및 빌드
1. Anki 데스크톱 실행 후 **AnkiConnect** 애드온 설치 및 Anki 재시작.
2. 빌드 및 실행:
```bash
./build_app.sh
open AnkiWidget.app
```
