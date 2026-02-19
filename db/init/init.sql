/*
  CafeBooking init.sql (MSSQL)
  - cafe (naive): allows double booking (no constraints preventing overlap)
  - cafe_strict (strict): prevents double booking via 15-min slot table with PK(table_id, slot_start)

  Objects:
    cafe.[Table]
    cafe.OpeningHoursDefault
    cafe.OpeningHoursOverride
    cafe.Reservation
    cafe.ReservationTable
    cafe.fn_opening_hours_for_date(@date)

    cafe.usp_get_free_seats(@date)
    cafe.usp_reserve_table_naive(@starttime, @customer_name, @party_size)

    cafe_strict.ReservationTableSlot
    cafe_strict.usp_reserve_table(@starttime, @customer_name, @party_size)
    cafe_strict.usp_get_free_seats(@date)   -- counts DISTINCT tables in 2h window
*/

-- Create DB if missing (safe to rerun)
IF DB_ID(N'CafeBooking') IS NULL
BEGIN
  CREATE DATABASE CafeBooking;
END
GO

USE CafeBooking;
GO

--------------------------------------------------------------------------------
-- Schemas
--------------------------------------------------------------------------------
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'cafe')
BEGIN
EXEC(N'CREATE SCHEMA cafe');
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'cafe_strict')
BEGIN
EXEC(N'CREATE SCHEMA cafe_strict');
END
GO

--------------------------------------------------------------------------------
-- DROP (dependencies first)
--------------------------------------------------------------------------------

-- Strict first (FKs reference cafe tables)
IF OBJECT_ID(N'cafe_strict.usp_get_free_seats', N'P') IS NOT NULL
DROP PROCEDURE cafe_strict.usp_get_free_seats;
GO
IF OBJECT_ID(N'cafe_strict.usp_reserve_table', N'P') IS NOT NULL
DROP PROCEDURE cafe_strict.usp_reserve_table;
GO
IF OBJECT_ID(N'cafe_strict.ReservationTableSlot', N'U') IS NOT NULL
DROP TABLE cafe_strict.ReservationTableSlot;
GO

-- cafe procs/functions
IF OBJECT_ID(N'cafe.usp_get_free_seats', N'P') IS NOT NULL
DROP PROCEDURE cafe.usp_get_free_seats;
GO
IF OBJECT_ID(N'cafe.usp_reserve_table_naive', N'P') IS NOT NULL
DROP PROCEDURE cafe.usp_reserve_table_naive;
GO
IF OBJECT_ID(N'cafe.fn_opening_hours_for_date', N'IF') IS NOT NULL
DROP FUNCTION cafe.fn_opening_hours_for_date;
GO

-- cafe tables (children first)
IF OBJECT_ID(N'cafe.ReservationTable', N'U') IS NOT NULL DROP TABLE cafe.ReservationTable;
IF OBJECT_ID(N'cafe.Reservation', N'U') IS NOT NULL DROP TABLE cafe.Reservation;
IF OBJECT_ID(N'cafe.OpeningHoursOverride', N'U') IS NOT NULL DROP TABLE cafe.OpeningHoursOverride;
IF OBJECT_ID(N'cafe.OpeningHoursDefault', N'U') IS NOT NULL DROP TABLE cafe.OpeningHoursDefault;
IF OBJECT_ID(N'cafe.[Table]', N'U') IS NOT NULL DROP TABLE cafe.[Table];
GO

--------------------------------------------------------------------------------
-- TABLES (cafe)
--------------------------------------------------------------------------------

CREATE TABLE cafe.[Table] (
                              table_id        INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    name            NVARCHAR(50) NOT NULL,
    seats           INT NOT NULL CHECK (seats > 0),
    is_active       BIT NOT NULL CONSTRAINT DF_Table_is_active DEFAULT(1)
    );
GO

