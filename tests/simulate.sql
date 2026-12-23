-- Four days of simulated predictions with known arrivals. Run against a test database.
-- 10 routes, 40 buses each, a 30-stop trip every 90 minutes. 1 trip in 10 vanishes part way.
USE $(db);
GO
IF DB_NAME() = 'BusTimes' THROW 50000, 'Use a test database, not BusTimes.', 1;
GO
TRUNCATE TABLE dbo.prediction;
TRUNCATE TABLE dbo.poll;
TRUNCATE TABLE dbo.visit;
UPDATE dbo.load_state SET done_to = '20000101';
DROP TABLE IF EXISTS dbo.true_visit;

DECLARE @start DATETIME2(0) = '20270104', @minutes INT = 4 * 1440;

WITH trip AS (
    SELECT l.value AS line_no, b.value AS bus_no, t.value AS trip_no,
           t.value * 5400 + b.value * 135 AS start_sec,
           CONVERT(BINARY(4), HASHBYTES('MD5', CONCAT(l.value, '-', b.value, '-', t.value))) AS h
    FROM GENERATE_SERIES(1, 10) l
    CROSS JOIN GENERATE_SERIES(0, 39) b
    CROSS JOIN GENERATE_SERIES(0, 63) t
),
trip2 AS (
    SELECT line_no, bus_no, trip_no, start_sec,
           CONVERT(INT, SUBSTRING(h, 1, 1)) / 255.0 * 0.35 AS late,
           CASE WHEN CONVERT(INT, SUBSTRING(h, 2, 1)) < 26
                THEN 5 + CONVERT(INT, SUBSTRING(h, 3, 1)) % 20 ELSE 99 END AS gone_from_stop
    FROM trip
)
SELECT CONCAT('R', line_no) AS line_id, CONCAT('BUS', line_no * 100 + bus_no) AS vehicle_id,
       CONCAT('STOP', line_no, '-', s.value) AS stop_id, trip_no, late,
       CONVERT(INT, start_sec + s.value * 120 * (1 + late)) AS arrive_sec,
       CASE WHEN s.value >= gone_from_stop THEN 1 ELSE 0 END AS vanishes
INTO dbo.true_visit
FROM trip2
CROSS JOIN GENERATE_SERIES(1, 30) s;

-- Predictions are too hopeful far out and right close in. A vanishing bus is
-- dropped from the feed six minutes before it was due.
INSERT INTO dbo.prediction WITH (TABLOCK) (captured_at, line_id, vehicle_id, stop_id, expected_arrival, seconds_to_stop)
SELECT DATEADD(MINUTE, m.value, @start), v.line_id, v.vehicle_id, v.stop_id,
       DATEADD(SECOND, m.value * 60 + p.seconds, @start), p.seconds
FROM dbo.true_visit v
CROSS APPLY GENERATE_SERIES(GREATEST(0, (v.arrive_sec - 1800) / 60 + 1), LEAST(@minutes - 1, v.arrive_sec / 60), 1) m
CROSS APPLY (SELECT v.arrive_sec - m.value * 60 AS remaining) r
CROSS APPLY (SELECT CONVERT(INT, r.remaining / (1 + v.late * r.remaining / 1800)) AS seconds) p
WHERE v.arrive_sec < @minutes * 60 + 1800
  AND (v.vanishes = 0 OR r.remaining >= 360)
ORDER BY m.value;

INSERT INTO dbo.poll
SELECT captured_at, COUNT(*) FROM dbo.prediction GROUP BY captured_at;
SELECT COUNT(*) AS polls, SUM(row_count) AS predictions FROM dbo.poll;
GO
CREATE CLUSTERED INDEX cx_true_visit ON dbo.true_visit (vehicle_id, stop_id, arrive_sec);
GO
