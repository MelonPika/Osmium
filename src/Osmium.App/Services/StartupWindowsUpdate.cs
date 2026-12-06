using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using Osmium.Core.Models;
using Osmium.Core.Network;
using Osmium.Core.Services;
using Osmium.Update;

namespace Osmium.App.Services;

internal enum StartupUpdateResult { Legacy, Checked, HandedOff }

internal static class StartupWindowsUpdate
{
    public static StartupUpdateResult Check(bool launchAtStartup)
    {
        string root = Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory);
        string updater = Path.Combine(root, "updater", "Osmium.Updater.exe");
        if (!File.Exists(updater)) return StartupUpdateResult.Legacy;
        ReleaseIndex.RequirePlainPath(updater);
        if (WindowsUpdateLocation.IsInstalling(root)) return StartupUpdateResult.HandedOff;

        if (File.Exists(Path.Combine(root, ".osmium-update", "journal.json")))
        {
            StartUpdater(updater, "--launch", launchAtStartup);
            return StartupUpdateResult.HandedOff;
        }

        if (!ReleaseIndex.IsConfigured || (!WindowsUpdateLocation.IsProtectedInstall(root) &&
            WindowsUpdateLocation.OwnsSystemService(root))) return StartupUpdateResult.Legacy;
        Uri origin = AccountService.ResolveServiceBaseUri(ReadSignalingServer(root));
        if (origin.Scheme != Uri.UriSchemeHttps) return StartupUpdateResult.Legacy;
        string state = ReleaseIndex.StateDirectory(root);
        string gate = UpdateHandoff.LockPath(state);
        ReleaseIndex.RequirePlainPath(gate);
        if (File.Exists(gate))
        {
            try { using var lease = File.Open(gate, FileMode.Open, FileAccess.Read, FileShare.None); }
            catch (IOException) { return StartupUpdateResult.HandedOff; }
        }

        string arch = RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? "arm64" : "x64";
        using var client = new HttpClient(new HttpClientHandler
        {
            AllowAutoRedirect = false,
            Proxy = LocalProxyPolicy.Instance
        });
        var updates = new UpdateDownloadClient(client);
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        UpdateEnvelope? envelope;
        try { envelope = updates.CheckAsync(origin, arch, AppVersionInfo.Current, deadline.Token).GetAwaiter().GetResult(); }
        catch (NotSupportedException) { return StartupUpdateResult.Legacy; }
        catch (Exception error) when (error is HttpRequestException or IOException or OperationCanceledException or CryptographicException or JsonException or FormatException or InvalidDataException)
        {
            envelope = ReadPending(state, arch, origin);
            if (envelope == null) return StartupUpdateResult.Checked;
        }
        if (envelope == null)
        {
            if (File.Exists(UpdateHandoff.PendingPath(state))) File.Delete(UpdateHandoff.PendingPath(state));
            return StartupUpdateResult.Checked;
        }

        var release = ReleaseIndex.Verify(envelope, arch);
        if (AppVersionInfo.ParseFourPart(AppVersionInfo.Current) is not { } installed ||
            Version.Parse(release.Version) <= installed) return StartupUpdateResult.Checked;
        UpdateHandoff.SaveAsync(state, new PendingUpdate(origin.GetLeftPart(UriPartial.Authority), envelope),
            CancellationToken.None).GetAwaiter().GetResult();
        StartUpdater(updater, "--update", launchAtStartup);
        return StartupUpdateResult.HandedOff;
    }

    private static UpdateEnvelope? ReadPending(string state, string arch, Uri origin)
    {
        try
        {
            var pending = UpdateHandoff.ReadAsync(state, CancellationToken.None).GetAwaiter().GetResult();
            if (pending?.Envelope == null || !string.Equals(pending.Origin, origin.GetLeftPart(UriPartial.Authority),
                StringComparison.OrdinalIgnoreCase)) return null;
            _ = ReleaseIndex.Verify(pending.Envelope, arch);
            return pending.Envelope;
        }
        catch (Exception error) when (error is IOException or CryptographicException or JsonException or FormatException or InvalidDataException) { return null; }
    }

    private static string ReadSignalingServer(string root)
    {
        string data = File.Exists(Path.Combine(root, "portable.dat")) ? Path.Combine(root, "OsmiumData") :
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Osmium");
        string file = Path.Combine(data, "settings.json");
        try
        {
            if (File.Exists(file) && new FileInfo(file).Length <= 4 * 1024 * 1024)
            {
                using var input = File.OpenRead(file);
                using var settings = JsonDocument.Parse(input);
                if (settings.RootElement.TryGetProperty("signalingServerOverride", out var value) &&
                    value.ValueKind == JsonValueKind.String && value.GetString() is { Length: > 0 } url)
                    return url;
            }
        }
        catch (Exception error) when (error is IOException or JsonException or InvalidOperationException) { }
        return OsmiumSettings.FixedSignalingServerUrl;
    }

    private static void StartUpdater(string updater, string action, bool atStartup)
    {
        var info = new ProcessStartInfo(updater) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(updater)! };
        using var current = Process.GetCurrentProcess();
        info.ArgumentList.Add(action);
        info.ArgumentList.Add(current.Id.ToString(CultureInfo.InvariantCulture));
        info.ArgumentList.Add(current.StartTime.ToUniversalTime().Ticks.ToString(CultureInfo.InvariantCulture));
        if (atStartup) info.ArgumentList.Add("--startup");
        using var child = Process.Start(info) ?? throw new IOException();
    }
}