-- Opening hours default per weekday (1=Mon..7=Sun)
CREATE TABLE cafe.OpeningHoursDefault (
                                          weekday         TINYINT NOT NULL PRIMARY KEY CHECK (weekday BETWEEN 1 AND 7),
                                          open_time       TIME(0) NULL,
                                          close_time      TIME(0) NULL,
                                          is_closed       BIT NOT NULL CONSTRAINT DF_OHD_is_closed DEFAULT(0),
                                          CHECK (
                                              (is_closed = 1 AND open_time IS NULL AND close_time IS NULL)
                                                  OR
                                              (is_closed = 0 AND open_time IS NOT NULL AND close_time IS NOT NULL AND close_time > open_time)
                                              )
);
GO

-- Opening hours override per date
CREATE TABLE cafe.OpeningHoursOverride (
    [date]          DATE NOT NULL PRIMARY KEY,
     open_time       TIME(0) NULL,
     close_time      TIME(0) NULL,
     is_closed       BIT NOT NULL CONSTRAINT DF_OHO_is_closed DEFAULT(0),
     note            NVARCHAR(200) NULL,
     CHECK (
         (is_closed = 1 AND open_time IS NULL AND close_time IS NULL)
             OR
         (is_closed = 0 AND open_time IS NOT NULL AND close_time IS NOT NULL AND close_time > open_time)
         )
);
GO

-- Reservations
CREATE TABLE cafe.Reservation (
                                  reservation_id  BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
                                  start_ts        DATETIME2(0) NOT NULL,
                                  end_ts          DATETIME2(0) NOT NULL,
                                  customer_name   NVARCHAR(100) NOT NULL,
                                  party_size      INT NOT NULL CHECK (party_size > 0),
                                  status          NVARCHAR(20) NOT NULL CONSTRAINT DF_Reservation_status DEFAULT('confirmed'),
                                  created_at      DATETIME2(0) NOT NULL CONSTRAINT DF_Reservation_created_at DEFAULT(SYSDATETIME()),
                                  CHECK (end_ts > start_ts)
);
GO

-- Mapping reservation -> tables (naive: allows overlapping double bookings)
CREATE TABLE cafe.ReservationTable (
                                       reservation_id  BIGINT NOT NULL,
                                       table_id        INT NOT NULL,
                                       PRIMARY KEY (reservation_id, table_id),
                                       CONSTRAINT FK_RT_Reservation FOREIGN KEY (reservation_id) REFERENCES cafe.Reservation(reservation_id),
                                       CONSTRAINT FK_RT_Table       FOREIGN KEY (table_id)       REFERENCES cafe.[Table](table_id)
);
GO

-- Helpful indexes for overlap queries
CREATE INDEX IX_Reservation_TimeRange ON cafe.Reservation (start_ts, end_ts) INCLUDE (party_size, status);
CREATE INDEX IX_RT_TableId ON cafe.ReservationTable (table_id, reservation_id);
GO

--------------------------------------------------------------------------------
-- FUNCTION (cafe)
--------------------------------------------------------------------------------
CREATE FUNCTION cafe.fn_opening_hours_for_date (@date DATE)
    RETURNS TABLE
    AS
RETURN
WITH d AS (
    SELECT
        @date AS [date],
        -- weekday 1..7 independent of @@DATEFIRST
        ((DATEPART(WEEKDAY, @date) + @@DATEFIRST - 2) % 7) + 1 AS weekday_1to7
),
oh AS (
    SELECT
        d.[date],
        COALESCE(o.is_closed, def.is_closed) AS is_closed,
        COALESCE(o.open_time, def.open_time) AS open_time,
        COALESCE(o.close_time, def.close_time) AS close_time
    FROM d
    LEFT JOIN cafe.OpeningHoursOverride o ON o.[date] = d.[date]
    JOIN cafe.OpeningHoursDefault def ON def.weekday = d.weekday_1to7
)
SELECT
    [date],
    is_closed,
    CASE WHEN is_closed = 1 THEN NULL
    ELSE CAST(CONCAT(CONVERT(varchar(10), [date], 120), ' ', CONVERT(varchar(8), open_time, 108)) AS DATETIME2(0))
