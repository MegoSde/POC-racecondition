USE CafeBooking;
GO

DECLARE @name NVARCHAR(100) = N'Load';  -- <-- sæt navn her

SELECT
    r.reservation_id,
    r.customer_name,
    r.start_ts,
    r.end_ts,
    r.party_size,
    r.status,

    x.tables_list AS strict_tables,
    x.tables_count AS strict_tables_count,
    COALESCE(x.table_seats_sum, 0) AS strict_table_seats_sum,

    -- “korrupt” indikator: hvor mange pladser har bordene vs ønsket
    (COALESCE(x.table_seats_sum, 0) - r.party_size) AS diff_tableSeats_minus_partySize,

    -- diagnose: slot rows (forventet: tables_count * 8)
    COALESCE(x.slot_rows, 0) AS strict_slot_rows,
    (COALESCE(x.tables_count, 0) * 8) AS expected_slot_rows,
    (COALESCE(x.slot_rows, 0) - COALESCE(x.tables_count, 0) * 8) AS diff_slotRows_minus_expected

FROM cafe.Reservation r
OUTER APPLY (
    SELECT
        dt.tables_count,
        dt.table_seats_sum,
        dt.tables_list,
        sr.slot_rows
    FROM
    (
        -- DISTINCT tables for this reservation
        SELECT
            COUNT(*) AS tables_count,
            SUM(t.seats) AS table_seats_sum,
            STRING_AGG(CONCAT(CAST(d.table_id AS VARCHAR(10)), '(', CAST(t.seats AS VARCHAR(10)), ')'), ', ')
              WITHIN GROUP (ORDER BY d.table_id) AS tables_list
        FROM (
            SELECT DISTINCT s.table_id
            FROM cafe_strict.ReservationTableSlot s
            WHERE s.reservation_id = r.reservation_id
        ) d
        JOIN cafe.[Table] t ON t.table_id = d.table_id
    ) dt
    CROSS APPLY
    (
        -- total slot rows for this reservation (can reveal partial inserts)
        SELECT COUNT(*) AS slot_rows
        FROM cafe_strict.ReservationTableSlot s
        WHERE s.reservation_id = r.reservation_id
    ) sr
) x
WHERE r.customer_name = @name
ORDER BY r.reservation_id DESC;
