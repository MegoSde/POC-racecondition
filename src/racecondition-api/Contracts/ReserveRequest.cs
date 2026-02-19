namespace racecondition_api.Contracts;

public class ReserveRequest
{
    public DateTime StartTime { get; set; }
    public string CustomerName { get; set; } = "";
    public int PartySize { get; set; }
}
