using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;

namespace Flipix;

/// Flipix has no way to the network: the Windows Filtering Platform (the layer under Windows Firewall) blocks
/// this exe in the kernel, incoming and outgoing, IPv4 and IPv6, local addresses included. The filters
/// survive restarts, work even when Windows Firewall is off, and cost nothing per key press.
/// Adding or removing them takes an administrator; checking them does not.
static class Lockdown
{
    public const string CloseArg = "--close-network", OpenArg = "--open-network", CheckArg = "--check-network";

    static readonly Guid[] Layers =
    {
        new("c38d57d1-05a7-4c33-904f-7fbceee60e82"),  // ALE_AUTH_CONNECT_V4
        new("4a72393b-319f-44bc-84c3-ba54dcb3b6b4"),  // ALE_AUTH_CONNECT_V6
        new("e1cd9fe7-f4b5-4273-96c0-592e487b8650"),  // ALE_AUTH_RECV_ACCEPT_V4
        new("a3b42c97-9f04-4672-b87e-cee9c483257f"),  // ALE_AUTH_RECV_ACCEPT_V6
    };
    static readonly Guid ConditionAppId = new("d78e1e87-8644-4ea5-9437-d809ecefc971");
    static readonly Guid SublayerUniversal = new("eebecc03-ced4-4380-819a-2734397b2b74");
    const uint Persistent = 1, ClearActionRight = 8, Disabled = 0x20, Block = 0x1001;
    const uint AlreadyExists = 0x80320009, FilterNotFound = 0x80320003;

    // Everyone may read the filter (0x80 = FWPM_ACTRL_READ, 0x20000 = READ_CONTROL); only administrators may change it.
    const string Security = "O:BAG:BAD:(A;;GA;;;BA)(A;;0x20080;;;WD)";

    /// Handles the service arguments. Null: a normal start.
    public static int? RunCommand(string[] args)
    {
        try
        {
            if (args.Contains(CloseArg)) { Add(); return 0; }
            if (args.Contains(OpenArg)) { Remove(); return 0; }
            if (args.Contains(CheckArg)) return IsClosed() && ForbidChildProcesses() ? 0 : 1;
            return null;
        }
        catch (Exception e)
        {
            Console.WriteLine(e.Message);
            return 2;
        }
    }

    /// Asks Windows for administrator rights once and adds the filters. False when the user said no.
    public static bool AskToClose()
    {
        try
        {
            using var p = Process.Start(new ProcessStartInfo(Environment.ProcessPath!, CloseArg) { UseShellExecute = true, Verb = "runas" });
            p!.WaitForExit();
            return p.ExitCode == 0 && IsClosed();
        }
        catch (Win32Exception) { return false; }
    }

    /// True when all the filters for this very exe are in place.
    public static bool IsClosed()
    {
        // Right after logon the filtering service may still be starting.
        for (int attempt = 0; ; attempt++)
        {
            try
            {
                return WithEngine((engine, app) => Layers.All(layer =>
                {
                    var key = Key(app, layer);
                    if (FwpmFilterGetByKey0(engine, ref key, out var found) != 0) return false;
                    try
                    {
                        var f = Marshal.PtrToStructure<Filter>(found);
                        return f.LayerKey == layer && f.ActionType == Block && (f.Flags & Disabled) == 0;
                    }
                    finally { FwpmFreeMemory0(ref found); }
                }));
            }
            catch (Win32Exception) when (attempt < 20) { Thread.Sleep(500); }
            catch (Win32Exception) { return false; }
        }
    }

    /// No helper program (curl, a browser) that could connect instead. For this process, cannot be undone.
    public static bool ForbidChildProcesses()
    {
        uint on = 1;
        return SetProcessMitigationPolicy(13, ref on, sizeof(uint));  // ProcessChildProcessPolicy, NoChildProcessCreation
    }