END AS open_dt,
    CASE WHEN is_closed = 1 THEN NULL
         ELSE CAST(CONCAT(CONVERT(varchar(10), [date], 120), ' ', CONVERT(varchar(8), close_time, 108)) AS DATETIME2(0))
END AS close_dt
FROM oh;
GO

--------------------------------------------------------------------------------
-- STORED PROCEDURES (cafe)
--------------------------------------------------------------------------------

CREATE PROCEDURE cafe.usp_get_free_seats
    @date DATE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @open_dt DATETIME2(0), @close_dt DATETIME2(0), @is_closed BIT;

SELECT @open_dt = open_dt, @close_dt = close_dt, @is_closed = is_closed
FROM cafe.fn_opening_hours_for_date(@date);

IF (@is_closed = 1 OR @open_dt IS NULL OR @close_dt IS NULL)
BEGIN
SELECT CAST(NULL AS DATETIME2(0)) AS slot_start,
       CAST(NULL AS DATETIME2(0)) AS slot_end,
       CAST(0 AS INT) AS total_seats,
       CAST(0 AS INT) AS booked_seats,
       CAST(0 AS INT) AS free_seats
    WHERE 1 = 0;
RETURN;
END

    DECLARE @slot_end_limit DATETIME2(0) = DATEADD(HOUR, -2, @close_dt);

    DECLARE @total_seats INT = (
        SELECT COALESCE(SUM(seats), 0)
        FROM cafe.[Table]
        WHERE is_active = 1
    );

    ;WITH slots AS (
    SELECT @open_dt AS slot_start
    UNION ALL
    SELECT DATEADD(MINUTE, 15, slot_start)
    FROM slots
    WHERE DATEADD(MINUTE, 15, slot_start) <= @slot_end_limit
),
          slot_ranges AS (
              SELECT
                  slot_start,
                  DATEADD(HOUR, 2, slot_start) AS slot_end
              FROM slots
          ),
          booked AS (
              SELECT
                  sr.slot_start,
                  SUM(t.seats) AS booked_seats
              FROM slot_ranges sr
                       JOIN cafe.Reservation r
                            ON r.status = 'confirmed'
                                AND r.start_ts < sr.slot_end
                                AND r.end_ts   > sr.slot_start
                       JOIN cafe.ReservationTable rt ON rt.reservation_id = r.reservation_id
                       JOIN cafe.[Table] t ON t.table_id = rt.table_id
     GROUP BY sr.slot_start
                                 )
SELECT
    sr.slot_start,
    sr.slot_end,
    @total_seats AS total_seats,
    COALESCE(b.booked_seats, 0) AS booked_seats,
    (@total_seats - COALESCE(b.booked_seats, 0)) AS free_seats
FROM slot_ranges sr
         LEFT JOIN booked b ON b.slot_start = sr.slot_start
ORDER BY sr.slot_start
    OPTION (MAXRECURSION 32767);
END
GO

CREATE PROCEDURE cafe.usp_reserve_table_naive
    @starttime      DATETIME2(0),
    @customer_name  NVARCHAR(100),
    @party_size     INT
AS
BEGIN
    SET NOCOUNT ON;

    IF (@party_size IS NULL OR @party_size <= 0)
        THROW 50001, 'party_size must be > 0', 1;

    DECLARE @endtime DATETIME2(0) = DATEADD(HOUR, 2, @starttime);

    -- Opening hours check
    DECLARE @date DATE = CAST(@starttime AS DATE);
    DECLARE @open_dt DATETIME2(0), @close_dt DATETIME2(0), @is_closed BIT;

SELECT @open_dt = open_dt, @close_dt = close_dt, @is_closed = is_closed
FROM cafe.fn_opening_hours_for_date(@date);

