namespace racecondition_api.Data;

public static class BookingMutex
{
    // One lock for all reservations in this API instance.
    // This is intentional for demo: it serializes all bookings.
    public static readonly SemaphoreSlim Global = new(1, 1);
}