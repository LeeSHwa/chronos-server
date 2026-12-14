# 로그 수집 API 부하 테스트

`POST /api/v1/logs`가 동시 요청을 어디까지 버티는지 재고, 병목을 고친 뒤 다시 잽니다.
로그 형식은 [클라이언트 로그 명세 v0.6](../docs/chronos-client-log-spec-v0.6.html)을 따릅니다.

| 파일 | 내용 |
|---|---|
| `ingest.js` | k6 스크립트. 가상 유저 1명 = 클라이언트 1대가 v0.6 이벤트 20건씩 묶어 보냄 |
| `../docker-compose.loadtest.yml` | 테스트용 오버라이드. 전용 DB 볼륨, CPU·메모리 제한, 실험용 서버 설정 |

명령은 전부 PowerShell에서 **저장소 루트**(`docker-compose.yml`이 있는 곳) 기준입니다.

## 준비

**k6 설치** (처음 한 번)

```powershell
winget install k6 --source winget
```

설치 후 PowerShell을 새로 열고 확인합니다.

```powershell
k6 version
```

**이미지 빌드** (코드를 바꿨을 때마다)

```powershell
docker compose build
```

## 테스트 스택 켜고 끄기

**켜기** — 실제 로그 볼륨(`chronos-pgdata`) 대신 테스트 볼륨(`chronos-pgdata-loadtest`)을 붙입니다.

```powershell
docker compose -f docker-compose.yml -f docker-compose.loadtest.yml up -d
```

**테스트 데이터 비우기** — 측정마다 빈 DB에서 시작합니다.

```powershell
docker compose -f docker-compose.yml -f docker-compose.loadtest.yml down
```

```powershell
docker volume rm chronos-pgdata-loadtest
```

**평소 스택으로 돌아가기**

```powershell
docker compose up -d
```

⚠️ `down -v`는 쓰지 않습니다. 평소 스택에서 쓰면 실제 로그 볼륨이 지워집니다.

## 0단계 — 더미 적재 확인

테스트 볼륨에 더미 로그(v0.6, 1만여 건)를 넣고 어드민 화면에서 눈으로 확인합니다.

```powershell
$env:LOADTEST_PROFILE = "local"
```

```powershell
docker compose -f docker-compose.yml -f docker-compose.loadtest.yml up -d
```

http://localhost:8081 에서 확인합니다.

- 대시보드와 통계에 숫자가 나오는지
- 유저 검색 → 유저 상세에서 사망 원인(피격·장판·OC 소진), 재화 잔량이 보이는지
- 2층 스테이지(2-1 ~ 2-B)가 통계에 나오는지

확인이 끝나면 프로필을 끄고 테스트 데이터를 비웁니다.

```powershell
Remove-Item Env:LOADTEST_PROFILE
```

그다음 위의 "테스트 데이터 비우기"를 실행합니다.

## 1단계 — 지금 코드 그대로 (기준선)

지금 `LogService`는 배치 안의 이벤트를 한 건씩 INSERT하고 트랜잭션이 없습니다.
요청 하나에 DB 왕복 20번, 커넥션 대여·반납 20번이 일어납니다.

**1. 빈 테스트 스택을 켭니다.** (`LOADTEST_PROFILE`, `HIKARI_LOG_LEVEL`이 꺼진 상태인지 확인)

서버가 다 뜬 뒤에 k6를 시작합니다. `up -d`는 컨테이너가 켜지면 바로 끝나지만 Spring이 준비되는 데는 6초쯤 더 걸립니다.
그 사이에 쏘면 연결이 거절돼 실패가 순식간에 수천 건 쌓입니다(12/6 첫 시도에서 실패율 54%).
아래 로그에 `Started Application`이 보이면 `Ctrl+C`로 빠져나옵니다. 서버는 계속 돕니다.

```powershell
docker logs -f chronos-server
```

**2. 컨테이너 CPU·메모리를 다른 창에 띄워 둡니다.**

```powershell
docker stats
```

