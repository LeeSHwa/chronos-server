-- 어드민 API가 쓰는 쿼리를 하나씩 EXPLAIN (ANALYZE, BUFFERS)로 돌린다. (인덱스 전후 비교용)
--
-- 쿼리는 JdbcAdminDashboardRepository의 SQL을 그대로 옮겼다. 저쪽을 바꾸면 여기도 맞춰야 한다.
-- 앱이 ?로 넘기는 값은 아래에서 정한 고정값으로 채운다.
--
-- "오늘"은 실행하는 날이 아니라 데이터의 가장 최근 날짜로 잡는다.
-- 실험 데이터는 덤프를 떠 둔 날에 멈춰 있어서, 실제 오늘로 잡으면 며칠 뒤에는 "오늘" 데이터가 0건이 된다.
--
-- 읽는 법
--   Seq Scan          테이블 전체를 처음부터 끝까지 읽음
--   Index Scan        인덱스로 위치를 찾아 그 행만 읽음
--   Bitmap Heap Scan  인덱스로 행 위치를 모은 뒤 페이지 순서대로 읽음 (많이 고를 때)
--   Buffers: shared hit=캐시에서 읽은 페이지, read=디스크에서 읽은 페이지 (1페이지 = 8KB)
--   Execution Time    DB 안에서 실제로 걸린 시간. 비교는 이 값으로 한다.
--
-- 실행: loadtest/README.md "인덱스 실험 — 측정" 참고.

\set ON_ERROR_STOP on
\pset pager off
SET timezone = 'Asia/Seoul';

-- 고정값 ──────────────────────────────────────────
-- t0/t1 = 오늘 0시/내일 0시, s0 = 14일 추이 시작, w0 = 층별 통계 기본 구간(최근 7일) 시작
SELECT d0::timestamptz        AS t0,
       (d0 + 1)::timestamptz  AS t1,
       (d0 - 13)::timestamptz AS s0,
       (d0 - 6)::timestamptz  AS w0
FROM (SELECT max(server_time)::date AS d0 FROM game_events) x \gset

-- 유저 화면용: 가장 먼저 들어온 로그의 유저. PK로 찾으므로 빠르다.
SELECT user_id AS uid, left(user_id::text, 4) || '%' AS prefix
FROM game_events
WHERE user_id IS NOT NULL
ORDER BY id
LIMIT 1 \gset

\qecho 기준 오늘: :t0 ~ :t1 / 유저: :uid / 검색어: :prefix

-- ─────────────────────────────────────────────
-- /stats/overview (8개)
-- ─────────────────────────────────────────────

\qecho
\qecho ===== overview.dau =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(DISTINCT user_id)
FROM game_events
WHERE event_type = 'ACCOUNT_LOGIN'
  AND LEAST(client_time, server_time) >= :'t0'
  AND LEAST(client_time, server_time) <  :'t1';

\qecho
\qecho ===== overview.plays =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(DISTINCT run_id)
FROM game_events
WHERE run_id IS NOT NULL
  AND LEAST(client_time, server_time) >= :'t0'
  AND LEAST(client_time, server_time) <  :'t1';

\qecho
\qecho ===== overview.runs_started =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(DISTINCT run_id)
FROM game_events
WHERE event_type = 'RUN_START'
  AND run_id IS NOT NULL
  AND LEAST(client_time, server_time) >= :'t0'
  AND LEAST(client_time, server_time) <  :'t1';

\qecho
\qecho ===== overview.runs_cleared =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(DISTINCT run_id)
FROM game_events
WHERE event_type = 'RUN_END'
  AND payload ->> 'result' = 'WIN'
  AND run_id IS NOT NULL
  AND LEAST(client_time, server_time) >= :'t0'
  AND LEAST(client_time, server_time) <  :'t1';

\qecho
\qecho ===== overview.dau_series =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT (LEAST(client_time, server_time))::date AS d,
       COUNT(DISTINCT user_id)                 AS dau
FROM game_events
WHERE event_type = 'ACCOUNT_LOGIN'
  AND LEAST(client_time, server_time) >= :'s0'
GROUP BY d
ORDER BY d;

\qecho
\qecho ===== overview.hourly =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT EXTRACT(HOUR FROM LEAST(client_time, server_time))::int AS h,
       COUNT(DISTINCT run_id)                                  AS plays,
       COUNT(*)                                                AS events
FROM game_events
WHERE LEAST(client_time, server_time) >= :'t0'
  AND LEAST(client_time, server_time) <  :'t1'
GROUP BY h
ORDER BY h;

