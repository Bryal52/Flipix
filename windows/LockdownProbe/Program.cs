// Uses only this computer's own addresses: nothing is sent to the internet.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using Flipix;

if (Lockdown.RunCommand(args) is { } code) return code;

if (args is ["type"]) return LiveTyping.Run();
if (args is ["icon", var iconPid]) return TrayCheck.Icon(int.Parse(iconPid));
if (args is ["answer", var askPid, var button, var shot]) return TrayCheck.Answer(int.Parse(askPid), int.Parse(button), shot);
if (args is ["settings", var formPid, var formShot]) return TrayCheck.Settings(int.Parse(formPid), formShot);

// "serve": a second copy of this exe elsewhere, not blocked, that the probe connects to.
// It writes down every UDP packet that really arrives.
string arrived = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "udp.txt"));
if (args is ["serve"])
{
    File.WriteAllText(arrived, "");
    foreach (var address in new[] { IPAddress.Loopback, IPAddress.IPv6Loopback })
    {
        var udp = new UdpClient(new IPEndPoint(address, 47812));
        _ = Task.Run(async () =>
        {
            while (true)
            {
                var got = await udp.ReceiveAsync();
                lock (arrived) File.AppendAllText(arrived, System.Text.Encoding.ASCII.GetString(got.Buffer) + "\n");
            }
        });
    }
    var servers = new[] { new TcpListener(IPAddress.Loopback, 47811), new TcpListener(IPAddress.IPv6Loopback, 47811) };
    foreach (var s in servers) s.Start();
    var accepts = servers.Select(async s => { while (true) (await s.AcceptTcpClientAsync()).Dispose(); });
    await Task.WhenAll(accepts);
}

int failures = 0;
void Check(string name, bool ok)
{
    if (!ok) failures++;
    Console.WriteLine($"{(ok ? "ok  " : "FAIL")} {name}");
}
bool Tcp(IPAddress to)
{
    using var s = new Socket(to.AddressFamily, SocketType.Stream, ProtocolType.Tcp);
    try { s.Connect(to, 47811); return true; } catch (SocketException e) { Console.WriteLine($"     {e.SocketErrorCode}"); return false; }
}
// Windows may drop a blocked datagram without telling the sender, so what counts is whether it arrives.
bool Udp(IPAddress to, bool connected)
{
    string text = Guid.NewGuid().ToString();
    using var s = new Socket(to.AddressFamily, SocketType.Dgram, ProtocolType.Udp);
    string sent = "sent";
    try
    {
        var data = System.Text.Encoding.ASCII.GetBytes(text);
        if (connected) s.Connect(to, 47812);
        for (int i = 0; i < 3; i++) { if (connected) s.Send(data); else s.SendTo(data, new IPEndPoint(to, 47812)); }
    }
    catch (SocketException e) { sent = e.SocketErrorCode.ToString(); }
    Thread.Sleep(700);
    using var file = new StreamReader(new FileStream(arrived, FileMode.Open, FileAccess.Read, FileShare.ReadWrite));
    bool got = file.ReadToEnd().Contains(text);
    Console.WriteLine($"     {sent}, {(got ? "arrived" : "did not arrive")}");
    return got;
}
bool Http()
{
    using var c = new HttpClient { Timeout = TimeSpan.FromSeconds(5) };
    try { c.GetAsync("http://127.0.0.1:47811/").Wait(); return true; }
    // The server hangs up without an answer: only a refused permission counts as blocked.
    catch (Exception e) { return !e.ToString().Contains("AccessDenied") && !e.ToString().Contains("10013"); }
}
bool Child()
{
    try { using var p = Process.Start(new ProcessStartInfo("cmd.exe", "/c exit") { UseShellExecute = false }); return p != null; }
    catch (System.ComponentModel.Win32Exception) { return false; }
}
bool Link()
{
    try { using var p = Process.Start(new ProcessStartInfo("cmd.exe", "/c exit") { UseShellExecute = true }); return p != null; }
    catch (System.ComponentModel.Win32Exception) { return false; }
}

bool open = args is ["open"];
Check(open ? "filters absent" : "filters present", Lockdown.IsClosed() != open);
Check("tcp v4", Tcp(IPAddress.Loopback) == open);
Check("tcp v6", Tcp(IPAddress.IPv6Loopback) == open);
Check("udp v4", Udp(IPAddress.Loopback, false) == open);
Check("udp v4 connected", Udp(IPAddress.Loopback, true) == open);
Check("udp v6", Udp(IPAddress.IPv6Loopback, false) == open);
Check("http", Http() == open);
if (!open)
{
    Check("child process works before", Child());
    Check("child process ban accepted", Lockdown.ForbidChildProcesses());
    Check("child process blocked", !Child());
    Check("shell launch blocked", !Link());
}
return failures == 0 ? 0 : 1;