IF (@is_closed = 1 OR @open_dt IS NULL OR @close_dt IS NULL)
        THROW 50002, 'Cafe is closed on that date', 1;

    IF (@starttime < @open_dt OR @endtime > @close_dt)
        THROW 50003, 'Reservation must fit inside opening hours (2 hours)', 1;

    -- total seats
    DECLARE @total_seats INT = (
        SELECT COALESCE(SUM(seats), 0)
        FROM cafe.[Table]
        WHERE is_active = 1
    );

    -- booked seats during window (counts table seats per overlapping reservation-table mapping)
    DECLARE @booked_seats INT = (
        SELECT COALESCE(SUM(t.seats), 0)
        FROM cafe.Reservation r
        JOIN cafe.ReservationTable rt ON rt.reservation_id = r.reservation_id
        JOIN cafe.[Table] t ON t.table_id = rt.table_id
        WHERE r.status = 'confirmed'
          AND r.start_ts < @endtime
          AND r.end_ts   > @starttime
    );

    DECLARE @free_seats INT = @total_seats - @booked_seats;

    IF (@free_seats < @party_size)
        THROW 50004, 'Not enough free seats for the full 2-hour window', 1;

    -- Create reservation
INSERT INTO cafe.Reservation (start_ts, end_ts, customer_name, party_size, status)
VALUES (@starttime, @endtime, @customer_name, @party_size, 'confirmed');

DECLARE @reservation_id BIGINT = SCOPE_IDENTITY();

    -- Pick tables: biggest first until >= party_size (naive, and does not exclude already-booked)
    DECLARE @picked TABLE (table_id INT PRIMARY KEY, seats INT);

INSERT INTO @picked(table_id, seats)
SELECT t.table_id, t.seats
FROM cafe.[Table] t
WHERE t.is_active = 1
ORDER BY t.seats DESC, t.table_id ASC;

;WITH ranked AS (
    SELECT table_id, seats,
           SUM(seats) OVER (ORDER BY seats DESC, table_id ASC ROWS UNBOUNDED PRECEDING) AS running_sum
    FROM @picked
)
 INSERT INTO cafe.ReservationTable(reservation_id, table_id)
SELECT @reservation_id, table_id
FROM ranked
WHERE running_sum - seats < @party_size;

-- Return reservation + tables
SELECT r.*
FROM cafe.Reservation r
WHERE r.reservation_id = @reservation_id;

SELECT rt.table_id, t.name, t.seats
FROM cafe.ReservationTable rt
         JOIN cafe.[Table] t ON t.table_id = rt.table_id
WHERE rt.reservation_id = @reservation_id
ORDER BY t.seats DESC, t.table_id ASC;
END
GO

--------------------------------------------------------------------------------
-- TABLE (cafe_strict)
--------------------------------------------------------------------------------

CREATE TABLE cafe_strict.ReservationTableSlot (
                                                  table_id        INT NOT NULL,
                                                  slot_start      DATETIME2(0) NOT NULL,
                                                  reservation_id  BIGINT NOT NULL,

                                                  CONSTRAINT PK_ReservationTableSlot PRIMARY KEY (table_id, slot_start),
                                                  CONSTRAINT FK_RTS_Reservation FOREIGN KEY (reservation_id) REFERENCES cafe.Reservation(reservation_id),
                                                  CONSTRAINT FK_RTS_Table       FOREIGN KEY (table_id)       REFERENCES cafe.[Table](table_id)
);
GO

CREATE INDEX IX_RTS_SlotStart ON cafe_strict.ReservationTableSlot(slot_start) INCLUDE (table_id, reservation_id);
GO

--------------------------------------------------------------------------------
-- STORED PROCEDURES (cafe_strict)
--------------------------------------------------------------------------------

