using Microsoft.Data.SqlClient;
using racecondition_api.Contracts;

namespace racecondition_api.Data;

public class StrictRepo
{
    private readonly Db _db;
    public StrictRepo(Db db) => _db = db;

    public async Task<List<FreeSeatSlot>> GetFreeSeats(DateTime date)
    {
        using var conn = _db.Open();
        using var cmd = new SqlCommand("cafe_strict.usp_get_free_seats", conn);
        cmd.CommandType = System.Data.CommandType.StoredProcedure;
        cmd.Parameters.AddWithValue("@date", date);

        using var reader = await cmd.ExecuteReaderAsync();
        var list = new List<FreeSeatSlot>();

        while (await reader.ReadAsync())
        {
            list.Add(new FreeSeatSlot
            {
                SlotStart = reader.GetDateTime(0),
                SlotEnd = reader.GetDateTime(1),
                TotalSeats = reader.GetInt32(2),
                BookedSeats = reader.GetInt32(3),
                FreeSeats = reader.GetInt32(4)
            });
        }

        return list;
    }

    public async Task<(bool Ok, long? ReservationId, string? Message)> Reserve(ReserveRequest req)
    {
        using var conn = _db.Open();
        using var cmd = new SqlCommand("cafe_strict.usp_reserve_table", conn);
        cmd.CommandType = System.Data.CommandType.StoredProcedure;

        cmd.Parameters.AddWithValue("@starttime", req.StartTime);
        cmd.Parameters.AddWithValue("@customer_name", req.CustomerName);
        cmd.Parameters.AddWithValue("@party_size", req.PartySize);

        using var reader = await cmd.ExecuteReaderAsync();

        // SP returnerer altid 1 række:
        // ok bit, reservation_id (nullable), error_number, error_message
        if (!await reader.ReadAsync())
            return (false, null, "Ukendt fejl");

        var ok = reader.GetBoolean(reader.GetOrdinal("ok"));

        if (ok)
        {
            var idOrd = reader.GetOrdinal("reservation_id");
            var id = reader.IsDBNull(idOrd) ? (long?)null : reader.GetInt64(idOrd);
            return (true, id, null);
        }

        var msgOrd = reader.GetOrdinal("error_message");
        var msg = reader.IsDBNull(msgOrd) ? "Optaget" : reader.GetString(msgOrd);
        return (false, null, msg);
    }
}
