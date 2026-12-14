# Chronos 로그 서버

로그라이크 게임 [Convergent Chrono](https://store.steampowered.com/app/5000900/Convergent_Chrono/)의 플레이 로그 수집 서버와 어드민 대시보드

![Java](https://img.shields.io/badge/Java-21-007396?logo=openjdk&logoColor=white)
![Spring Boot](https://img.shields.io/badge/Spring_Boot-4-6DB33F?logo=springboot&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)
![Docker Compose](https://img.shields.io/badge/Docker_Compose-2496ED?logo=docker&logoColor=white)
![Nginx](https://img.shields.io/badge/Nginx-009639?logo=nginx&logoColor=white)
![JavaScript](https://img.shields.io/badge/JavaScript-F7DF1E?logo=javascript&logoColor=black)
![Chart.js](https://img.shields.io/badge/Chart.js-FF6384?logo=chartdotjs&logoColor=white)
![Tailwind CSS](https://img.shields.io/badge/Tailwind_CSS-06B6D4?logo=tailwindcss&logoColor=white)
![Oracle Cloud](https://img.shields.io/badge/Oracle_Cloud-F80000?logo=oracle&logoColor=white)

## 개요

- 캡스톤 디자인 4인 팀 프로젝트. 서버, 어드민 대시보드 담당
- 게임 클라이언트(Unity)가 보낸 플레이 로그 수집·저장, 어드민 대시보드에서 집계
- Oracle Cloud(ARM) 서버에서 운영 중. 캡스톤 전시에서 실제 플레이 로그 수집

## 아키텍처

![아키텍처](docs/images/architecture.png)

- 게임 클라이언트: 플레이 로그를 15초마다 최대 20건씩 묶어 `POST /api/v1/logs`로 전송
- 어드민 대시보드: nginx가 HTML·JS 제공, 브라우저가 Spring Boot의 어드민 API 직접 호출
- PostgreSQL: 같은 서버 안에서만 접근 가능, 외부 미공개

## 기능

| 화면 | 내용 |
|---|---|
| 대시보드 | 오늘 접속자 수, 시작·완주한 판 수, 최근 14일 접속자 추이, 시간대별·난이도별 플레이 |
| 통계 | 층·스테이지별 진입, 클리어율, 평균 클리어 시간, 사망 |
| 유저 | 기기별 검색, 판 수, 최고 도달 층, 평균 판 시간, 이벤트 기록 |
| 수집 상태 | 마지막 수신 시각, 오늘·전체 수신 건수 |

<!-- 화면 캡처 추가 예정 -->

## 문서

| 문서 | 내용 |
|---|---|
| [클라이언트 로그 명세 v0.6](docs/chronos-client-log-spec-v0.6.html) | 이벤트 종류와 payload 기준 |
| [시스템 구조](docs/architecture.md) | 컨테이너, 포트, 방화벽, 비밀번호 전달 |
| [실행 가이드](docs/getting-started.md) | 실행, 백업, 오프라인 실행, 문제 해결 |
| [부하 테스트](loadtest/README.md) | k6 부하 테스트, 인덱스 실험 절차와 결과 |
| [지난 명세](docs/archive/) | 로그 명세 v0.5, 어드민 명세 v1, 설치 가이드 |
