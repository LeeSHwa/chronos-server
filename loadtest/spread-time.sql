-- 부하 테스트로 쌓인 로그의 시각을 지난 30일에 흩어 둔다. (인덱스 실험용 데이터 만들기)
--
-- 왜: k6는 timestamp를 "보내는 순간"으로 찍는다. 그대로 두면 전부 오늘 몇 분 사이에 몰려 있어서
--     "오늘 데이터만" 같은 조건이 테이블 전체와 같아지고, 시간 인덱스가 있어도 쓸 이유가 없다.
--
-- 어떻게: 판(run_id)마다 0 ~ 30일 사이의 고정된 값만큼 과거로 민다.
--   - 같은 판의 이벤트는 같이 움직이므로 판 안의 순서와 간격은 그대로다.
--   - client_time과 server_time을 같이 민다. 정상 클라는 두 값이 거의 같기 때문이다.
--   - run_id로 정하므로 몇 번을 다시 만들어도 같은 판은 같은 날로 간다.
--
-- 실행: loadtest/README.md "인덱스 실험" 참고. 테스트 스택에서만 쓴다.

\set ON_ERROR_STOP on

-- 안전장치: 이미 흩어 둔 DB나 실제 로그 DB(8월부터 쌓임)에서 실행하면 멈춘다.
-- k6 한 번 분량은 몇 분 안에 쌓이므로, 받은 시각의 폭이 하루를 넘으면 k6만 들어 있는 DB가 아니다.
-- (now() 기준으로 보면 k6를 돌린 다음 날에는 흩기를 못 하게 된다.)
DO $$
BEGIN
    IF (SELECT max(server_time) - min(server_time) FROM game_events) > interval '1 day' THEN
        RAISE EXCEPTION '하루보다 오래된 로그가 있습니다. 이미 흩어 두었거나 테스트 DB가 아닙니다.';
    END IF;
END $$;

-- 43200분 = 30일. % 결과가 음수일 수 있어(run_id가 음수) 한 번 더 더하고 나눈다.
UPDATE game_events
SET client_time = client_time - make_interval(mins => (((run_id % 43200) + 43200) % 43200)::int),
    server_time = server_time - make_interval(mins => (((run_id % 43200) + 43200) % 43200)::int);

-- UPDATE는 행을 고치지 않고 새로 쓴다. 옛 행이 그대로 남아 테이블이 두 배가 되고,
-- 전체 스캔이 그만큼 느려져 측정값이 부풀려진다. VACUUM FULL로 테이블을 새로 써서 걷어낸다.
-- ANALYZE는 플래너가 쓰는 통계(값 분포)를 새로 모은다. 이게 낡으면 실행 계획이 엉뚱해진다.
VACUUM FULL ANALYZE game_events;

-- 확인
SELECT count(*) AS total_rows,
       min(server_time)::date AS oldest,
       max(server_time)::date AS newest,
       pg_size_pretty(pg_total_relation_size('game_events')) AS table_size
FROM game_events;

SELECT server_time::date AS day, count(*) AS rows
FROM game_events
GROUP BY day
ORDER BY day;
