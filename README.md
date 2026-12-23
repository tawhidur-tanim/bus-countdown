# London bus prediction accuracy

How far out are the countdowns at London bus stops, and how often does a bus vanish from the board before it arrives? Transport for London (TfL) publishes live predictions but not actual arrivals, so this project collects the predictions every minute and works out the rest in SQL Server.

## How it works

A small C# program polls ten bus routes once a minute, about 3,400 predictions each time, and bulk copies them into SQL Server.

![Collector log](docs/collector-running.png)

![Saved predictions for route 25](docs/saved-predictions.png)

`sql/02_visits.sql` groups them into visits (one bus, one stop, one trip) with `LAG` and a running total. It is incremental: each run reads only new predictions and the visits still open. `sql/03_accuracy.sql` reports the error by countdown length and the share of buses that vanished.

- A bus has **arrived** if its last prediction was two minutes or less away. That prediction is used as the arrival time.
- It has **vanished** if it dropped off the feed earlier. It may still have come.
- It is **interrupted** if the collector was down at the time, so we can't tell.

Short countdowns will look better than they are, because the arrival time is itself TfL's last prediction.

## Tests

`tests/simulate.sql` creates buses with known arrivals, and `tests/check_visits.sql` processes them in uneven slices with a 20-minute outage. The result was identical to a single full run. Every visit marked arrived or vanished was right, and the outage was not counted as vanished buses. Simulated data is tidier than the real feed.

## Run it

You need Docker and a free [TfL API key](https://api-portal.tfl.gov.uk/).

1. Copy `.env.example` to `.env` and fill it in.
2. `docker compose up -d --build`. The collector logs errors until the tables exist.
3. `bash run.sh sql/01_tables.sql`, then `bash run.sh sql/02_visits.sql`
4. `docker compose logs -f collector` to check it is saving.
5. `bash run.sh sql/03_accuracy.sql` for the results.

For the tests, pass a database name, for example `bash run.sh tests/simulate.sql BusTest`, after creating the tables there the same way. The full test takes several minutes.

Expect a few million rows a day.

Powered by TfL Open Data.
