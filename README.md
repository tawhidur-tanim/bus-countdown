# London bus prediction accuracy

How far out are the countdowns at London bus stops, and how often does a bus vanish from the board before it arrives? Transport for London (TfL) publishes live predictions but not actual arrivals, so this project collects the predictions every minute and works out the rest in SQL Server. Built with C#, SQL Server and Docker.

**Status:** the collector and SQL work on the live TfL feed, tested for a few minutes, and the SQL on 22.7 million simulated predictions. I need a longer run before I can say how accurate the countdowns are.

## How it works

A small C# program polls ten bus routes once a minute, about 3,400 predictions each time, and bulk copies them into SQL Server.

![Collector log](docs/collector-running.png)

![Saved predictions for route 25](docs/saved-predictions.png)

`seconds_to_stop` counts from the timestamp on TfL's own response, so it can differ from `expected_arrival` minus `captured_at`.

`sql/02_visits.sql` groups the predictions into visits (one bus, one stop, one trip) with `LAG` and a running total. It is incremental: each run reads only new predictions and the visits still open. `sql/03_accuracy.sql` reports the error by countdown length and the share of buses that vanished.

- A bus has **arrived** if its last prediction was two minutes or less away. That prediction is used as the arrival time.
- It has **vanished** if it dropped off the feed earlier. It may still have come.
- It is **interrupted** if the collector was down at the time, so we can't tell.

Short countdowns will look better than they are, because the arrival time is itself TfL's last prediction.

## Choosing the indexes

The scripts in `performance/` load the simulated predictions into six designs and time the same queries (22.6 million rows, after the test outage is removed). SQL Server 2022 with 3 GB of memory and 4 cores, fastest of six runs:

| Design | Size | One bus at one stop, one day | One day by route |
|---|---|---|---|
| Heap | 1,070 MB | 548 ms | 659 ms |
| Clustered rowstore, page compressed | 420 MB | 662 ms | 1,765 ms |
| Same, plus covering index | 901 MB | 0.1 ms | 1,756 ms |
| Columnstore | 255 MB | 133 ms | 63 ms |
| **Columnstore, partitioned by day** | **162 MB** | **2.5 ms** | **12 ms** |
| Same, plus covering index | 711 MB | 0.1 ms | 13 ms |

The project uses the partitioned columnstore. The covering index is faster for a single bus, but it makes the table four times bigger to save about 2 ms. The live table uses weekly partitions.

The table above was loaded in bulk. The collector adds about 3,400 rows at a time, and SQL Server keeps small batches like that uncompressed until there are about a million, so I would expect the newest few hours of live data to be bigger and slower to read. I haven't timed that.

Two other results:

- **Removing a day:** `DELETE` took 22.8 seconds. Truncating the partition took 4 ms.
- **Parameter types:** passing `NVARCHAR` to a `VARCHAR` column took the covering index lookup from 0.1 ms to 849 ms (a `VARCHAR` parameter took 0.2 ms), because the index could no longer be used for a seek. .NET strings are sent as `NVARCHAR` by default.

## Tests

`tests/simulate.sql` creates buses with known arrivals, and `tests/check_visits.sql` processes them in uneven slices with a 20-minute outage. The result was identical to a single full run. Every visit marked arrived or vanished was right, and the outage was not counted as vanished buses. The script stops with an error if any of this fails. Simulated data is tidier than the real feed.

`collector-tests/` has a few C# tests for reading the TfL response. Run them with `dotnet test collector-tests` (needs the .NET 10 SDK).

## Run it

You need Docker and a free [TfL API key](https://api-portal.tfl.gov.uk/).

1. Copy `.env.example` to `.env` and fill it in.
2. `docker compose up -d --build`. It waits for SQL Server to be ready, then the collector logs errors until the tables exist.
3. `bash run.sh sql/01_tables.sql`, then `bash run.sh sql/02_visits.sql`
4. `docker compose logs -f collector` to check it is saving.
5. `bash run.sh sql/03_accuracy.sql` for the results.

For the tests, pass a database name, for example `bash run.sh tests/simulate.sql BusTest`, after creating the tables there the same way. The full test takes several minutes.

Expect a few million rows a day.

Powered by TfL Open Data.
