-- Run load_designs.sql first.
USE $(db);
GO
DROP TABLE IF EXISTS dbo.timing;
CREATE TABLE dbo.timing (query VARCHAR(30), design VARCHAR(30), elapsed_ms DECIMAL(10, 1), cpu_ms DECIMAL(10, 1),
                         reads BIGINT, segments_read BIGINT, segments_skipped BIGINT, answer VARCHAR(60));
GO
-- Keeps the fastest of six runs. The NEWID comment is there to find the query again in the stats view.
CREATE OR ALTER PROCEDURE dbo.time_query @query VARCHAR(30), @design VARCHAR(30), @sql NVARCHAR(MAX)
AS
SET NOCOUNT ON;
DECLARE @i INT = 0, @answer VARCHAR(60);
SET @sql = CONCAT('/* ', @query, ' ', @design, ' ', NEWID(), ' */ ', REPLACE(@sql, '{t}', CONCAT('dbo.', @design)));
WHILE @i < 6
BEGIN
    EXEC sp_executesql @sql, N'@answer VARCHAR(60) OUTPUT', @answer OUTPUT;
    SET @i += 1;
END;
INSERT INTO dbo.timing
SELECT @query, @design, s.min_elapsed_time / 1000.0, s.min_worker_time / 1000.0, s.last_logical_reads,
       s.last_columnstore_segment_reads, s.last_columnstore_segment_skips, @answer
FROM sys.dm_exec_query_stats s
CROSS APPLY sys.dm_exec_sql_text(s.sql_handle) t
WHERE t.text LIKE '%' + SUBSTRING(@sql, CHARINDEX(@design, @sql) + LEN(@design) + 1, 36) + '%'
  AND t.text NOT LIKE '%dm_exec_query_stats%';
GO
DECLARE @design VARCHAR(30);
DECLARE designs CURSOR LOCAL FAST_FORWARD FOR
    SELECT name FROM (VALUES ('p_heap'), ('p_row'), ('p_row_covering'), ('p_columnstore'), ('p_partitioned'), ('p_both')) d (name);
OPEN designs;
FETCH NEXT FROM designs INTO @design;
WHILE @@FETCH_STATUS = 0
BEGIN
    EXEC dbo.time_query 'one bus, one stop', @design,
        N'SELECT @answer = CONCAT(COUNT(*), '' '', MAX(expected_arrival)) FROM {t}
          WHERE vehicle_id = ''BUS512'' AND stop_id = ''STOP5-20'' AND captured_at >= ''20270106'' AND captured_at < ''20270107''';
    EXEC dbo.time_query 'one day by route', @design,
        N'SELECT @answer = CONCAT(COUNT(*), '' '', SUM(total)) FROM (
              SELECT line_id, SUM(CONVERT(BIGINT, seconds_to_stop)) AS total FROM {t}
              WHERE captured_at >= ''20270106'' AND captured_at < ''20270107'' GROUP BY line_id) d';
    EXEC dbo.time_query 'varchar parameter', @design,
        N'DECLARE @bus VARCHAR(12) = ''BUS512'', @stop VARCHAR(16) = ''STOP5-20'';
          SELECT @answer = CONCAT(COUNT(*), '' '', MAX(expected_arrival)) FROM {t}
          WHERE vehicle_id = @bus AND stop_id = @stop AND captured_at >= ''20270106'' AND captured_at < ''20270107''';
    EXEC dbo.time_query 'nvarchar parameter', @design,
        N'DECLARE @bus NVARCHAR(12) = N''BUS512'', @stop NVARCHAR(16) = N''STOP5-20'';
          SELECT @answer = CONCAT(COUNT(*), '' '', MAX(expected_arrival)) FROM {t}
          WHERE vehicle_id = @bus AND stop_id = @stop AND captured_at >= ''20270106'' AND captured_at < ''20270107''';
    FETCH NEXT FROM designs INTO @design;
END;
GO
SELECT query, design, elapsed_ms, cpu_ms, reads, segments_read, segments_skipped, answer FROM dbo.timing ORDER BY query, design;

SELECT OBJECT_NAME(object_id) AS design, CAST(SUM(used_page_count) / 128.0 AS INT) AS size_mb
FROM sys.dm_db_partition_stats
WHERE OBJECT_NAME(object_id) LIKE 'p[_]%'
GROUP BY object_id
ORDER BY design;
GO
-- Remove the oldest day both ways. Partition 2 is 4 January.
DECLARE @t DATETIME2 = SYSDATETIME();
DELETE FROM dbo.p_columnstore WHERE captured_at < '20270105';
DECLARE @delete_ms INT = DATEDIFF(MILLISECOND, @t, SYSDATETIME());
SET @t = SYSDATETIME();
TRUNCATE TABLE dbo.p_partitioned WITH (PARTITIONS (2));
SELECT @delete_ms AS delete_ms, DATEDIFF(MILLISECOND, @t, SYSDATETIME()) AS truncate_partition_ms,
       (SELECT COUNT(*) FROM dbo.p_columnstore) AS rows_left_after_delete,
       (SELECT COUNT(*) FROM dbo.p_partitioned) AS rows_left_after_truncate;
GO
