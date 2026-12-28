using System.Data;
using System.Text.Json;

public static class ArrivalParser
{
    public static DataTable Parse(JsonElement arrivals, DateTime capturedAt)
    {
        var table = new DataTable();
        table.Columns.Add("captured_at", typeof(DateTime));
        table.Columns.Add("line_id", typeof(string));
        table.Columns.Add("vehicle_id", typeof(string));
        table.Columns.Add("stop_id", typeof(string));
        table.Columns.Add("expected_arrival", typeof(DateTime));
        table.Columns.Add("seconds_to_stop", typeof(int));

        var predictions = arrivals.Deserialize<List<Prediction>>(JsonSerializerOptions.Web)!
            .Where(p => p.IsComplete)
            // one prediction for each bus at each stop, so keep the soonest
            .OrderBy(p => p.ExpectedArrival)
            .DistinctBy(p => (p.VehicleId, p.NaptanId, p.LineId));

        foreach (var p in predictions)
        {
            // TfL can send the same reply for a minute, so its own countdown may be out of date
            var expected = p.ExpectedArrival!.Value.ToUniversalTime();
            var secondsToStop = (int)(expected - capturedAt).TotalSeconds;
            table.Rows.Add(capturedAt, p.LineId, p.VehicleId, p.NaptanId, expected, secondsToStop);
        }
        return table;
    }

    record Prediction(string? LineId, string? VehicleId, string? NaptanId, DateTime? ExpectedArrival)
    {
        public bool IsComplete => !string.IsNullOrEmpty(LineId) && !string.IsNullOrEmpty(VehicleId)
            && !string.IsNullOrEmpty(NaptanId) && ExpectedArrival != null;
    }
}
