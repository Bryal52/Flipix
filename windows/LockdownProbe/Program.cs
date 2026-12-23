// Uses only this computer's own addresses: nothing is sent to the internet.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using Flipix;

if (Lockdown.RunCommand(args) is { } code) return code;

// "serve": a second copy of this exe elsewhere, not blocked, that the probe connects to.
if (args is ["serve"])
{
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
bool Udp()
{
    using var s = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
    try { s.SendTo([1], new IPEndPoint(IPAddress.Loopback, 47812)); return true; } catch (SocketException) { return false; }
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
Check("udp", Udp() == open);
Check("http", Http() == open);
if (!open)
{
    Check("child process works before", Child());
    Check("child process ban accepted", Lockdown.ForbidChildProcesses());
    Check("child process blocked", !Child());
    Check("shell launch blocked", !Link());
}
return failures == 0 ? 0 : 1;
