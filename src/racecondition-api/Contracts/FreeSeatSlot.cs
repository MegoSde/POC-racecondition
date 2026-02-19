namespace racecondition_api.Contracts;

public class FreeSeatSlot
{
    public DateTime SlotStart { get; set; }
    public DateTime SlotEnd { get; set; }
    public int TotalSeats { get; set; }
    public int BookedSeats { get; set; }
    public int FreeSeats { get; set; }
}