\qecho
\qecho ===== overview.difficulty =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT upper(difficulty)      AS diff,
       COUNT(DISTINCT run_id) AS plays,
       COUNT(DISTINCT run_id) FILTER (
           WHERE event_type = 'RUN_END' AND payload ->> 'result' = 'WIN'
       )                      AS cleared
FROM game_events
WHERE difficulty IS NOT NULL
  AND run_id IS NOT NULL
  AND LEAST(client_time, server_time) >= :'t0'
  AND LEAST(client_time, server_time) <  :'t1'
GROUP BY upper(difficulty)
ORDER BY plays DESC;

\qecho
\qecho ===== overview.recent_users =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT user_id,
       MAX(LEAST(client_time, server_time)) AS last_seen,
       MAX(server_time)                     AS last_received,
       COUNT(DISTINCT run_id) FILTER (WHERE event_type = 'RUN_START') AS run_count
FROM game_events
WHERE user_id IS NOT NULL
GROUP BY user_id
ORDER BY last_seen DESC
LIMIT 10;

-- ─────────────────────────────────────────────
-- /stats/floors (4개, 기본 구간 = 최근 7일)
-- ─────────────────────────────────────────────

\qecho
\qecho ===== floors.total_runs =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT COUNT(DISTINCT run_id)
FROM game_events
WHERE event_type = 'RUN_START'
  AND run_id IS NOT NULL
  AND LEAST(client_time, server_time) >= :'w0'
  AND LEAST(client_time, server_time) <  :'t1';

\qecho
\qecho ===== floors.total_runs_by_difficulty =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT upper(difficulty)      AS diff,
       COUNT(DISTINCT run_id) AS total
FROM game_events
WHERE event_type = 'RUN_START'
  AND run_id IS NOT NULL
  AND difficulty IS NOT NULL
  AND LEAST(client_time, server_time) >= :'w0'
  AND LEAST(client_time, server_time) <  :'t1'
GROUP BY upper(difficulty);

\qecho
\qecho ===== floors.rows =====
EXPLAIN (ANALYZE, BUFFERS)
WITH stage AS (
    SELECT run_id,
           floor,
           round,
           upper(difficulty) AS diff,
           COUNT(*) FILTER (WHERE event_type = 'ROUND_ENTER')  AS enters,
           COUNT(*) FILTER (WHERE event_type = 'ROUND_CLEAR')  AS clears,
           COUNT(*) FILTER (WHERE event_type = 'PLAYER_DEATH') AS deaths,
           MIN((payload ->> 'elapsedMs')::bigint) FILTER (
               WHERE event_type = 'ROUND_ENTER' AND payload ->> 'elapsedMs' ~ '^[0-9]+$'
           ) AS enter_ms,
           MAX((payload ->> 'clearElapsedMs')::bigint) FILTER (
               WHERE event_type = 'ROUND_CLEAR' AND payload ->> 'clearElapsedMs' ~ '^[0-9]+$'
           ) AS clear_ms,
           MIN((payload ->> 'overclockDeciseconds')::int) FILTER (
               WHERE event_type = 'ROUND_ENTER' AND payload ->> 'overclockDeciseconds' ~ '^[0-9]+$'
           ) AS enter_oc
    FROM game_events
    WHERE event_type IN ('ROUND_ENTER', 'ROUND_CLEAR', 'PLAYER_DEATH')
      AND run_id IS NOT NULL
      AND floor   IS NOT NULL
      AND round   IS NOT NULL
      AND LEAST(client_time, server_time) >= :'w0'
      AND LEAST(client_time, server_time) <  :'t1'
    GROUP BY run_id, floor, round, upper(difficulty)
)
SELECT CAST(NULL AS TEXT) AS diff,
       floor,
       round,
       COUNT(*) FILTER (WHERE enters > 0) AS entered,
       COUNT(*) FILTER (WHERE clears > 0) AS cleared,
       SUM(deaths)                        AS deaths,
       AVG(clear_ms - enter_ms) FILTER (
           WHERE clear_ms IS NOT NULL AND enter_ms IS NOT NULL AND clear_ms >= enter_ms
       ) AS avg_clear_ms,
       AVG(enter_oc) AS avg_enter_oc
FROM stage
GROUP BY floor, round
ORDER BY floor, (CASE WHEN round ~ '^[0-9]+$' THEN round::int END) NULLS LAST, round;

