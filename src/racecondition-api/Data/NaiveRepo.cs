using Microsoft.Data.SqlClient;
using racecondition_api.Contracts;

namespace racecondition_api.Data;

public class NaiveRepo
{
    private readonly Db _db;

    public NaiveRepo(Db db) { _db = db; }

    public async Task<List<FreeSeatSlot>> GetFreeSeats(DateTime date)
    {
        using var conn = _db.Open();
        using var cmd = new SqlCommand("cafe.usp_get_free_seats", conn);
        cmd.CommandType = System.Data.CommandType.StoredProcedure;
        cmd.Parameters.AddWithValue("@date", date);

        using var reader = await cmd.ExecuteReaderAsync();
        var list = new List<FreeSeatSlot>();
        while (await reader.ReadAsync())
        {
            list.Add(new FreeSeatSlot {
                SlotStart = reader.GetDateTime(0),
                SlotEnd = reader.GetDateTime(1),
                TotalSeats = reader.GetInt32(2),
                BookedSeats = reader.GetInt32(3),
                FreeSeats = reader.GetInt32(4)
            });
        }
        return list;
    }

    public async Task<object> Reserve(ReserveRequest req)
    {
        using var conn = _db.Open();
        using var cmd = new SqlCommand("cafe.usp_reserve_table_naive", conn);
        cmd.CommandType = System.Data.CommandType.StoredProcedure;
        cmd.Parameters.AddWithValue("@starttime", req.StartTime);
        cmd.Parameters.AddWithValue("@customer_name", req.CustomerName);
        cmd.Parameters.AddWithValue("@party_size", req.PartySize);

        await cmd.ExecuteNonQueryAsync();
        return new { message = "Reservation attempted (check DB for effects)" };
    }
}