**3. 부하를 겁니다.** 기본값은 가상 유저 50 → 100 → 200 → 400명으로 1분씩 올립니다.

```powershell
k6 run loadtest/ingest.js
```

**4. 결과를 아래 표에 적습니다.** k6 요약에서 볼 값:

| k6 항목 | 뜻 |
|---|---|
| `http_reqs` 의 `/s` | 초당 요청 수. × 20 하면 초당 저장한 로그 수 |
| `http_req_duration` 의 `p(95)` | 요청 95%가 이 시간 안에 끝남 |
| `http_req_failed` | 실패율 |

가상 유저는 쉬지 않고 보냅니다(`SLEEP=0`). 실제 클라는 15초에 한 번 보내므로,
`요청/s × 15`가 "매번 20건을 꽉 채워 보내는 클라 몇 대 분량인가"입니다.

## 커넥션 풀 들여다보기 (측정과 따로)

요청이 DB 커넥션을 기다리는 모습을 눈으로 볼 때만 씁니다.
풀 로그를 켜면, 풀이 꽉 찬 동안 커넥션을 기다리는 요청마다 한 줄씩 찍혀 초당 수천 줄이 됩니다.
로그를 찍는 데 서버 CPU가 들기 때문에 **수치를 재는 실행에서는 켜지 않습니다.**

**1. 풀 로그를 켜고 테스트 스택을 다시 올립니다.**

```powershell
$env:HIKARI_LOG_LEVEL = "DEBUG"
```

```powershell
docker compose -f docker-compose.yml -f docker-compose.loadtest.yml up -d
```

**2. 서버 로그를 다른 창에 띄웁니다.**

```powershell
docker logs -f --tail 20 chronos-server
```

**3. 짧게 부하를 겁니다.** 가상 유저 30명까지 30초.

```powershell
$env:STAGES = "30:30s"
```

```powershell
k6 run loadtest/ingest.js
```

로그는 이렇게 읽습니다.

```
HikariPool-1 - Connection not added, stats (total=10/10, idle=0/10, active=10, waiting=22)
```

| 값 | 뜻 |
|---|---|
| `total=10/10` | 만들어 둔 커넥션 수 / 최대 풀 크기 |
| `idle=0/10` | 놀고 있는 커넥션 수 / 유지하려는 최소 유휴 수 |
| `active=10` | 지금 쿼리에 쓰이고 있는 커넥션 수 |
| `waiting=22` | 커넥션이 날 때까지 줄 서 있는 요청 수 |

- `Connection not added`는 에러가 아닙니다. 풀이 이미 최대라 커넥션을 더 만들지 않았다는 뜻입니다.
- `waiting`도 실패가 아니라 줄입니다. 한 번의 대기가 30초(`connection-timeout` 기본값)를 넘으면
  그때 에러가 나고, k6의 `http_req_failed`에 잡힙니다.
- 톰캣 스레드가 200개라 `waiting`은 190 근처까지만 올라갑니다. 그 이상의 요청은 톰캣 앞에서 기다립니다.

**4. 끝나면 끄고, 테스트 스택을 다시 올립니다.**

```powershell
Remove-Item Env:HIKARI_LOG_LEVEL, Env:STAGES
```

```powershell
docker compose -f docker-compose.yml -f docker-compose.loadtest.yml up -d
```

## 2단계 — 병목을 고치고 같은 조건으로 다시

1단계에서 본 병목을 고칩니다. 예: 배치를 `batchUpdate` 한 번으로 넣고 트랜잭션으로 묶기.
이미지를 다시 빌드하고, 테스트 데이터를 비운 뒤, 1단계와 **같은 명령**으로 다시 잽니다.

## 3단계 — 설정 맞추기, 운영 서버 사양으로 재기

커넥션 풀과 톰캣 스레드를 바꿔 가며 잽니다. 값을 바꾼 뒤 테스트 스택을 다시 `up -d` 해야 적용됩니다.

```powershell
$env:HIKARI_POOL_SIZE = "20"
```

```powershell
$env:TOMCAT_MAX_THREADS = "50"
```

