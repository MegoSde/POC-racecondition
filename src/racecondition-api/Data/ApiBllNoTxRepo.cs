using Microsoft.Data.SqlClient;
using racecondition_api.Contracts;

namespace racecondition_api.Data;

public class ApiBllNoTxRepo
{
    private readonly Db _db;
    public ApiBllNoTxRepo(Db db) => _db = db;

    // Reuse strict free-seats SP
    public async Task<List<FreeSeatSlot>> GetFreeSeats(DateTime date)
    {
        using var conn = _db.Open();
        using var cmd = new SqlCommand("cafe_strict.usp_get_free_seats", conn);
        cmd.CommandType = System.Data.CommandType.StoredProcedure;
        cmd.Parameters.AddWithValue("@date", date.Date);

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
                FreeSeats = reader.GetInt32(4),
            });
        }
        return list;
    }

    public async Task<(bool Ok, string Message)> ReserveNoTx(ReserveRequest req)
    {
        var start = req.StartTime;
        var end = start.AddHours(2);

        using var conn = _db.Open();

        // 1) Opening hours check (reuse your existing function)
        using (var oh = new SqlCommand(@"
SELECT open_dt, close_dt, is_closed
FROM cafe.fn_opening_hours_for_date(@d);", conn))
        {
            oh.Parameters.AddWithValue("@d", start.Date);
            using var r = await oh.ExecuteReaderAsync();
            if (!await r.ReadAsync())
                return (false, "Reservation failed: opening hours missing");
            var openDt = r.GetDateTime(0);
            var closeDt = r.GetDateTime(1);
            var isClosed = r.GetBoolean(2);

            if (isClosed) return (false, "Reservation failed: cafe is closed");
            if (start < openDt || end > closeDt)
                return (false, "Reservation failed: outside opening hours");
        }

        // 2) Find AVAILABLE tables (based on strict slot table)
        var avail = new List<(int TableId, int Seats)>();
        using (var cmd = new SqlCommand(@"
SELECT t.table_id, t.seats
FROM cafe.[Table] t
WHERE t.is_active = 1
  AND NOT EXISTS (
    SELECT 1
    FROM cafe_strict.ReservationTableSlot s
    WHERE s.table_id = t.table_id
      AND s.slot_start >= @start
      AND s.slot_start <  @end
  )
ORDER BY t.seats ASC, t.table_id ASC;
", conn))
        {
            cmd.Parameters.AddWithValue("@start", start);
            cmd.Parameters.AddWithValue("@end", end);

            using var reader = await cmd.ExecuteReaderAsync();
            while (await reader.ReadAsync())
                avail.Add((reader.GetInt32(0), reader.GetInt32(1)));
        }

        var availSeats = avail.Sum(x => x.Seats);
        if (availSeats < req.PartySize)
            return (false, "Reservation failed: not enough seats");

        // 3) Create reservation row FIRST (this is intentionally risky without tx)
        long reservationId;
        using (var ins = new SqlCommand(@"
INSERT INTO cafe.Reservation(start_ts, end_ts, customer_name, party_size, status)
OUTPUT INSERTED.reservation_id
VALUES (@start, @end, @name, @size, 'confirmed');", conn))
        {
            ins.Parameters.AddWithValue("@start", start);
            ins.Parameters.AddWithValue("@end", end);
            ins.Parameters.AddWithValue("@name", req.CustomerName);
            ins.Parameters.AddWithValue("@size", req.PartySize);

            reservationId = (long)await ins.ExecuteScalarAsync();
        }

        // 4) Best-fit greedy pick tables (same idea as SP)
        int remaining = req.PartySize;

        // We'll mutate avail; easiest as local list
        while (remaining > 0)
        {
            (int TableId, int Seats)? pick = null;

            // 4a) largest table <= remaining
            pick = avail
                .Where(x => x.Seats <= remaining)
                .OrderByDescending(x => x.Seats)
                .ThenBy(x => x.TableId)
                .Cast<(int TableId, int Seats)?>()
                .FirstOrDefault();

            // 4b) else smallest table > remaining
            if (pick is null)
            {
                pick = avail
                    .OrderBy(x => x.Seats)
                    .ThenBy(x => x.TableId)
                    .Cast<(int TableId, int Seats)?>()
                    .FirstOrDefault();
            }

            if (pick is null)
                return (false, "Reservation failed: could not assign enough tables");

            avail.Remove(pick.Value);

            // 5) Insert 15-min slots for picked table (NO TRANSACTION on purpose)
            // Any conflict here => partial state possible (demo!)
            var slot = start;
            while (slot < end)
            {
                try
                {
                    using var slotCmd = new SqlCommand(@"
INSERT INTO cafe_strict.ReservationTableSlot(table_id, slot_start, reservation_id)
VALUES (@tid, @slot, @rid);", conn);

                    slotCmd.Parameters.AddWithValue("@tid", pick.Value.TableId);
                    slotCmd.Parameters.AddWithValue("@slot", slot);
                    slotCmd.Parameters.AddWithValue("@rid", reservationId);

                    await slotCmd.ExecuteNonQueryAsync();
                }
                catch (SqlException ex) when (ex.Number is 2627 or 2601)
                {
                    // Unique/PK conflict: someone else grabbed the table/slot
                    return (false, "Reservation failed: conflict (slot already booked)");
                }

                slot = slot.AddMinutes(15);
            }

            remaining -= pick.Value.Seats;
        }

        // Match naive-style message
        return (true, "Reservation attempted (check DB for effects)");
    }
}
