using System.Data;
using System.Text.Json;
using Xunit;

public class ArrivalParserTests
{
    static readonly DateTime CapturedAt = new(2027, 1, 4, 9, 0, 0, DateTimeKind.Utc);

    static DataTable Parse(string json)
    {
        using var document = JsonDocument.Parse(json);
        return ArrivalParser.Parse(document.RootElement, CapturedAt);
    }

    [Fact]
    public void Copies_each_field_to_its_column()
    {
        var table = Parse("""
            [{ "lineId": "25", "vehicleId": "SK20AXV", "naptanId": "490006059W",
               "expectedArrival": "2027-01-04T09:05:00Z", "timeToStation": 300 }]
            """);

        var row = Assert.Single(table.Rows.Cast<DataRow>());
        Assert.Equal(CapturedAt, row["captured_at"]);
        Assert.Equal("25", row["line_id"]);
        Assert.Equal("SK20AXV", row["vehicle_id"]);
        Assert.Equal("490006059W", row["stop_id"]);
        Assert.Equal(new DateTime(2027, 1, 4, 9, 5, 0), row["expected_arrival"]);
        Assert.Equal(300, row["seconds_to_stop"]);
    }

    [Fact]
    public void Converts_expected_arrival_to_utc()
    {
        var table = Parse("""
            [{ "lineId": "25", "vehicleId": "SK20AXV", "naptanId": "490006059W",
               "expectedArrival": "2027-07-04T10:05:00+01:00", "timeToStation": 300 }]
            """);

        Assert.Equal(new DateTime(2027, 7, 4, 9, 5, 0), table.Rows[0]["expected_arrival"]);
    }

    [Theory]
    [InlineData("lineId")]
    [InlineData("vehicleId")]
    [InlineData("naptanId")]
    [InlineData("expectedArrival")]
    public void Skips_a_record_with_a_missing_field(string field)
    {
        var good = """
            { "lineId": "25", "vehicleId": "SK20AXV", "naptanId": "490006059W",
              "expectedArrival": "2027-01-04T09:05:00Z", "timeToStation": 300 }
            """;
        var missing = good.Replace(field, "other");
        var empty = good.Replace("SK20AXV", "");

        var table = Parse($"[{missing}, {empty}, {good}]");

        Assert.Single(table.Rows.Cast<DataRow>());
    }

    [Fact]
    public void Keeps_the_soonest_when_a_bus_is_listed_twice()
    {
        var table = Parse("""
            [{ "lineId": "25", "vehicleId": "SK20AXV", "naptanId": "490006059W",
               "expectedArrival": "2027-01-04T09:25:00Z", "timeToStation": 1500 },
             { "lineId": "25", "vehicleId": "SK20AXV", "naptanId": "490006059W",
               "expectedArrival": "2027-01-04T09:05:00Z", "timeToStation": 300 }]
            """);

        var row = Assert.Single(table.Rows.Cast<DataRow>());
        Assert.Equal(300, row["seconds_to_stop"]);
    }
}