    static void Add() => WithEngine((engine, app) =>
    {
        Check(ConvertStringSecurityDescriptorToSecurityDescriptor(Security, 1, out var sd, out _) ? 0 : (uint)Marshal.GetLastWin32Error());
        var blob = Marshal.AllocHGlobal(Marshal.SizeOf<Blob>());
        var condition = Marshal.AllocHGlobal(Marshal.SizeOf<Condition>());
        var name = Marshal.StringToHGlobalUni("Flipix: no network");
        var pinned = GCHandle.Alloc(app, GCHandleType.Pinned);
        try
        {
            Marshal.StructureToPtr(new Blob { Size = (uint)app.Length, Data = pinned.AddrOfPinnedObject() }, blob, false);
            Marshal.StructureToPtr(new Condition { Field = ConditionAppId, Match = 0, Type = 12, Value = (ulong)blob }, condition, false);
            foreach (var layer in Layers)
            {
                var filter = new Filter
                {
                    FilterKey = Key(app, layer), Name = name, Flags = Persistent | ClearActionRight,
                    LayerKey = layer, SubLayerKey = SublayerUniversal, WeightType = 1, Weight = 15,
                    ConditionCount = 1, Conditions = condition, ActionType = Block,
                };
                uint r = FwpmFilterAdd0(engine, ref filter, sd, out _);
                if (r != AlreadyExists) Check(r);
            }
        }
        finally
        {
            pinned.Free();
            Marshal.FreeHGlobal(name);
            Marshal.FreeHGlobal(condition);
            Marshal.FreeHGlobal(blob);
            LocalFree(sd);
        }
        return true;
    });

    static void Remove() => WithEngine((engine, app) =>
    {
        foreach (var layer in Layers)
        {
            var key = Key(app, layer);
            uint r = FwpmFilterDeleteByKey0(engine, ref key);
            if (r != FilterNotFound) Check(r);
        }
        return true;
    });

    static T WithEngine<T>(Func<IntPtr, byte[], T> body)
    {
        Check(FwpmEngineOpen0(null, 10, IntPtr.Zero, IntPtr.Zero, out var engine));  // RPC_C_AUTHN_WINNT
        try
        {
            Check(FwpmGetAppIdFromFileName0(Environment.ProcessPath!, out var appId));
            var blob = Marshal.PtrToStructure<Blob>(appId);
            var app = new byte[blob.Size];
            Marshal.Copy(blob.Data, app, 0, app.Length);
            FwpmFreeMemory0(ref appId);
            return body(engine, app);
        }
        finally { FwpmEngineClose0(engine); }
    }

    /// One filter per exe location and layer: a moved or renumbered copy counts as not blocked yet.
    static Guid Key(byte[] app, Guid layer) => new(SHA256.HashData([.. layer.ToByteArray(), .. app]).AsSpan(0, 16));

    static void Check(uint error)
    {
        if (error != 0) throw new Win32Exception((int)error, $"Windows Filtering Platform: 0x{error:X8}");
    }

    [StructLayout(LayoutKind.Sequential)]
    struct Blob { public uint Size; public IntPtr Data; }

    // FWPM_FILTER_CONDITION0, 64-bit: the value is a nested struct, so its type starts on an 8-byte boundary
    [StructLayout(LayoutKind.Explicit, Size = 40)]
    struct Condition
    {
        [FieldOffset(0)] public Guid Field;
        [FieldOffset(16)] public uint Match;
        [FieldOffset(24)] public uint Type;
        [FieldOffset(32)] public ulong Value;
    }

    // FWPM_FILTER0, 64-bit
    [StructLayout(LayoutKind.Sequential)]
    struct Filter
    {
        public Guid FilterKey;
        public IntPtr Name, Description;
        public uint Flags;
        public IntPtr ProviderKey;
        public Blob ProviderData;
        public Guid LayerKey, SubLayerKey;
        public uint WeightType; public ulong Weight;
        public uint ConditionCount; public IntPtr Conditions;
        public uint ActionType; public Guid ActionKey;
        public ulong Context, Context2;
        public IntPtr Reserved;
        public ulong FilterId;
        public uint EffectiveWeightType; public ulong EffectiveWeight;
    }

    [DllImport("fwpuclnt.dll", CharSet = CharSet.Unicode)]
    static extern uint FwpmEngineOpen0(string? server, uint authn, IntPtr identity, IntPtr session, out IntPtr engine);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmEngineClose0(IntPtr engine);
    [DllImport("fwpuclnt.dll", CharSet = CharSet.Unicode)]
    static extern uint FwpmGetAppIdFromFileName0(string file, out IntPtr appId);
    [DllImport("fwpuclnt.dll")] static extern void FwpmFreeMemory0(ref IntPtr p);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmFilterAdd0(IntPtr engine, ref Filter filter, IntPtr sd, out ulong id);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmFilterGetByKey0(IntPtr engine, ref Guid key, out IntPtr filter);
    [DllImport("fwpuclnt.dll")] static extern uint FwpmFilterDeleteByKey0(IntPtr engine, ref Guid key);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true, EntryPoint = "ConvertStringSecurityDescriptorToSecurityDescriptorW")]
    static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(string sddl, uint revision, out IntPtr sd, out uint size);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetProcessMitigationPolicy(int policy, ref uint value, nint size);
}
