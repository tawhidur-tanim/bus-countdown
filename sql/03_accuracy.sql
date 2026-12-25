USE $(db);
GO
EXEC dbo.update_visits;
GO
-- Positive error = the bus came later than predicted.
-- The last prediction is used as the arrival time, so it is left out here.
CREATE OR ALTER VIEW dbo.prediction_error AS
SELECT p.line_id, p.captured_at,
       CASE WHEN p.seconds_to_stop <  300 THEN '1. under 5 min'
            WHEN p.seconds_to_stop <  600 THEN '2. 5 to 10 min'
            WHEN p.seconds_to_stop < 1200 THEN '3. 10 to 20 min'
            ELSE '4. 20 min or more' END AS countdown,
       DATEDIFF(SECOND, p.expected_arrival, v.last_expected) / 60.0 AS error_min
FROM dbo.visit v
JOIN dbo.prediction p ON p.vehicle_id = v.vehicle_id AND p.stop_id = v.stop_id AND p.line_id = v.line_id
                     AND p.captured_at >= v.first_seen AND p.captured_at < v.last_seen
WHERE v.outcome = 'arrived';
GO
SELECT countdown, COUNT(*) AS predictions,
       CAST(APPROX_PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY error_min) AS DECIMAL(5, 1)) AS median_error_min,
       CAST(APPROX_PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY error_min) AS DECIMAL(5, 1)) AS p90_error_min
FROM dbo.prediction_error
GROUP BY countdown
ORDER BY countdown;

SELECT line_id,
       COUNT(*) AS visits,
       SUM(CASE WHEN outcome = 'vanished' THEN 1 ELSE 0 END) AS vanished,
       CAST(100.0 * SUM(CASE WHEN outcome = 'vanished' THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5, 1)) AS pct_vanished
FROM dbo.visit
WHERE outcome IN ('arrived', 'vanished')
GROUP BY line_id
ORDER BY line_id;
GO