CREATE PROCEDURE cafe_strict.usp_reserve_table
    @starttime      DATETIME2(0),
    @customer_name  NVARCHAR(100),
    @party_size     INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF (@party_size IS NULL OR @party_size <= 0)
        THROW 51001, 'party_size must be > 0', 1;

    DECLARE @endtime DATETIME2(0) = DATEADD(HOUR, 2, @starttime);

    -- Opening hours check
    DECLARE @date DATE = CAST(@starttime AS DATE);
    DECLARE @open_dt DATETIME2(0), @close_dt DATETIME2(0), @is_closed BIT;

SELECT @open_dt = open_dt, @close_dt = close_dt, @is_closed = is_closed
FROM cafe.fn_opening_hours_for_date(@date);

IF (@is_closed = 1 OR @open_dt IS NULL OR @close_dt IS NULL)
        THROW 51002, 'Cafe is closed on that date', 1;

    IF (@starttime < @open_dt OR @endtime > @close_dt)
        THROW 51003, 'Reservation must fit inside opening hours (2 hours)', 1;

BEGIN TRY
BEGIN TRAN;

        -- Available tables for the full window (based on existing slot rows)
        DECLARE @avail TABLE (table_id INT PRIMARY KEY, seats INT NOT NULL);

INSERT INTO @avail(table_id, seats)
SELECT t.table_id, t.seats
FROM cafe.[Table] t
WHERE t.is_active = 1
  AND NOT EXISTS (
    SELECT 1
    FROM cafe_strict.ReservationTableSlot s
    WHERE s.table_id = t.table_id
  AND s.slot_start >= @starttime
  AND s.slot_start <  @endtime
    );

DECLARE @avail_seats INT = (SELECT COALESCE(SUM(seats), 0) FROM @avail);
        IF (@avail_seats < @party_size)
            THROW 51004, 'Not enough seats for the full 2-hour window', 1;

        -- Create reservation
INSERT INTO cafe.Reservation (start_ts, end_ts, customer_name, party_size, status)
VALUES (@starttime, @endtime, @customer_name, @party_size, 'confirmed');

DECLARE @reservation_id BIGINT = SCOPE_IDENTITY();

        -- Best-fit greedy selection and slot inserts
        DECLARE @remaining INT = @party_size;
        DECLARE @pick_table_id INT;
        DECLARE @pick_seats INT;

        WHILE (@remaining > 0)
BEGIN
            SET @pick_table_id = NULL;
            SET @pick_seats = NULL;

            -- largest table <= remaining
SELECT TOP (1)
            @pick_table_id = table_id,
       @pick_seats = seats
FROM @avail
WHERE seats <= @remaining
ORDER BY seats DESC, table_id ASC;

-- else smallest table > remaining
IF (@pick_table_id IS NULL)
BEGIN
SELECT TOP (1)
            @pick_table_id = table_id,
       @pick_seats = seats
FROM @avail
ORDER BY seats ASC, table_id ASC;
END

            IF (@pick_table_id IS NULL)
                THROW 51005, 'Could not assign enough tables', 1;

DELETE FROM @avail WHERE table_id = @pick_table_id;

DECLARE @slot DATETIME2(0) = @starttime;
            WHILE (@slot < @endtime)
BEGIN
INSERT INTO cafe_strict.ReservationTableSlot (table_id, slot_start, reservation_id)
VALUES (@pick_table_id, @slot, @reservation_id);

SET @slot = DATEADD(MINUTE, 15, @slot);
END

            SET @remaining = @remaining - @pick_seats;
END

COMMIT;

SELECT CAST(1 AS BIT) AS ok, @reservation_id AS reservation_id;
END TRY
BEGIN CATCH
IF @@TRANCOUNT > 0 ROLLBACK;

SELECT CAST(0 AS BIT) AS ok,
       ERROR_NUMBER() AS error_number,
       ERROR_MESSAGE() AS error_message;
END CATCH
END
GO

-- Strict free seats: counts DISTINCT tables booked within each 2-hour window
CREATE PROCEDURE cafe_strict.usp_get_free_seats
    @date DATE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @open_dt DATETIME2(0), @close_dt DATETIME2(0), @is_closed BIT;

