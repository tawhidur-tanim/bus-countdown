IF DB_ID('$(db)') IS NULL CREATE DATABASE $(db);
GO
ALTER DATABASE $(db) SET RECOVERY SIMPLE;
GO
USE $(db);
GO
-- Weekly partitions, so old weeks can be truncated instead of deleted.
-- Add boundaries before they run out: a columnstore partition with rows in it can't be split.
IF NOT EXISTS (SELECT 1 FROM sys.partition_functions WHERE name = 'pf_week')
BEGIN
    DECLARE @weeks NVARCHAR(MAX);
    SELECT @weeks = STRING_AGG(CONVERT(NVARCHAR(MAX), QUOTENAME(CONVERT(CHAR(8), DATEADD(WEEK, value, '20261221'), 112), '''')), ', ')
                    WITHIN GROUP (ORDER BY value)
    FROM GENERATE_SERIES(0, 103);
    EXEC ('CREATE PARTITION FUNCTION pf_week (DATETIME2(0)) AS RANGE RIGHT FOR VALUES (' + @weeks + ')');
    CREATE PARTITION SCHEME ps_week AS PARTITION pf_week ALL TO ([PRIMARY]);
END;
GO
-- All times are UTC.
IF OBJECT_ID('dbo.prediction') IS NULL
CREATE TABLE dbo.prediction (
    captured_at      DATETIME2(0) NOT NULL,
    line_id          VARCHAR(10)  NOT NULL,
    vehicle_id       VARCHAR(12)  NOT NULL,
    stop_id          VARCHAR(16)  NOT NULL,
    expected_arrival DATETIME2(0) NOT NULL,
    seconds_to_stop  INT          NOT NULL,
    INDEX cci_prediction CLUSTERED COLUMNSTORE
) ON ps_week (captured_at);

-- One row per successful poll. A gap here means the collector was down.
IF OBJECT_ID('dbo.poll') IS NULL
CREATE TABLE dbo.poll (
    captured_at DATETIME2(0) NOT NULL PRIMARY KEY,
    row_count   INT          NOT NULL
);

IF OBJECT_ID('dbo.visit') IS NULL
CREATE TABLE dbo.visit (
    vehicle_id    VARCHAR(12)  NOT NULL,
    stop_id       VARCHAR(16)  NOT NULL,
    line_id       VARCHAR(10)  NOT NULL,
    first_seen    DATETIME2(0) NOT NULL,
    last_seen     DATETIME2(0) NOT NULL,
    last_expected DATETIME2(0) NOT NULL,
    last_seconds  INT          NOT NULL,
    outcome       VARCHAR(12)  NOT NULL,   -- open, arrived, vanished, interrupted
    CONSTRAINT pk_visit PRIMARY KEY (vehicle_id, stop_id, line_id, first_seen),
    INDEX ix_visit_open (last_seen) WHERE outcome = 'open'
);

IF OBJECT_ID('dbo.load_state') IS NULL
BEGIN
    CREATE TABLE dbo.load_state (done_to DATETIME2(0) NOT NULL);
    INSERT INTO dbo.load_state VALUES ('20000101');
END;
GO
-- The collector's own login. sqlcmd reads the password from the container's environment.
-- SqlBulkCopy needs SELECT as well, to look up the column types.
IF SUSER_ID('bus_collector') IS NULL
    CREATE LOGIN bus_collector WITH PASSWORD = '$(COLLECTOR_PASSWORD)';
IF USER_ID('bus_collector') IS NULL
    CREATE USER bus_collector FOR LOGIN bus_collector;
GRANT INSERT ON dbo.poll TO bus_collector;
GRANT SELECT, INSERT ON dbo.prediction TO bus_collector;
GO
