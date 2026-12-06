using System.ComponentModel;
using System.Runtime.InteropServices;
using Osmium.Update;

namespace Osmium.Updater;

internal sealed class InstalledService : IDisposable
{
    private const string ServiceName = "OsmiumSvc";
    private const uint Stopped = 1;
    private const uint Running = 4;
    private readonly nint _service;
    private bool _restart;

    private InstalledService(nint service) => _service = service;

    internal static bool SessionActive()
    {
        nint desktop = OpenMutex(0x100000, false, @"Global\OsmiumDesktopUiActive");
        if (desktop != 0)
        {
            CloseHandle(desktop);
            return true;
        }
        if (Marshal.GetLastWin32Error() == 5) return true;
        nint handle = OpenEvent(0x100000, false, @"Global\OsmiumServiceHostStreaming");
        if (handle == 0) return Marshal.GetLastWin32Error() == 5;
        try { return WaitForSingleObject(handle, 0) == 0; }
        finally { CloseHandle(handle); }
    }

    internal static async Task WaitForIdleAsync(IProgress<UpdateProgress> progress, CancellationToken token)
    {
        while (SessionActive())
        {
            progress.Report(new(UpdateStage.Waiting, 0, 0));
            await Task.Delay(500, token);
        }
    }

    internal static InstalledService? Open(string root)
    {
        if (!WindowsUpdateLocation.OwnsSystemService(root)) return null;
        if (!UpdateTransaction.IsProtectedInstall(root) || !UpdateTransaction.IsElevated) throw new UnauthorizedAccessException();
        nint manager = OpenSCManager(null, null, 1);
        if (manager == 0) throw new Win32Exception();
        try
        {
            nint service = OpenService(manager, ServiceName, 0x34);
            if (service == 0) throw new Win32Exception();
            return new InstalledService(service);
        }
        finally { CloseServiceHandle(manager); }
    }

    internal async Task StopAsync(IProgress<UpdateProgress> progress, CancellationToken token)
    {
        await WaitForIdleAsync(progress, token);
        if (State() == Stopped) return;
        if (!ControlService(_service, 1, out _)) throw new Win32Exception();
        _restart = true;
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(TimeSpan.FromSeconds(45));
        await WaitForStateAsync(Stopped, deadline.Token);
    }

    internal async Task RestoreAsync()
    {
        if (!_restart) return;
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(45));
        if (State() == Running) return;
        await WaitForStateAsync(Stopped, deadline.Token);
        if (!StartService(_service, 0, 0) && Marshal.GetLastWin32Error() != 1056) throw new Win32Exception();
        await WaitForStateAsync(Running, deadline.Token);
    }

    private uint State() => QueryServiceStatus(_service, out var status) ? status.CurrentState : throw new Win32Exception();

    private async Task WaitForStateAsync(uint state, CancellationToken token)
    {
        while (State() != state) await Task.Delay(200, token);
    }

    public void Dispose() => CloseServiceHandle(_service);

    [StructLayout(LayoutKind.Sequential)]
    private struct ServiceStatus
    {
        public uint Type;
        public uint CurrentState;
        public uint Accepted;
        public uint ExitCode;
        public uint ServiceCode;
        public uint Checkpoint;
        public uint WaitHint;
    }

    [DllImport("advapi32.dll", EntryPoint = "OpenSCManagerW", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern nint OpenSCManager(string? machine, string? database, uint access);

    [DllImport("advapi32.dll", EntryPoint = "OpenServiceW", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern nint OpenService(nint manager, string name, uint access);

    [DllImport("advapi32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool QueryServiceStatus(nint service, out ServiceStatus status);

    [DllImport("advapi32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool ControlService(nint service, uint control, out ServiceStatus status);

    [DllImport("advapi32.dll", EntryPoint = "StartServiceW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool StartService(nint service, uint argc, nint argv);

    [DllImport("advapi32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseServiceHandle(nint service);

    [DllImport("kernel32.dll", EntryPoint = "OpenEventW", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern nint OpenEvent(uint access, [MarshalAs(UnmanagedType.Bool)] bool inherit, string name);

    [DllImport("kernel32.dll", EntryPoint = "OpenMutexW", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern nint OpenMutex(uint access, [MarshalAs(UnmanagedType.Bool)] bool inherit, string name);

    [DllImport("kernel32.dll")]
    private static extern uint WaitForSingleObject(nint handle, uint milliseconds);

    [DllImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseHandle(nint handle);
}