운영 서버(Oracle Cloud, ARM)와 같은 CPU·메모리로 제한해서 잽니다. 값은 실제 인스턴스 사양으로 넣습니다.

```powershell
$env:SERVER_CPUS = "1"; $env:SERVER_MEMORY = "1g"; $env:DB_CPUS = "1"; $env:DB_MEMORY = "1g"
```

로컬 PC(x86)는 CPU 1개의 성능이 ARM 서버와 다릅니다. 로컬 결과는 **같은 PC 안에서 전후 비교**로만 쓰고,
"운영 서버가 몇 TPS를 버티나"는 운영 서버에 대고 다른 PC에서 k6를 돌려서 잽니다.

```powershell
$env:BASE_URL = "http://<서버 IP>:8080"
```

## 인덱스 실험 — 실험 데이터 고정

인덱스 전후를 **똑같은 데이터**로 비교하려고, 한 번 만든 데이터를 파일로 떠 두고 매번 되살립니다.

**1. 빈 테스트 스택에서 k6를 기본값으로 한 번 돌립니다.** (12/6 기준 약 148만 건. 이 실행이 곧 1단계 기준선입니다)

**2. 로그 시각을 지난 30일에 흩어 둡니다.** 이유와 방법은 `spread-time.sql` 주석 참고.

```powershell
docker cp loadtest/spread-time.sql chronos-postgres:/tmp/spread-time.sql
```

```powershell
docker exec chronos-postgres psql -U postgres -d chronos -f /tmp/spread-time.sql
```

**3. 떠 둡니다.** (`loadtest/data/`는 git에 올라가지 않음)

```powershell
docker exec chronos-postgres pg_dump -U postgres -d chronos -Fc -f /tmp/seed.dump
```

```powershell
New-Item -ItemType Directory -Force loadtest/data
```

```powershell
docker cp chronos-postgres:/tmp/seed.dump loadtest/data/seed.dump
```

⚠️ `pg_dump ... > 파일`로 받지 않습니다. Windows PowerShell 5.1의 `>`는 출력을 UTF-16 텍스트로 바꿔 써서 바이너리 덤프가 깨집니다.

**되살리기** — 측정 전마다. `--clean`이 테이블을 지우고 다시 만들므로 그사이 넣은 인덱스도 같이 사라집니다.

```powershell
docker cp loadtest/data/seed.dump chronos-postgres:/tmp/seed.dump
```

```powershell
docker exec chronos-postgres pg_restore -U postgres -d chronos --clean --if-exists /tmp/seed.dump
```

```powershell
docker exec chronos-postgres psql -U postgres -d chronos -c "ANALYZE game_events;"
```

## 인덱스 실험 — 측정

"실험 데이터 고정"을 마친 상태에서 시작합니다. 명령은 전부 저장소 루트 기준입니다.

### 1. 조회 쪽: 쿼리별 DB 시간

어드민 API가 쓰는 쿼리 18개를 `EXPLAIN (ANALYZE, BUFFERS)`로 돌립니다. 읽는 법은 `explain-queries.sql` 맨 위 주석에 있습니다.
**두 번 돌리고 두 번째 결과를 씁니다.** 첫 번째는 디스크에서 읽느라 느리게 나옵니다.

```powershell
docker cp loadtest/explain-queries.sql chronos-postgres:/tmp/explain-queries.sql
```

```powershell
docker exec chronos-postgres psql -U postgres -d chronos -f /tmp/explain-queries.sql -o /tmp/explain.txt
```

```powershell
New-Item -ItemType Directory -Force loadtest/results
```

```powershell
docker cp chronos-postgres:/tmp/explain.txt loadtest/results/explain-0-before.txt
```

쿼리 이름과 실행 시간만 모아 봅니다.

```powershell
Select-String -Path loadtest/results/explain-0-before.txt -Pattern "=====|Execution Time"
```

### 2. 조회 쪽: API 응답 시간

```powershell
powershell -ExecutionPolicy Bypass -File loadtest/measure-api.ps1
```

### 3. 인덱스를 하나씩 넣고 1·2를 다시