\qecho
\qecho ===== floors.rows_by_difficulty =====
EXPLAIN (ANALYZE, BUFFERS)
WITH stage AS (
    SELECT run_id,
           floor,
           round,
           upper(difficulty) AS diff,
           COUNT(*) FILTER (WHERE event_type = 'ROUND_ENTER')  AS enters,
           COUNT(*) FILTER (WHERE event_type = 'ROUND_CLEAR')  AS clears,
           COUNT(*) FILTER (WHERE event_type = 'PLAYER_DEATH') AS deaths,
           MIN((payload ->> 'elapsedMs')::bigint) FILTER (
               WHERE event_type = 'ROUND_ENTER' AND payload ->> 'elapsedMs' ~ '^[0-9]+$'
           ) AS enter_ms,
           MAX((payload ->> 'clearElapsedMs')::bigint) FILTER (
               WHERE event_type = 'ROUND_CLEAR' AND payload ->> 'clearElapsedMs' ~ '^[0-9]+$'
           ) AS clear_ms,
           MIN((payload ->> 'overclockDeciseconds')::int) FILTER (
               WHERE event_type = 'ROUND_ENTER' AND payload ->> 'overclockDeciseconds' ~ '^[0-9]+$'
           ) AS enter_oc
    FROM game_events
    WHERE event_type IN ('ROUND_ENTER', 'ROUND_CLEAR', 'PLAYER_DEATH')
      AND run_id IS NOT NULL
      AND floor   IS NOT NULL
      AND round   IS NOT NULL
      AND LEAST(client_time, server_time) >= :'w0'
      AND LEAST(client_time, server_time) <  :'t1'
      AND difficulty IS NOT NULL
    GROUP BY run_id, floor, round, upper(difficulty)
)
SELECT diff,
       floor,
       round,
       COUNT(*) FILTER (WHERE enters > 0) AS entered,
       COUNT(*) FILTER (WHERE clears > 0) AS cleared,
       SUM(deaths)                        AS deaths,
       AVG(clear_ms - enter_ms) FILTER (
           WHERE clear_ms IS NOT NULL AND enter_ms IS NOT NULL AND clear_ms >= enter_ms
       ) AS avg_clear_ms,
       AVG(enter_oc) AS avg_enter_oc
FROM stage
GROUP BY diff, floor, round
ORDER BY diff, floor, (CASE WHEN round ~ '^[0-9]+$' THEN round::int END) NULLS LAST, round;

-- ─────────────────────────────────────────────
-- /users/* (5개)
-- ─────────────────────────────────────────────

\qecho
\qecho ===== users.search =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT user_id,
       COUNT(DISTINCT run_id) FILTER (WHERE event_type = 'RUN_START') AS run_count,
       MAX(LEAST(client_time, server_time))                           AS last_seen_at
FROM game_events
WHERE user_id IS NOT NULL
  AND CAST(user_id AS VARCHAR) LIKE :'prefix'
GROUP BY user_id
ORDER BY last_seen_at DESC
LIMIT 50;

\qecho
\qecho ===== users.summary =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT MAX(LEAST(client_time, server_time))                           AS last_seen_at,
       COUNT(DISTINCT run_id) FILTER (WHERE event_type = 'RUN_START') AS total_runs,
       COUNT(DISTINCT run_id) FILTER (WHERE event_type = 'RUN_END')   AS run_ends,
       COUNT(DISTINCT run_id) FILTER (
           WHERE event_type = 'RUN_END' AND payload ->> 'result' = 'WIN'
       )                                                              AS wins
FROM game_events
WHERE user_id = :uid;

\qecho
\qecho ===== users.max_floor =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT floor, round
FROM game_events
WHERE user_id = :uid
  AND floor IS NOT NULL
  AND round IS NOT NULL
  AND event_type IN ('ROUND_ENTER', 'ROUND_CLEAR', 'PLAYER_DEATH', 'RUN_END')
ORDER BY floor DESC, (CASE WHEN round ~ '^[0-9]+$' THEN round::int END) DESC NULLS FIRST, round DESC
LIMIT 1;

\qecho
\qecho ===== users.avg_run_time =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT AVG(elapsed_ms)::float8
FROM (
    SELECT MAX((payload ->> 'elapsedMs')::bigint) AS elapsed_ms
    FROM game_events
    WHERE user_id = :uid
      AND event_type = 'RUN_END'
      AND run_id IS NOT NULL
      AND payload ->> 'elapsedMs' ~ '^[0-9]+$'
    GROUP BY run_id
) t;

\qecho
\qecho ===== users.events =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, event_type, client_time, server_time, run_id, floor, round, difficulty, payload
FROM game_events
WHERE user_id = :uid
ORDER BY id DESC
LIMIT 50;

-- ─────────────────────────────────────────────
-- /server/status (1개)
-- ─────────────────────────────────────────────

\qecho
\qecho ===== status.collection =====
EXPLAIN (ANALYZE, BUFFERS)
SELECT MAX(server_time) AS last_event_at,
       COUNT(*) FILTER (WHERE server_time >= :'t0' AND server_time < :'t1') AS events_today,
       COUNT(*)                                                             AS events_total
FROM game_events;
