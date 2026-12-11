using System.ServiceProcess;

internal sealed class LabAgent : ServiceBase
{
    public LabAgent()
    {
        ServiceName = "LabAgent";
        CanStop = true;
    }

    protected override void OnStart(string[] args) { }
    protected override void OnStop() { }

    private static void Main()
    {
        ServiceBase.Run(new LabAgent());
    }
}
