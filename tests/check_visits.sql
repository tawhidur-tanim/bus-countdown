-- Run after simulate.sql. Cuts a 20-minute outage out of the data and loads it in
-- uneven slices. The result should match one full run and the known arrivals.
USE $(db);
GO
IF DB_NAME() = 'BusTimes' THROW 50000, 'Use a test database, not BusTimes.', 1;
SET NOCOUNT ON;

DELETE FROM dbo.prediction WHERE captured_at >= '20270105 12:00' AND captured_at < '20270105 12:20';
DELETE FROM dbo.poll       WHERE captured_at >= '20270105 12:00' AND captured_at < '20270105 12:20';
TRUNCATE TABLE dbo.visit;
UPDATE dbo.load_state SET done_to = '20000101';

EXEC dbo.update_visits '20270104 07:13';
EXEC dbo.update_visits '20270104 07:14';
EXEC dbo.update_visits '20270105 11:59';
EXEC dbo.update_visits '20270105 12:21';
EXEC dbo.update_visits '20270106 18:00';
EXEC dbo.update_visits;
EXEC dbo.update_visits;   -- no new data this time
DROP TABLE IF EXISTS #sliced, #outcome;
SELECT * INTO #sliced FROM dbo.visit;

TRUNCATE TABLE dbo.visit;
UPDATE dbo.load_state SET done_to = '20000101';
EXEC dbo.update_visits;

DECLARE @differences INT =
       (SELECT COUNT(*) FROM (SELECT * FROM #sliced EXCEPT SELECT * FROM dbo.visit) x)
     + (SELECT COUNT(*) FROM (SELECT * FROM dbo.visit EXCEPT SELECT * FROM #sliced) x);

SELECT (SELECT COUNT(*) FROM #sliced)   AS sliced_visits,
       (SELECT COUNT(*) FROM dbo.visit) AS full_run_visits,
       @differences AS differences;

-- A bus stops here on several trips, so compare with the arrival closest to the last prediction.
SELECT v.outcome, t.vanishes AS really_vanished, COUNT(*) AS visits,
       MAX(ABS(DATEDIFF(SECOND, v.last_expected, t.arrived_at))) AS max_error_sec
INTO #outcome
FROM dbo.visit v
CROSS APPLY (SELECT TOP (1) vanishes, DATEADD(SECOND, arrive_sec, '20270104') AS arrived_at
             FROM dbo.true_visit t
             WHERE t.vehicle_id = v.vehicle_id AND t.stop_id = v.stop_id
             ORDER BY ABS(DATEDIFF(SECOND, v.last_expected, DATEADD(SECOND, arrive_sec, '20270104')))) t
GROUP BY v.outcome, t.vanishes;

SELECT * FROM #outcome ORDER BY outcome, really_vanished;

IF @differences > 0
    THROW 50001, 'The sliced run does not match the full run.', 1;
IF EXISTS (SELECT 1 FROM #outcome
           WHERE (outcome = 'arrived' AND really_vanished = 1) OR (outcome = 'vanished' AND really_vanished = 0))
    THROW 50002, 'Some visits have the wrong outcome.', 1;
IF NOT EXISTS (SELECT 1 FROM #outcome WHERE outcome = 'arrived')
   OR NOT EXISTS (SELECT 1 FROM #outcome WHERE outcome = 'vanished')
    THROW 50003, 'No arrived or no vanished visits to check.', 1;
PRINT 'All checks passed.';
GO
