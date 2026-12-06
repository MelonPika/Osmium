using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading.Channels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Web.WebView2.Core;
using Osmium.Core.Network;
using Osmium.Core.Services;
using Renci.SshNet;
using Windows.ApplicationModel.DataTransfer;

namespace Osmium.App.Views;

internal sealed class ShellAssistanceWindow : Window
{
    private const string Host = "osmium-shell.invalid";
    private const string TerminalAddress = "https://" + Host + "/index.html";
    private readonly string _deviceId;
    private readonly PortMappingClient _mapping;
    private readonly CancellationTokenSource _stop = new();
    private readonly TaskCompletionSource _terminalReady = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private readonly Channel<(byte[]? Data, uint Columns, uint Rows)> _input = Channel.CreateBounded<(byte[]?, uint, uint)>(64);
    private readonly TextBox _username = new() { Header = "SSH用户名", MaxLength = 128 };
    private readonly PasswordBox _secret = new() { Header = "SSH密码 / 私钥口令", MaxLength = 1024 };
    private readonly TextBox _privateKey = new() { Header = "SSH私钥（可选）", MaxLength = 12000, AcceptsReturn = true, Height = 100 };
    private readonly PasswordBox _master = new() { Header = "独立的凭据加密密码", MaxLength = 256 };
    private readonly CheckBox _save = new() { Content = "加密保存到本机" };
    private readonly CheckBox _cloud = new() { Content = "同步到云端", IsEnabled = App.Engine.AccountService.HasLtoken };
    private readonly TextBlock _status = new() { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(16, 6, 16, 9) };
    private readonly WebView2 _web = new() { Visibility = Visibility.Collapsed };
    private readonly ScrollViewer _login;
    private SshClient? _client;
    private ShellStream? _shell;
    private TaskCompletionSource? _rendered;
    private Guid _mappingId;
    private long _sequence;
    private uint _columns = 80, _rows = 24;
    private bool _busy;

