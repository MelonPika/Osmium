using System.Security.Cryptography;
using System.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Osmium.App.Services;
using Osmium.Core.Network;
using Osmium.Core.Services;
using Renci.SshNet;

namespace Osmium.App.Views;

internal sealed partial class ShellAssistanceWindow : Window
{
    private readonly string _deviceId;
    private readonly PortMappingClient _mapping;
    private readonly CancellationTokenSource _stop = new();
    private readonly TextBox _username = new() { Header = LocalizationService.GetString("Shell_Username"), MaxLength = 128 };
    private readonly PasswordBox _secret = new() { Header = LocalizationService.GetString("Shell_Secret"), MaxLength = 1024 };
    private readonly TextBox _privateKey = new() { Header = LocalizationService.GetString("Shell_PrivateKey"), MaxLength = 12000, AcceptsReturn = true, Height = 100 };
    private readonly PasswordBox _master = new() { Header = LocalizationService.GetString("Shell_MasterPassword"), MaxLength = 256 };
    private readonly CheckBox _save = new() { Content = LocalizationService.GetString("Shell_SaveLocally") };
    private readonly CheckBox _cloud = new() { Content = LocalizationService.GetString("Shell_SyncToCloud"), IsEnabled = App.Engine.AccountService.HasLtoken };
    private readonly TextBlock _status = new() { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(16, 6, 16, 9) };
    private readonly ScrollViewer _login;
    private SshClient? _client;
    private Guid _mappingId;
    private bool _busy;

