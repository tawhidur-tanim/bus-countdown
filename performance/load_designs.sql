-- Copies the simulated predictions into six table designs. Takes about 10 minutes.
USE $(db);
GO
IF DB_NAME() = 'BusTimes' THROW 50000, 'Use a test database, not BusTimes.', 1;
DROP TABLE IF EXISTS dbo.p_heap, dbo.p_row, dbo.p_row_covering, dbo.p_columnstore, dbo.p_partitioned, dbo.p_both;
IF EXISTS (SELECT 1 FROM sys.partition_schemes WHERE name = 'ps_day') DROP PARTITION SCHEME ps_day;
IF EXISTS (SELECT 1 FROM sys.partition_functions WHERE name = 'pf_day') DROP PARTITION FUNCTION pf_day;
CREATE PARTITION FUNCTION pf_day (DATETIME2(0)) AS RANGE RIGHT FOR VALUES ('20270104', '20270105', '20270106', '20270107', '20270108');
CREATE PARTITION SCHEME ps_day AS PARTITION pf_day ALL TO ([PRIMARY]);
GO
SELECT * INTO dbo.p_heap FROM dbo.prediction OPTION (MAXDOP 1);

SELECT * INTO dbo.p_row FROM dbo.p_heap WHERE 1 = 0;
CREATE CLUSTERED INDEX cx ON dbo.p_row (captured_at, line_id, vehicle_id, stop_id) WITH (DATA_COMPRESSION = PAGE);
INSERT INTO dbo.p_row WITH (TABLOCK) SELECT * FROM dbo.p_heap;

SELECT * INTO dbo.p_row_covering FROM dbo.p_heap WHERE 1 = 0;
CREATE CLUSTERED INDEX cx ON dbo.p_row_covering (captured_at, line_id, vehicle_id, stop_id) WITH (DATA_COMPRESSION = PAGE);
INSERT INTO dbo.p_row_covering WITH (TABLOCK) SELECT * FROM dbo.p_heap;
CREATE INDEX ix_bus_stop ON dbo.p_row_covering (vehicle_id, stop_id, captured_at)
    INCLUDE (line_id, expected_arrival, seconds_to_stop) WITH (DATA_COMPRESSION = PAGE);

SELECT * INTO dbo.p_columnstore FROM dbo.p_heap WHERE 1 = 0;
CREATE CLUSTERED COLUMNSTORE INDEX cci ON dbo.p_columnstore;
INSERT INTO dbo.p_columnstore WITH (TABLOCK) SELECT * FROM dbo.p_heap ORDER BY captured_at OPTION (MAXDOP 1);

CREATE TABLE dbo.p_partitioned (captured_at DATETIME2(0) NOT NULL, line_id VARCHAR(10) NOT NULL, vehicle_id VARCHAR(12) NOT NULL,
    stop_id VARCHAR(16) NOT NULL, expected_arrival DATETIME2(0) NOT NULL, seconds_to_stop INT NOT NULL,
    INDEX cci CLUSTERED COLUMNSTORE) ON ps_day (captured_at);
INSERT INTO dbo.p_partitioned WITH (TABLOCK) SELECT * FROM dbo.p_heap ORDER BY captured_at OPTION (MAXDOP 1);

CREATE TABLE dbo.p_both (captured_at DATETIME2(0) NOT NULL, line_id VARCHAR(10) NOT NULL, vehicle_id VARCHAR(12) NOT NULL,
    stop_id VARCHAR(16) NOT NULL, expected_arrival DATETIME2(0) NOT NULL, seconds_to_stop INT NOT NULL,
    INDEX cci CLUSTERED COLUMNSTORE) ON ps_day (captured_at);
INSERT INTO dbo.p_both WITH (TABLOCK) SELECT * FROM dbo.p_heap ORDER BY captured_at OPTION (MAXDOP 1);
CREATE INDEX ix_bus_stop ON dbo.p_both (vehicle_id, stop_id, captured_at)
    INCLUDE (line_id, expected_arrival, seconds_to_stop) WITH (DATA_COMPRESSION = PAGE) ON ps_day (captured_at);
GO