한 번에 하나씩 넣어야 어느 인덱스가 어디에 효과를 냈는지 갈라 볼 수 있습니다.
`\timing`은 만드는 데 걸린 시간을 보여줍니다. 넣은 뒤에는 결과 파일 이름의 번호를 올려 저장합니다(`explain-1-...txt`).

```powershell
docker exec chronos-postgres psql -U postgres -d chronos -c "\timing on" -c "CREATE INDEX idx_ge_client_time ON game_events (client_time);" -c "ANALYZE game_events;"
```

후보와 가설:

| 순서 | 인덱스 | 기대 |
|---|---|---|
| 1 | `(client_time)` | **효과 없음.** 쿼리 조건이 `LEAST(client_time, server_time)`라 컬럼 인덱스를 못 씀. 일부러 넣어 Seq Scan이 그대로인 걸 확인 |
| 2 | `((LEAST(client_time, server_time)))` | 오늘·최근 7일 같은 시간 범위 쿼리 |
| 3 | `(user_id, id)` | 유저 요약·최고 도달·평균 런 시간·이벤트 목록 |
| 4 | `(event_type, (LEAST(client_time, server_time)))` | 이벤트 종류 + 시간 범위 (런 시작 수, DAU) — 2번과 비교 |
| 5 | `(server_time)` | 수집 상태의 "오늘 받은 건수" (같은 쿼리의 전체 건수는 그대로 전체 스캔) |

인덱스로 안 되는 쿼리: 최근 유저 10명(유저 전체를 묶어야 함), 유저 검색(`CAST ... LIKE`), 전체 건수(`COUNT(*)`).

인덱스 크기:

```powershell
docker exec chronos-postgres psql -U postgres -d chronos -c "\di+ game_events*"
```

인덱스를 지우고 처음으로 돌아가려면 "되살리기"를 합니다.

### 4. 쓰기 쪽: 인덱스가 있을 때 수집 처리량

1단계 기준선과 조건을 맞춥니다. 빈 DB에 인덱스만 먼저 만든 뒤 같은 k6 명령을 돌립니다.

1. "테스트 데이터 비우기"로 볼륨을 지우고 테스트 스택을 켭니다. `Started Application`을 확인합니다.
2. 최종으로 고른 인덱스를 3번의 `CREATE INDEX` 명령으로 만듭니다. 빈 테이블이라 바로 끝납니다.
3. `k6 run loadtest/ingest.js` 결과를 1단계 기준선과 비교해 결과 표에 적습니다.

## 실험 손잡이

| 환경변수 | 기본값 | 대상 |
|---|---|---|
| `STAGES` | `50:1m,100:1m,200:1m,400:1m,0:20s` | k6. 가상 유저 수와 시간 |
| `BATCH` | `20` | k6. 요청 하나에 담는 이벤트 수 |
| `SLEEP` | `0` | k6. 요청 사이 쉬는 초. `15`면 실제 클라 한 대와 같은 속도 |
| `BASE_URL` | `http://localhost:8080` | k6. 요청 보낼 서버 |
| `HIKARI_POOL_SIZE` | `10` | 서버. 커넥션 풀 크기 |
| `TOMCAT_MAX_THREADS` | `200` | 서버. 요청 처리 스레드 수 |
| `HIKARI_LOG_LEVEL` | `INFO` | 서버. `DEBUG`면 풀 상태 로그가 찍힘. 관찰할 때만 |
| `LOADTEST_PROFILE` | (없음) | 서버. `local`이면 부팅 때 더미 적재 |
| `SERVER_CPUS` / `SERVER_MEMORY` | `2` / `2g` | 서버 컨테이너 제한 |
| `DB_CPUS` / `DB_MEMORY` | `2` / `2g` | DB 컨테이너 제한 |

`$env:` 값은 그 PowerShell 창을 닫을 때까지 유지됩니다. 지울 때는 `Remove-Item Env:이름`.

## 결과