    internal ShellAssistanceWindow(PortMappingClient mapping, string deviceId)
    {
        _mapping = mapping;
        _deviceId = ShellCredentialStore.DeviceId(deviceId);
        Title = LocalizationService.Format("Shell_WindowTitleFmt", _deviceId);
        AppWindow.Resize(new Windows.Graphics.SizeInt32(880, 680));
        var login = new StackPanel { Spacing = 12, Padding = new Thickness(24), MaxWidth = 560 };
        login.Children.Add(new TextBlock { Text = LocalizationService.GetString("Shell_Heading"), FontSize = 24 });
        login.Children.Add(new TextBlock { Text = LocalizationService.GetString("Shell_HostRequirement"),
            TextWrapping = TextWrapping.Wrap });
        foreach (var control in new UIElement[] { _username, _secret, _privateKey, _master, _save, _cloud })
            login.Children.Add(control);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        actions.Children.Add(ActionButton(LocalizationService.GetString("Shell_RequestAndConnect"), () => ConnectAsync(saved: false)));
        actions.Children.Add(ActionButton(LocalizationService.GetString("Shell_UnlockAndConnect"), () => ConnectAsync(saved: true)));
        actions.Children.Add(ActionButton(LocalizationService.GetString("Shell_DeleteCredential"), DeleteAsync));
        login.Children.Add(actions);
        login.Children.Add(new TextBlock { Text = LocalizationService.GetString("Shell_MasterPasswordHint"),
            TextWrapping = TextWrapping.Wrap });
        _login = new ScrollViewer { Content = login, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.Children.Add(_login);
        grid.Children.Add(_web);
        Grid.SetRow(_status, 1);
        grid.Children.Add(_status);
        Content = grid;
        Closed += (_, _) =>
        {
            _stop.Cancel();
            StopSession();
            _web.Close();
        };
    }

    private static Button ActionButton(string text, Func<Task> action)
    {
        var button = new Button { Content = text };
        button.Click += async (_, _) => await action();
        return button;
    }

    private async Task ConnectAsync(bool saved)
    {
        if (_busy || _stop.IsCancellationRequested) return;
        _busy = true;
        string password = _master.Password;
        bool cloud = _cloud.IsChecked == true;
        bool store = !saved && (_save.IsChecked == true || cloud);
        ShellCredential? login;
        try
        {
            if ((saved || store) && password.Length < 12)
            {
                _status.Text = LocalizationService.GetString("Shell_MasterPasswordTooShort");
                return;
            }
            if (saved)
            {
                byte[]? envelope;
                if (cloud)
                {
                    var result = await App.Engine.AccountService.GetShellCredentialAsync(_deviceId);
                    if (!result.Ok) { _status.Text = LocalizationService.GetString("Shell_CloudReadFailed"); return; }
                    envelope = result.Data?.Envelope is { } value ? Convert.FromBase64String(value) : null;
                }
                else envelope = ShellCredentialStore.Read(_deviceId);
                if (envelope == null) { _status.Text = LocalizationService.GetString("Shell_NoDeviceCredentials"); return; }
                login = await Task.Run(() => ShellCredentialStore.Decrypt(_deviceId, password, envelope));
            }
            else
            {
                string? key = string.IsNullOrWhiteSpace(_privateKey.Text) ? null : _privateKey.Text;
                login = new ShellCredential(_username.Text.Trim(), _secret.Password, key, "");
                if (login.Username.Length == 0 || (key == null && login.Secret.Length == 0))
                {
                    _status.Text = LocalizationService.GetString("Shell_LoginRequired");
                    return;
                }
            }

            _status.Text = LocalizationService.GetString("Shell_WaitingForApproval");
            var tunnel = await _mapping.StartShellAsync(_stop.Token);
            if (tunnel.Error != PortMappingError.None)
            {
                _status.Text = PortMappingMessages.GetError(tunnel.Error);
                return;
            }
            _mappingId = tunnel.Id;
            _stop.Token.ThrowIfCancellationRequested();
            _status.Text = LocalizationService.GetString("Shell_Authenticating");
            var connected = await Task.Run(() => AuthenticateAsync(tunnel.Port, login));
            _client = connected.Client;
            _stop.Token.ThrowIfCancellationRequested();

            await PrepareTerminalAsync();
            var shell = _client.CreateShellStream("xterm-256color", _columns, _rows, 0, 0, 65536);
            _shell = shell;
            _status.Text = LocalizationService.Format("Shell_ConnectedFmt", _deviceId);
            _username.Text = "";
            _secret.Password = "";
            _privateKey.Text = "";
            _master.Password = "";
            _ = Task.Run(() => ReadOutputAsync(shell));
            _ = Task.Run(() => WriteInputAsync(shell));

            if (store)
            {
                try
                {
                    byte[] encrypted = await Task.Run(() => ShellCredentialStore.Encrypt(_deviceId, password,
                        login with { HostKey = connected.Fingerprint }));
                    ShellCredentialStore.Write(_deviceId, encrypted);
                    if (cloud && !(await App.Engine.AccountService.SaveShellCredentialAsync(_deviceId, encrypted)).Ok)
                        _status.Text = LocalizationService.GetString("Shell_CloudSaveFailed");
                }
                catch { _status.Text = LocalizationService.GetString("Shell_CredentialSaveFailed"); }
            }
        }
        catch (CryptographicException) { _status.Text = LocalizationService.GetString("Shell_UnlockFailed"); StopSession(); }
        catch (Exception) when (_stop.IsCancellationRequested) { StopSession(); }
        catch
        {
            StopSession();
            _login.Visibility = Visibility.Visible;
            _web.Visibility = Visibility.Collapsed;
            _status.Text = LocalizationService.GetString("Shell_ConnectionFailed");
        }
        finally { _busy = _shell != null; }
    }

    private async Task<(SshClient Client, string Fingerprint)> AuthenticateAsync(int port, ShellCredential login)
    {
        PrivateKeyFile? privateKey = null;
        SshClient? ssh = null;
        try
        {
            AuthenticationMethod method;
            if (login.PrivateKey is { } key)
            {
                byte[] keyBytes = Encoding.UTF8.GetBytes(key);
                try
                {
                    using var keyStream = new MemoryStream(keyBytes);
                    privateKey = new PrivateKeyFile(keyStream, login.Secret.Length == 0 ? null : login.Secret);
                }
                finally { CryptographicOperations.ZeroMemory(keyBytes); }
                method = new PrivateKeyAuthenticationMethod(login.Username, privateKey);
            }
            else method = new PasswordAuthenticationMethod(login.Username, login.Secret);
            var info = new ConnectionInfo("127.0.0.1", port, login.Username, method) { Timeout = TimeSpan.FromSeconds(50) };
            ssh = new SshClient(info) { KeepAliveInterval = TimeSpan.FromSeconds(8) };
            string fingerprint = login.HostKey;
            ssh.HostKeyReceived += (_, keyEvent) =>
            {
                var received = "SHA256:" + Convert.ToBase64String(SHA256.HashData(keyEvent.HostKey)).TrimEnd('=');
                keyEvent.CanTrust = fingerprint.Length > 0 ? fingerprint == received :
                    ConfirmHostKeyAsync(received).GetAwaiter().GetResult();
                if (keyEvent.CanTrust) fingerprint = received;
            };
            await ssh.ConnectAsync(_stop.Token).ConfigureAwait(false);
            if (fingerprint.Length == 0) throw new CryptographicException();
            return (ssh, fingerprint);
        }
        catch { ssh?.Dispose(); throw; }
        finally { privateKey?.Dispose(); }
    }

    private async Task<bool> ConfirmHostKeyAsync(string fingerprint)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(_stop.Token);
        timeout.CancelAfter(TimeSpan.FromSeconds(45));
        var answer = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        CancellationToken token = timeout.Token;
        if (!DispatcherQueue.TryEnqueue(async () =>
        {
            if (token.IsCancellationRequested) { answer.TrySetResult(false); return; }
            try
            {
                var dialog = new ContentDialog
                {
                    XamlRoot = _login.XamlRoot, Title = LocalizationService.GetString("Shell_ConfirmHostKey"),
                    Content = LocalizationService.Format("Shell_VerifyFingerprintFmt", fingerprint),
                    PrimaryButtonText = LocalizationService.GetString("Shell_TrustFingerprint"), CloseButtonText = LocalizationService.GetString("Dialog_Cancel"), DefaultButton = ContentDialogButton.Close
                };
                using var hide = token.Register(() => DispatcherQueue.TryEnqueue(dialog.Hide));
                if (token.IsCancellationRequested) { answer.TrySetResult(false); return; }
                answer.TrySetResult(await dialog.ShowAsync() == ContentDialogResult.Primary && !token.IsCancellationRequested);
            }
            catch { answer.TrySetResult(false); }
        })) return false;
        try { return await answer.Task.WaitAsync(token).ConfigureAwait(false); }
        catch (OperationCanceledException) { return false; }
    }

