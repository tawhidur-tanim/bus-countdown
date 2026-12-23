USE $(db);
GO
-- Groups new predictions into visits (one bus, one stop, one trip).
-- Reads only rows added since the last run, plus the visits still open.
CREATE OR ALTER PROCEDURE dbo.update_visits @to DATETIME2(0) = NULL
AS
SET NOCOUNT, XACT_ABORT ON;
BEGIN TRANSACTION;

DECLARE @from DATETIME2(0) = (SELECT done_to FROM dbo.load_state WITH (UPDLOCK, HOLDLOCK));
SET @to = COALESCE(@to, (SELECT MAX(captured_at) FROM dbo.poll));

WITH source AS (
    SELECT vehicle_id, stop_id, line_id, captured_at, expected_arrival, seconds_to_stop,
           CONVERT(DATETIME2(0), NULL) AS open_since
    FROM dbo.prediction
    WHERE captured_at > @from AND captured_at <= @to
    UNION ALL
    SELECT vehicle_id, stop_id, line_id, last_seen, last_expected, last_seconds, first_seen
    FROM dbo.visit
    WHERE outcome = 'open'
),
steps AS (
    SELECT *,
           LAG(captured_at)      OVER (PARTITION BY vehicle_id, stop_id, line_id ORDER BY captured_at) AS previous_capture,
           LAG(expected_arrival) OVER (PARTITION BY vehicle_id, stop_id, line_id ORDER BY captured_at) AS previous_expected
    FROM source
),
numbered AS (
    -- 15 minutes unseen, or a 30-minute jump in the prediction, starts a new visit
    SELECT *,
           SUM(CASE WHEN DATEDIFF(SECOND, previous_capture, captured_at) <= 900
                     AND ABS(DATEDIFF(SECOND, previous_expected, expected_arrival)) <= 1800
                    THEN 0 ELSE 1 END)
               OVER (PARTITION BY vehicle_id, stop_id, line_id ORDER BY captured_at ROWS UNBOUNDED PRECEDING) AS visit_no
    FROM steps
),
ranked AS (
    SELECT *,
           COALESCE(MIN(open_since) OVER (PARTITION BY vehicle_id, stop_id, line_id, visit_no),
                    MIN(captured_at) OVER (PARTITION BY vehicle_id, stop_id, line_id, visit_no)) AS first_seen,
           ROW_NUMBER() OVER (PARTITION BY vehicle_id, stop_id, line_id, visit_no ORDER BY captured_at DESC) AS newest,
           MAX(visit_no) OVER (PARTITION BY vehicle_id, stop_id, line_id) AS last_visit_no
    FROM numbered
)
SELECT vehicle_id, stop_id, line_id, first_seen, captured_at AS last_seen,
       expected_arrival AS last_expected, seconds_to_stop AS last_seconds,
       CASE WHEN visit_no < last_visit_no OR DATEDIFF(SECOND, captured_at, @to) > 900
            THEN 1 ELSE 0 END AS is_closed
INTO #visit
FROM ranked
WHERE newest = 1;

-- If the next poll is more than 5 minutes later, the collector was down and we can't tell.
SELECT v.vehicle_id, v.stop_id, v.line_id, v.first_seen, v.last_seen, v.last_expected, v.last_seconds,
       CASE WHEN v.is_closed = 0 THEN 'open'
            WHEN DATEDIFF(SECOND, v.last_seen, n.next_poll) > 300 THEN 'interrupted'
            WHEN v.last_seconds <= 120 THEN 'arrived'
            ELSE 'vanished' END AS outcome
INTO #result
FROM #visit v
JOIN (SELECT captured_at, LEAD(captured_at) OVER (ORDER BY captured_at) AS next_poll FROM dbo.poll) n
  ON n.captured_at = v.last_seen;

UPDATE v
SET last_seen = r.last_seen, last_expected = r.last_expected, last_seconds = r.last_seconds, outcome = r.outcome
FROM dbo.visit v
JOIN #result r ON r.vehicle_id = v.vehicle_id AND r.stop_id = v.stop_id
              AND r.line_id = v.line_id AND r.first_seen = v.first_seen;

INSERT INTO dbo.visit (vehicle_id, stop_id, line_id, first_seen, last_seen, last_expected, last_seconds, outcome)
SELECT r.vehicle_id, r.stop_id, r.line_id, r.first_seen, r.last_seen, r.last_expected, r.last_seconds, r.outcome
FROM #result r
WHERE NOT EXISTS (SELECT 1 FROM dbo.visit v
                  WHERE v.vehicle_id = r.vehicle_id AND v.stop_id = r.stop_id
                    AND v.line_id = r.line_id AND v.first_seen = r.first_seen);

UPDATE dbo.load_state SET done_to = @to WHERE done_to < @to;
COMMIT;
GO