| 날짜 | 단계 | 변경 내용 | 제한 (서버 / DB) | 풀 / 스레드 | 최대 VU | 요청/s | p95 | 실패율 | 메모 |
|---|---|---|---|---|---|---|---|---|---|
| 2026-11-16 | 1 (참고) | 기준선. 풀 로그 DEBUG 켜짐, 더미 1.1만 건이 있는 DB | 2 CPU 2g / 2 CPU 2g | 10 / 200 | 400 | 122.8 | 3.21s | 0% | 처리량은 VU 35명 전에 이미 한계(약 130/s). 그 뒤로는 응답 시간만 늘어남. 서버 CPU 200% |
| 2026-12-06 | 1 | 기준선 (풀 로그 끔, 빈 DB). 인덱스는 PK뿐, 이벤트 한 건씩 INSERT | 2 CPU 2g / 2 CPU 2g | 10 / 200 | 400 | 284.6 | 1.44s | 0% | 요청 7.4만 = 로그 148만 건(테이블 900MB). 평균 500ms, 중간값 334ms, 최대 4.23s. 풀 로그를 끄니 11/16(122.8/s)보다 2.3배. 이 DB를 인덱스 실험 데이터로 씀 |

### 대시보드 조회 시간

로그가 쌓인 뒤 어드민 API가 얼마나 걸리는지. `curl`로 3번씩 잰 값입니다.

| 날짜 | DB 상태 | `/stats/overview` | `/stats/floors` | 메모 |
|---|---|---|---|---|
| 2026-11-16 | 65만 건 (98%가 오늘), 인덱스는 PK뿐 | 2.0~4.5s | 1.8s | overview의 쿼리 8개가 모두 테이블 전체 스캔. 난이도별 집계 1.0s, 시간대별 0.4s, 최근 유저 0.3s |

### 인덱스 실험 (2026-12-06)

조건: 로그 148만 건(900MB, 11/6~12/6에 흩어 둠, "오늘" 데이터는 1.5%), 서버·DB 각 2 CPU 2g.
쿼리 시간은 `explain-queries.sql`을 두 번 돌린 뒤 두 번째 값, API는 데운 뒤 5번 잰 중간값.
원본은 `results/` (`explain-N-*.txt`, `api-N-*.txt`, `k6-*.txt`).

**인덱스를 하나씩 넣은 순서와 API 중간값 (ms)**

| 단계 | 넣은 인덱스 (크기, 만드는 시간) | overview | floors | users/{id} | users/{id}/events |
|---|---|---|---|---|---|
| 0 | 없음 (PK 32MB) | 1620 | 1282 | 364 | 20 |
| 1 | `(client_time)` 14MB, 0.6s | 1702 | 1679 | 384 | 18 |
| 2 | 1을 지우고 `((LEAST(client_time, server_time)))` 14MB, 0.5s | 726 | **2032** | 440 | 18 |
| 3 | + `(user_id, id)` 45MB, 0.7s | 692 | 1913 | 15 | 9 |
| 4 | + `(event_type, (LEAST(client_time, server_time)))` 34MB, 1.1s | 582 | 1592 | 22 | 9 |
| 5 | + `(server_time)` 32MB, 0.5s | 569 | 1628 | 22 | 9 |
| 6 | 5를 지우고 `plan_cache_mode = force_custom_plan` | **572** | **1043** | **27** | **11** |

**쿼리별 DB 시간 (ms, 0단계 → 4단계)**

| 쿼리 | 전 | 후 | 탄 인덱스 |
|---|---|---|---|
| 오늘 런 시작 수 | 124.6 | 2.8 | `(event_type, LEAST)` |
| 오늘 완주 수 | 160.4 | 1.5 | `(event_type, LEAST)` |
| 오늘 시간대별 | 168.5 | 20.8 | `LEAST` |
| 오늘 난이도별 | 191.6 | 39.4 | `LEAST` |
| 오늘 플레이 수 | 118.9 | 16~42 | `LEAST` |
| 최근 7일 런 시작 수 (층별 통계) | 126.2 | 42.0 | `(event_type, LEAST)` |
| 유저 요약 | 131.2 | 53~73 | `(user_id, id)` |
| 유저 최고 도달 | 158.9 | 17.3 | `(user_id, id)` |
| 유저 평균 런 시간 | 121.4 | 11.5~20 | `(user_id, id)` |
| 최근 접속 유저 10명 | 777 | 650 | 없음 (유저 전체를 묶음) |
| 층별 집계 (7일) | 641 | 468 | 없음 (7일 = 전체의 21%, 전체 스캔이 맞음) |
| 유저 검색 (`CAST ... LIKE`) | 151 | 139 | 없음 |
| 수집 상태 (`COUNT(*)` 포함) | 186 | 148 | 없음 |