    private void StopSession()
    {
        if (_mappingId != Guid.Empty) _mapping.Stop(_mappingId);
        _mappingId = Guid.Empty;
        var shell = Interlocked.Exchange(ref _shell, null);
        var client = Interlocked.Exchange(ref _client, null);
        _rendered?.TrySetCanceled();
        if (shell != null || client != null) _ = Task.Run(() => { shell?.Dispose(); client?.Dispose(); });
    }

    private async Task DeleteAsync()
    {
        if (_busy || _stop.IsCancellationRequested) return;
        _busy = true;
        try
        {
            bool cloud = _cloud.IsChecked == true;
            var dialog = new ContentDialog { XamlRoot = _login.XamlRoot, Title = LocalizationService.GetString("Shell_DeleteDeviceCredentials"),
                Content = cloud ? LocalizationService.GetString("Shell_DeleteLocalAndCloud") : LocalizationService.GetString("Shell_DeleteLocalOnly"),
                PrimaryButtonText = LocalizationService.GetString("PortMapping_Delete"), CloseButtonText = LocalizationService.GetString("Dialog_Cancel"), DefaultButton = ContentDialogButton.Close };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
            ShellCredentialStore.Delete(_deviceId);
            if (cloud && !(await App.Engine.AccountService.DeleteShellCredentialAsync(_deviceId)).Ok)
            {
                _status.Text = LocalizationService.GetString("Shell_CloudDeleteFailed");
                return;
            }
            _status.Text = LocalizationService.GetString("Shell_CredentialsDeleted");
        }
        catch { _status.Text = LocalizationService.GetString("Shell_DeleteFailed"); }
        finally { _busy = false; }
    }
}
