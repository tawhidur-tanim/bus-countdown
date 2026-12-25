using System.Data;
using System.Text.Json;

public static class ArrivalParser
{
    // Turns TfL's list of arrivals into rows for dbo.prediction.
    public static DataTable Parse(JsonElement arrivals, DateTime capturedAt)
    {
        var table = new DataTable();
        table.Columns.Add("captured_at", typeof(DateTime));
        table.Columns.Add("line_id", typeof(string));
        table.Columns.Add("vehicle_id", typeof(string));
        table.Columns.Add("stop_id", typeof(string));
        table.Columns.Add("expected_arrival", typeof(DateTime));
        table.Columns.Add("seconds_to_stop", typeof(int));

        foreach (var p in arrivals.EnumerateArray())
        {
            table.Rows.Add(
                capturedAt,
                p.GetProperty("lineId").GetString(),
                p.GetProperty("vehicleId").GetString(),
                p.GetProperty("naptanId").GetString(),
                p.GetProperty("expectedArrival").GetDateTime().ToUniversalTime(),
                p.GetProperty("timeToStation").GetInt32());
        }
        return table;
    }
}