DAU 관련 두 쿼리는 k6가 `ACCOUNT_LOGIN`을 보내지 않아 0건이라 비교에서 뺐다.

**알게 된 것**

1. **컬럼에 건 인덱스는 식으로 감싼 조건에 안 쓰인다.** 집계 조건이 `LEAST(client_time, server_time) >= ?`라
   `client_time` 인덱스(1단계)는 어느 쿼리에서도 쓰이지 않았다. 같은 식으로 만든 표현식 인덱스(2단계)를 넣자
   오늘 범위 쿼리가 120~190ms → 13~60ms.
2. **인덱스를 넣었더니 층별 통계가 느려졌다 (1.28s → 2.03s).** psql에서는 전체 스캔을 고르는데 앱에서만 느렸다.
   pgjdbc는 같은 SQL을 5번 넘게 실행하면 서버 쪽 prepared statement로 바꾸고, PostgreSQL은 그 뒤 값을 보지 않는
   일반 계획(generic plan)을 고를 수 있다. 일반 계획은 7일 범위를 0.5%(7,399행)로 추정해 인덱스를 골랐지만 실제로는
   21%(31.7만 행)였다. `PREPARE`로 재현: 일반 계획 271ms, 값을 보고 세운 계획 102ms.
   `plan_cache_mode = force_custom_plan`으로 매번 값을 보고 계획을 세우게 하자 1.04s (인덱스 전보다 빠름).
3. **인덱스로 안 되는 쿼리가 overview 시간의 대부분이다.** 최근 접속 유저 10명이 650ms로, overview 572ms 대부분을
   차지한다(쿼리 8개 중 나머지는 합쳐 100ms 남짓). 쿼리를 바꾸거나 유저별 요약 테이블을 둬야 줄어든다.
4. `server_time` 인덱스는 효과가 없었다. 수집 상태 쿼리가 오늘 건수와 함께 전체 건수도 세기 때문.

**쓰기 비용: 인덱스 3개를 넣은 뒤 수집 처리량**

빈 DB에 최종 인덱스 3개(`LEAST`, `(user_id, id)`, `(event_type, LEAST)`)만 만들고 1단계와 같은 k6 명령을 돌렸다.
같은 PC라도 시간대에 따라 수치가 흔들려서(오전 기준선 284.6/s), 인덱스 없는 쪽도 이어서 다시 쟀다.

| 인덱스 | 요청/s | p95 | 평균 | 최대 | 실패율 | 4분 20초 동안 쌓인 로그 |
|---|---|---|---|---|---|---|
| PK만 | 259.9 | 1.47s | 547ms | 3.71s | 0% | 135만 건 |
| PK + 3개 | 214.8 (**-17%**) | 2.02s (**+37%**) | 663ms | 14.96s | 0% | 112만 건 |

로그 한 건을 넣을 때마다 인덱스 3개도 같이 고쳐야 해서 처리량이 17% 줄었다.
그래도 214.8 요청/s × 20건 = 초당 로그 4,300건이고, 실제 클라(15초마다 한 번)로 치면 3,200대 분량이다.
조회는 overview 2.8배, 유저 상세 13배 빨라졌으므로 이 비용은 받아들인다.

**남은 일**

- 고른 인덱스 3개는 아직 `server/src/main/resources/schema.sql`에 미반영
- 2단계(배치 INSERT + 트랜잭션) 미측정
