# AnkiWidget Agent Guidelines

## Build & Restart
- 코드 변경 반영 후 항상 앱을 재빌드하고 재시작한다.
  1. `./build_app.sh` 실행
  2. 기존 실행 프로세스 정상 종료(동기화 포함) 후 새 번들 실행:
     ```bash
     osascript -e 'if application id "com.local.AnkiWidget" is running then tell application id "com.local.AnkiWidget" to quit' || true
     sleep 1
     if pgrep -x AnkiWidget >/dev/null; then pkill -x AnkiWidget || true; sleep 0.5; fi
     open AnkiWidget.app
     ```
  3. `pgrep -fl AnkiWidget`로 재시작된 프로세스 실행 여부 확인

## Git Commit & Push
- 코드 또는 문서 수정 반영 후 변경 사항을 커밋하고 원격 레포(`origin`)에 항상 push한다.
  1. `git status` 및 `git diff`로 의도치 않은 파일/민감정보 포함 여부 확인
  2. 변경 파일 스테이징 및 Conventional Commits 형식으로 커밋
  3. 현재 브랜치(`origin/main`)에 `git push` 실행

