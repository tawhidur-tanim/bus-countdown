# London bus prediction accuracy

TfL publishes live bus predictions but not when the buses actually arrived. A small C# program saves the predictions for ten routes every minute, and SQL Server works out how far out they were and how often a bus dropped off the board early.

There are no accuracy results yet, as the collector has only run live for a few minutes. The SQL is tested on simulated data, which is tidier than the real feed.

## Running it

You need Docker and a free [TfL API key](https://api-portal.tfl.gov.uk/). Copy `.env.example` to `.env`, fill it in, then:

```
docker compose up -d --build
bash run.sh sql/01_tables.sql
bash run.sh sql/02_visits.sql
```

The collector logs errors until the tables exist. Ten routes is a few million rows a day.

Leave it for a few hours, then run `bash run.sh sql/03_accuracy.sql` for the results.

## How arrivals are worked out

`sql/02_visits.sql` groups the predictions into visits (one bus, one stop, one trip), reading only what is new since the last run. If a bus was two minutes away or less when last seen, I count it as arrived at the predicted time. Any that dropped off earlier are counted as vanished, though they may still have come. Visits cut off by a gap in collection are left out.

Short countdowns look better than they are, because the arrival time is TfL's own last prediction.

## Table design

The predictions table is a columnstore with weekly partitions. I timed six designs on the simulated data, and partitioned by day it took 162 MB against 1,070 MB for a plain heap. The timings are in [performance](performance/README.md).

## Tests

`dotnet test collector-tests` covers the parsing and needs the .NET 10 SDK. The SQL tests take several minutes and use their own database:

```
bash run.sh sql/01_tables.sql BusTest
bash run.sh sql/02_visits.sql BusTest
bash run.sh tests/simulate.sql BusTest
bash run.sh tests/check_visits.sql BusTest
```

On simulated buses with a 20-minute outage, every arrived or vanished visit was right, and loading in slices matched one full run.

Powered by TfL Open Data.
