# CenterNoti

macOS 멀티모니터 환경을 위한 iPhone 스타일 중앙 알림 노티바, 4모니터 시선 유도 효과, 영구 알림 보관함 유틸리티입니다.

## 주요 기능
- **`usernoted` 내부 DB 실시간 감시**: 방해금지(집중 모드) 상태 알림까지 누락 없이 수집
- **화면 확대(Zoom) 뷰포트 연동**: macOS 화면 확대 중에도 현재 보고 있는 확대 영역의 중앙과 테두리에 맞춰 노티바·글로우 자동 표시
- **커서 기준 중앙 iPhone 스타일 노티바**: 현재 마우스 커서가 있는 모니터 상단 중앙 / 정중앙 / 윈도우 상단 중앙 선택 가능
- **멀티모니터 시선 유도 효과**: 모든 모니터 테두리 글로우 / 전체 번쩍임 (색상, 두께, 강도, 지속 시간, 펄스 횟수 커스텀)
- **앱별 알림 색상 커스텀**: 보관함에서 팔레트 버튼으로 즉시 설정하고, 설정 화면에서 지정된 앱 목록만 별도 관리
- **좌우 드래그 제스처**: 왼쪽 드래그로 밀어내기(닫기), 오른쪽 드래그로 N분 뒤 다시 알림(스누즈)
- **로컬 영구 보관함**: SQLite 자동 저장, 키워드 검색, 앱별 필터, 수집 제외 앱, 클릭 시 원본 앱 전환
- **Mac 로그인 시 자동 실행 & GitHub 업데이트 확인**: 설정 화면에서 원클릭 등록 및 최신 릴리즈 확인

---

## 설치 방법 (GitHub Releases)

### 방법 1: DMG 설치 (추천)
1. [Releases 페이지](https://github.com/alexkme/center-noti/releases/latest)에서 최신 `CenterNoti-vX.Y.Z-macOS-arm64.dmg`를 다운로드해 더블클릭합니다.
2. 열린 창에서 `CenterNoti.app`을 `Applications` 폴더로 드래그합니다.
3. 애드혹 서명 앱이므로 최초 실행 전 터미널에서 아래 명령어로 Gatekeeper 격리 속성(`com.apple.quarantine`)을 해제하고 실행합니다:
   ```bash
   xattr -cr /Applications/CenterNoti.app && open /Applications/CenterNoti.app
   ```

### 방법 2: 터미널 한 줄 최신 버전 설치 / 업데이트 (ZIP)
```bash
curl -sL https://github.com/alexkme/center-noti/releases/latest/download/CenterNoti-v1.4.2-macOS-arm64.zip -o /tmp/CenterNoti.zip && \
pkill -x CenterNoti 2>/dev/null || true && \
rm -rf /Applications/CenterNoti.app && \
ditto -x -k /tmp/CenterNoti.zip /Applications && \
xattr -cr /Applications/CenterNoti.app && \
rm -f /tmp/CenterNoti.zip && \
open /Applications/CenterNoti.app
```

### 최초 실행 후 필수 권한
- 메뉴바 `CenterNoti` 팝오버 상단의 **권한 설정 열기**를 눌러 **시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한**에서 `CenterNoti`를 허용한 뒤 앱을 재실행하세요.

---

## 소스에서 빌드 및 DMG/ZIP 릴리즈 패키징
```bash
chmod +x scripts/build-release.sh
./scripts/build-release.sh 1.4.2 9
```