SELECT @open_dt = open_dt, @close_dt = close_dt, @is_closed = is_closed
FROM cafe.fn_opening_hours_for_date(@date);

IF (@is_closed = 1 OR @open_dt IS NULL OR @close_dt IS NULL)
BEGIN
SELECT CAST(NULL AS DATETIME2(0)) AS slot_start,
       CAST(NULL AS DATETIME2(0)) AS slot_end,
       CAST(0 AS INT) AS totalSeats,
       CAST(0 AS INT) AS bookedSeats,
       CAST(0 AS INT) AS freeSeats
    WHERE 1 = 0;
RETURN;
END

    DECLARE @slot_end_limit DATETIME2(0) = DATEADD(HOUR, -2, @close_dt);

    DECLARE @totalSeats INT = (
        SELECT COALESCE(SUM(seats), 0)
        FROM cafe.[Table]
        WHERE is_active = 1
    );

    ;WITH slots AS (
    SELECT @open_dt AS slot_start
    UNION ALL
    SELECT DATEADD(MINUTE, 15, slot_start)
    FROM slots
    WHERE DATEADD(MINUTE, 15, slot_start) <= @slot_end_limit
),
          slot_ranges AS (
              SELECT slot_start, DATEADD(HOUR, 2, slot_start) AS slot_end
              FROM slots
          )
     SELECT
         sr.slot_start,
         sr.slot_end,
         @totalSeats AS totalSeats,
         COALESCE(b.bookedSeats, 0) AS bookedSeats,
         (@totalSeats - COALESCE(b.bookedSeats, 0)) AS freeSeats
     FROM slot_ranges sr
                                 OUTER APPLY (
        SELECT SUM(t.seats) AS bookedSeats
        FROM (
            SELECT DISTINCT s.table_id
            FROM cafe_strict.ReservationTableSlot s
            WHERE s.slot_start >= sr.slot_start
              AND s.slot_start <  sr.slot_end
        ) d
        JOIN cafe.[Table] t ON t.table_id = d.table_id
    ) b
     ORDER BY sr.slot_start
     OPTION (MAXRECURSION 32767);
END
GO

--------------------------------------------------------------------------------
-- SEED DATA
--------------------------------------------------------------------------------
IF NOT EXISTS (SELECT 1 FROM cafe.[Table])
BEGIN
INSERT INTO cafe.[Table] (name, seats) VALUES
    (N'T1', 2),(N'T2', 2),(N'T3', 4),(N'T4', 4),(N'T5', 6),(N'T6', 6);
END
GO

IF NOT EXISTS (SELECT 1 FROM cafe.OpeningHoursDefault)
BEGIN
    -- Mon-Fri 08-18, Sat 09-16, Sun closed
INSERT INTO cafe.OpeningHoursDefault (weekday, open_time, close_time, is_closed) VALUES
                                                                                     (1,'08:00','18:00',0),
                                                                                     (2,'08:00','18:00',0),
                                                                                     (3,'08:00','18:00',0),
                                                                                     (4,'08:00','18:00',0),
                                                                                     (5,'08:00','18:00',0),
                                                                                     (6,'09:00','16:00',0),
                                                                                     (7,NULL,NULL,1);
END
GO

--------------------------------------------------------------------------------
-- SMOKE TESTS (optional)
--------------------------------------------------------------------------------
PRINT 'Smoke: objects exist';
SELECT
    OBJECT_ID('cafe.OpeningHoursOverride','U') AS OpeningHoursOverride,
    OBJECT_ID('cafe.fn_opening_hours_for_date','IF') AS fn_opening_hours_for_date,
    OBJECT_ID('cafe_strict.ReservationTableSlot','U') AS StrictSlots,
    OBJECT_ID('cafe_strict.usp_get_free_seats','P') AS strict_free_seats_sp,
    OBJECT_ID('cafe_strict.usp_reserve_table','P') AS strict_reserve_sp;
GO
