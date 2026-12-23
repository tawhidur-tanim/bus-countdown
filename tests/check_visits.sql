-- Processes the simulated data in uneven slices with a 20-minute outage, then
-- compares it with a single full run and with the known arrivals.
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
EXEC dbo.update_visits;   -- nothing new, so nothing should change
DROP TABLE IF EXISTS #sliced;
SELECT * INTO #sliced FROM dbo.visit;

TRUNCATE TABLE dbo.visit;
UPDATE dbo.load_state SET done_to = '20000101';
EXEC dbo.update_visits;

SELECT (SELECT COUNT(*) FROM #sliced)   AS sliced_visits,
       (SELECT COUNT(*) FROM dbo.visit) AS full_run_visits,
       (SELECT COUNT(*) FROM (SELECT * FROM #sliced EXCEPT SELECT * FROM dbo.visit) x)
     + (SELECT COUNT(*) FROM (SELECT * FROM dbo.visit EXCEPT SELECT * FROM #sliced) x) AS differences;

-- Match each visit to the simulated arrival nearest its last prediction.
SELECT v.outcome, t.vanishes AS really_vanished, COUNT(*) AS visits,
       MAX(ABS(DATEDIFF(SECOND, v.last_expected, t.arrived_at))) AS max_error_sec
FROM dbo.visit v
CROSS APPLY (SELECT TOP (1) vanishes, DATEADD(SECOND, arrive_sec, '20270104') AS arrived_at
             FROM dbo.true_visit t
             WHERE t.vehicle_id = v.vehicle_id AND t.stop_id = v.stop_id
             ORDER BY ABS(DATEDIFF(SECOND, v.last_expected, DATEADD(SECOND, arrive_sec, '20270104')))) t
GROUP BY v.outcome, t.vanishes
ORDER BY v.outcome, t.vanishes;
GO
