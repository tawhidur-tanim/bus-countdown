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