    internal ShellAssistanceWindow(PortMappingClient mapping, string deviceId)
    {
        _mapping = mapping;
        _deviceId = ShellCredentialStore.DeviceId(deviceId);
        Title = $"远程 Shell · {_deviceId}";
        AppWindow.Resize(new Windows.Graphics.SizeInt32(880, 680));
        var login = new StackPanel { Spacing = 12, Padding = new Thickness(24), MaxWidth = 560 };
        login.Children.Add(new TextBlock { Text = "远程Shell协助", FontSize = 24 });
        login.Children.Add(new TextBlock { Text = "被控机需启用本机SSH服务（端口22）并同意协助。",
            TextWrapping = TextWrapping.Wrap });
        foreach (var control in new UIElement[] { _username, _secret, _privateKey, _master, _save, _cloud })
            login.Children.Add(control);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        actions.Children.Add(ActionButton("请求并连接", () => ConnectAsync(saved: false)));
        actions.Children.Add(ActionButton("解锁保存的凭据并连接", () => ConnectAsync(saved: true)));
        actions.Children.Add(ActionButton("删除凭据", DeleteAsync));
        login.Children.Add(actions);
        login.Children.Add(new TextBlock { Text = "加密密码至少12个字符，遗忘后只能删除相应存档。",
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
                _status.Text = "请输入至少 12 个字符的加密密码。";
                return;
            }
            if (saved)
            {
                byte[]? envelope;
                if (cloud)
                {
                    var result = await App.Engine.AccountService.GetShellCredentialAsync(_deviceId);
                    if (!result.Ok) { _status.Text = "无法读取云端凭据。"; return; }
                    envelope = result.Data?.Envelope is { } value ? Convert.FromBase64String(value) : null;
                }
                else envelope = ShellCredentialStore.Read(_deviceId);
                if (envelope == null) { _status.Text = "此设备没有保存的凭据。"; return; }
                login = await Task.Run(() => ShellCredentialStore.Decrypt(_deviceId, password, envelope));
            }
            else
            {
                string? key = string.IsNullOrWhiteSpace(_privateKey.Text) ? null : _privateKey.Text;
                login = new ShellCredential(_username.Text.Trim(), _secret.Password, key, "");
                if (login.Username.Length == 0 || (key == null && login.Secret.Length == 0))
                {
                    _status.Text = "请输入SSH用户名和密码或私钥。";
                    return;
                }
            }

            _status.Text = "等待被控端确认…";
            var tunnel = await _mapping.StartShellAsync(_stop.Token);
            if (tunnel.Error != null) { _status.Text = tunnel.Error; return; }
            _mappingId = tunnel.Id;
            _stop.Token.ThrowIfCancellationRequested();
            _status.Text = "正在验证 SSH 登录…";
            var connected = await Task.Run(() => AuthenticateAsync(tunnel.Port, login));
            _client = connected.Client;
            _stop.Token.ThrowIfCancellationRequested();

            await PrepareTerminalAsync();
            var shell = _client.CreateShellStream("xterm-256color", _columns, _rows, 0, 0, 65536);
            _shell = shell;
            _status.Text = $"远程 · {_deviceId}";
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
                        _status.Text = "已保存到本机。云端保存失败，请检查账号状态或 100 条存储上限。";
                }
                catch { _status.Text = "Shell 已连接，凭据保存失败。"; }
            }
        }
        catch (CryptographicException) { _status.Text = "无法解锁凭据。"; StopSession(); }
        catch (Exception) when (_stop.IsCancellationRequested) { StopSession(); }
        catch
        {
            StopSession();
            _login.Visibility = Visibility.Visible;
            _web.Visibility = Visibility.Collapsed;
            _status.Text = "SSH 连接失败。请核对被控机的 SSH 服务、主机密钥和登录信息。";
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
                    XamlRoot = _login.XamlRoot, Title = "确认被控机 SSH 主机密钥",
                    Content = $"请先和被控端核对 SSH 指纹。\n{fingerprint}",
                    PrimaryButtonText = "信任此指纹", CloseButtonText = "取消", DefaultButton = ContentDialogButton.Close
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

    private async Task PrepareTerminalAsync()
    {
        _login.Visibility = Visibility.Collapsed;
        _web.Visibility = Visibility.Visible;
        await _web.EnsureCoreWebView2Async();
        var view = _web.CoreWebView2;
        if (!_terminalReady.Task.IsCompleted)
        {
            view.SetVirtualHostNameToFolderMapping(Host, Path.Combine(AppContext.BaseDirectory, "Assets", "Shell"),
                CoreWebView2HostResourceAccessKind.DenyCors);
            view.Settings.AreDevToolsEnabled = false;
            view.Settings.AreBrowserAcceleratorKeysEnabled = false;
            view.Settings.AreDefaultContextMenusEnabled = false;
            view.NavigationStarting += (_, args) => args.Cancel = args.Uri != TerminalAddress;
            view.FrameNavigationStarting += (_, args) => args.Cancel = true;
            view.NewWindowRequested += (_, args) => args.Handled = true;
            view.PermissionRequested += (_, args) => args.State = CoreWebView2PermissionState.Deny;
            view.WebMessageReceived += Receive;
            view.Navigate(TerminalAddress);
            await _terminalReady.Task.WaitAsync(TimeSpan.FromSeconds(10), _stop.Token);
        }
        _web.Focus(FocusState.Programmatic);
    }

    private async void Receive(CoreWebView2 sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (args.Source != TerminalAddress || _stop.IsCancellationRequested) return;
        try
        {
            string raw = args.WebMessageAsJson;
            if (raw.Length > 400000) return;
            using var json = JsonDocument.Parse(raw);
            var message = json.RootElement;
            switch (message.GetProperty("type").GetString())
            {
                case "ready": _terminalReady.TrySetResult(); break;
                case "rendered":
                    if (message.GetProperty("sequence").GetInt64() == _sequence) _rendered?.TrySetResult();
                    break;
                case "resize":
                    _columns = Math.Clamp(message.GetProperty("cols").GetUInt32(), 2u, 1000u);
                    _rows = Math.Clamp(message.GetProperty("rows").GetUInt32(), 2u, 600u);
                    Enqueue((null, _columns, _rows));
                    break;
                case "input":
                case "binary":
                    string? text = message.GetProperty("text").GetString();
                    if (text is { Length: > 0 and <= 4096 })
                        Enqueue((message.GetProperty("type").GetString() == "binary" ? Convert.FromBase64String(text) :
                            Encoding.UTF8.GetBytes(text), 0, 0));
                    break;
                case "copy":
                    if (message.GetProperty("text").GetString() is { Length: > 0 and <= 131072 } selection)
                    {
                        var data = new DataPackage();
                        data.SetText(selection);
                        Clipboard.SetContent(data);
                    }
                    break;
                case "paste" when _shell != null:
                    string clipboard = await Clipboard.GetContent().GetTextAsync();
                    if (!_stop.IsCancellationRequested && _shell != null)
                        Send(new { type = "paste", text = clipboard.Length <= 131072 ? clipboard : "" });
                    break;
            }
        }
        catch { }
    }

    private void Enqueue((byte[]? Data, uint Columns, uint Rows) input)
    {
        if (_shell != null && !_input.Writer.TryWrite(input)) EndTerminal();
    }

    private void Send(object eventData) => _web.CoreWebView2?.PostWebMessageAsJson(JsonSerializer.Serialize(eventData));

    private async Task ReadOutputAsync(ShellStream shell)
    {
        try
        {
            var buffer = new byte[8192];
            int count;
            while ((count = await shell.ReadAsync(buffer, _stop.Token).ConfigureAwait(false)) > 0)
            {
                var rendered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                string encoded = Convert.ToBase64String(buffer, 0, count);
                if (!DispatcherQueue.TryEnqueue(() =>
                {
                    if (_shell != shell) { rendered.TrySetCanceled(); return; }
                    _rendered = rendered;
                    Send(new { type = "output", text = encoded, sequence = ++_sequence });
                })) break;
                await rendered.Task.WaitAsync(TimeSpan.FromSeconds(15), _stop.Token).ConfigureAwait(false);
            }
        }
        catch { }
        finally { DispatcherQueue.TryEnqueue(EndTerminal); }
    }

    private async Task WriteInputAsync(ShellStream shell)
    {
        try
        {
            await foreach (var input in _input.Reader.ReadAllAsync(_stop.Token).ConfigureAwait(false))
            {
                if (input.Data is { } bytes)
                {
                    await shell.WriteAsync(bytes, _stop.Token).ConfigureAwait(false);
                    await shell.FlushAsync(_stop.Token).ConfigureAwait(false);
                }
                else shell.ChangeWindowSize(input.Columns, input.Rows, 0, 0);
            }
        }
        catch { DispatcherQueue.TryEnqueue(EndTerminal); }
    }

    private void EndTerminal()
    {
        if (_shell == null || _stop.IsCancellationRequested) return;
        _input.Writer.TryComplete();
        StopSession();
        Send(new { type = "stop" });
        _status.Text = "远程 Shell 已断开";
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
            var dialog = new ContentDialog { XamlRoot = _login.XamlRoot, Title = "删除此设备的凭据？",
                Content = cloud ? "将删除此设备在本机和云端的加密存档。" : "将删除此设备在本机的加密存档。",
                PrimaryButtonText = "删除", CloseButtonText = "取消", DefaultButton = ContentDialogButton.Close };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
            ShellCredentialStore.Delete(_deviceId);
            if (cloud && !(await App.Engine.AccountService.DeleteShellCredentialAsync(_deviceId)).Ok)
            {
                _status.Text = "已删除本机存档，云端删除失败。";
                return;
            }
            _status.Text = "凭据已删除。";
        }
        catch { _status.Text = "无法删除凭据。"; }
        finally { _busy = false; }
    }
}
