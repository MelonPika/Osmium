using System.Collections.ObjectModel;
using System.ComponentModel;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Navigation;
using Osmium.App.Services;
using Osmium.Core.Network;
using Windows.ApplicationModel.DataTransfer;

namespace Osmium.App.Views;

public sealed partial class FileTransferPage : Page
{
    private readonly DispatcherQueueTimer _timer;
    private readonly ObservableCollection<FileTransferJobRow> _rows = [];
    private readonly Dictionary<long, FileTransferJobRow> _jobRows = new();
    private CancellationTokenSource? _pageLifetime;
    private RemoteSessionWindow? _session;
    private FileWorkspace? _workspace;
    private FileWorkspaceQueue? _queue;
    private WorkspaceFolder? _remote;
    private string _deviceId = "";
    private string _deviceName = "";
    private string _localPath = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
    private string _remoteRelative = "";
    private int _offset;
    private bool _loadingRemote;
    private bool _attemptedInitial;
    private bool _readingFiles;
    private string? _remoteError;
    private string? _notice;
    private long _lastCompletedId;

    public FileTransferPage()
    {
        InitializeComponent();
        PageTitle.Text = T("文件传输", "File transfer");
        LocalTitle.Text = T("本机", "This computer");
        EnableButton.Content = T("开启本次会话的文件传输", "Enable file transfer for this session");
        UploadSelected.Content = T("上传选中文件", "Upload selected files");
        DownloadSelected.Content = T("下载选中文件", "Download selected files");
        ChooseFiles.Content = T("选择文件", "Choose files");
        QueueTitle.Text = T("传输队列", "Transfer queue");
        ParallelismLabel.Text = T("并发", "Concurrent");
        CancelAll.Content = T("全部取消", "Cancel all");
        ClearFinished.Content = T("清除结束项", "Clear finished");
        EmptyQueue.Text = T("暂无传输任务", "No transfers");
        Label(BackButton, T("返回设备", "Back to device"));
        Label(LocalUp, T("本机上级目录", "Local parent folder"));
        Label(LocalFolder, T("选择本机目录", "Choose local folder"));
        Label(RemoteUp, T("远端上级目录", "Remote parent folder"));
        Label(RemoteRefresh, T("刷新远端目录", "Refresh remote folder"));
        Label(RemoteFolder, T("新建远端文件夹", "New remote folder"));
        Label(PreviousButton, T("上一页", "Previous page"));
        Label(NextButton, T("下一页", "Next page"));
        Label(Parallelism, T("同时传输文件数", "Concurrent files"));
        Parallelism.ItemsSource = Enumerable.Range(1, FileWorkspace.MaxParallelFiles).ToArray();
        Parallelism.SelectedItem = Math.Clamp(App.Engine.SettingsService.Settings.ParallelFileTransfers,
            1, FileWorkspace.MaxParallelFiles);
        FileJobs.ItemsSource = _rows;

        _timer = DispatcherQueue.CreateTimer();
        _timer.Interval = TimeSpan.FromMilliseconds(300);
        _timer.Tick += (_, _) => Refresh();
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        _deviceId = (string)e.Parameter;
        _deviceName = App.Engine.AccountService.FindPeerDevice(_deviceId)?.DeviceName ?? _deviceId;
        RemoteTitle.Text = T($"远端 · {_deviceName}", $"Remote · {_deviceName}");
        _pageLifetime = new CancellationTokenSource();
        if (!Directory.Exists(_localPath)) _localPath = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        ReadLocal(_localPath);
        Refresh();
        _timer.Start();
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        _timer.Stop();
        _pageLifetime?.Cancel();
        _pageLifetime?.Dispose();
        _pageLifetime = null;
    }

    internal static string T(string chinese, string english) =>
        LocalizationService.ActiveLanguage is "zh-CN" or "zh-Hans" ? chinese : english;

    private static void Label(FrameworkElement control, string name)
    {
        AutomationProperties.SetName(control, name);
        ToolTipService.SetToolTip(control, name);
    }

    private void Refresh()
    {
        var session = App.CurrentApp?.GetRemoteWindows().FirstOrDefault(window =>
            window.MappingDeviceId == _deviceId && window.TransferSessionReady);
        var workspace = session?.TransferWorkspace;
        if (!ReferenceEquals(_workspace, workspace))
        {
            _workspace = workspace;
            if (session?.TransferQueue is { } queue)
            {
                _queue = queue;
                _jobRows.Clear();
                _rows.Clear();
                _lastCompletedId = 0;
            }
            _remote = null;
            _remoteRelative = "";
            _offset = 0;
            _attemptedInitial = false;
            _remoteError = null;
            _notice = null;
            PresentRemote();
        }
        _session = session;
        if (CanUseWorkspace && !_attemptedInitial && !_loadingRemote)
        {
            _attemptedInitial = true;
            _ = ReadRemoteAsync("", 0);
        }
        if (!CanUseWorkspace) _attemptedInitial = false;

        RefreshQueue();
        RefreshControls();
    }

    private bool CanUseWorkspace => _workspace != null &&
        _session is { IsDirectTransferRoute: true, WorkspaceFileTransferEnabled: true };

    private bool CanUpload => CanUseWorkspace && !_loadingRemote && _remote?.CanUpload == true;
    private bool CanDownload => CanUseWorkspace && !_loadingRemote && _remote?.CanDownload == true;

    private void RefreshControls()
    {
        if (ConnectionText == null) return;
        string status = _session == null
            ? T("请先进入该设备的远程控制会话。", "Connect to this device to transfer files.")
            : !_session.IsDirectTransferRoute
                ? T("等待 P2P 直连。", "Waiting for a direct P2P connection.")
                : _workspace == null
                    ? T("文件传输需要加密会话。", "File transfer requires an encrypted session.")
                    : !_session.WorkspaceFileTransferEnabled
                        ? T("请开启本次会话的文件传输。", "Enable file transfer for this session.")
                        : _remoteError ?? (_loadingRemote
                            ? T("正在读取远端目录…", "Reading the remote folder…")
                            : T("P2P 直连 · 文件按连接和磁盘速度传输", "P2P connected · Transfers use available link and disk speed"));
        ConnectionText.Text = _notice ?? status;
        EnableButton.Visibility = _workspace != null && _session is
            { WorkspaceFileTransferEnabled: false, IsDirectTransferRoute: true } ? Visibility.Visible : Visibility.Collapsed;
        UploadSelected.IsEnabled = CanUpload && !_readingFiles && LocalFiles.SelectedItems.Count > 0;
        DownloadSelected.IsEnabled = CanDownload && RemoteFiles.SelectedItems.OfType<FileTransferEntryRow>().Any(row => !row.Entry.Directory);
        ChooseFiles.IsEnabled = CanUpload && !_readingFiles;
        RemoteUp.IsEnabled = CanUseWorkspace && !_loadingRemote && _remoteRelative.Length > 0;
        RemoteRefresh.IsEnabled = CanUseWorkspace && !_loadingRemote;
        RemoteFolder.IsEnabled = CanUpload;
        PreviousButton.IsEnabled = CanUseWorkspace && !_loadingRemote && _offset > 0;
        NextButton.IsEnabled = CanUseWorkspace && !_loadingRemote && _remote?.Next != null;
        DropLabel.Text = _readingFiles ? T("正在读取待上传文件…", "Reading files to upload…")
            : _remote == null
                ? T("连接后，拖放文件到这里上传", "Drop files here after connecting")
                : T($"拖入文件或文件夹 · 保存到 {_remote.Path}", $"Drop files or folders · Save to {_remote.Path}");
        ToolTipService.SetToolTip(DropArea, _remote?.Path);
    }

    private void ReadLocal(string path)
    {
        try
        {
            var entries = new DirectoryInfo(path).EnumerateFileSystemInfos()
                .Where(item => FileWorkspace.IsPortableName(item.Name) &&
                    (item.Attributes & (FileAttributes.ReparsePoint | FileAttributes.Device)) == 0)
                .Select(item => new WorkspaceEntry(item.Name, item is DirectoryInfo,
                    item is FileInfo file ? file.Length : 0,
                    new DateTimeOffset(item.LastWriteTimeUtc).ToUnixTimeMilliseconds()))
                .OrderByDescending(item => item.Directory).ThenBy(item => item.Name, StringComparer.CurrentCultureIgnoreCase)
                .Select(item => new FileTransferEntryRow(item)).ToArray();
            _notice = null;
            _localPath = path;
            LocalPath.Text = path;
            ToolTipService.SetToolTip(LocalPath, path);
            LocalUp.IsEnabled = Directory.GetParent(path) != null;
            LocalFiles.ItemsSource = entries;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
        {
            _notice = T("无法读取这个本机目录。", "The local folder could not be read.");
        }
        RefreshControls();
    }

    private async Task ReadRemoteAsync(string relative, int offset)
    {
        if (_workspace is not { } workspace || _loadingRemote ||
            _pageLifetime is not { } lifetime || !CanUseWorkspace) return;
        var token = lifetime.Token;
        _loadingRemote = true;
        _notice = null;
        _remoteError = null;
        RefreshControls();
        try
        {
            var folder = await workspace.ListRemoteAsync(relative, offset, token);
            if (token.IsCancellationRequested || !ReferenceEquals(workspace, _workspace)) return;
            _remote = folder;
            _remoteRelative = relative;
            _offset = offset;
            PresentRemote();
        }
        catch (OperationCanceledException) { }
        catch (FileWorkspaceException ex)
        {
            if (!token.IsCancellationRequested)
            {
                _remoteError = ErrorText(ex.Code);
                if (ex.Code is "denied" or "unsupported")
                {
                    _remote = null;
                    PresentRemote();
                }
            }
        }
        finally
        {
            _loadingRemote = false;
            if (!token.IsCancellationRequested) RefreshControls();
        }
    }

    private void PresentRemote()
    {
        RemotePath.Text = _remote?.Path ?? "—";
        ToolTipService.SetToolTip(RemotePath, _remote?.Path);
        RemoteFiles.ItemsSource = _remote?.Entries.Select(entry => new FileTransferEntryRow(entry)).ToArray();
    }

    private async void Enable_Click(object sender, RoutedEventArgs e)
    {
        _session?.EnableWorkspaceFileTransfer();
        await Task.Delay(300);
        if (_pageLifetime != null) Refresh();
    }

    private void Back_Click(object sender, RoutedEventArgs e) =>
        App.MainWindowInstance?.NavigateToPeerFromFileTransfer(_deviceId);

    private void LocalUp_Click(object sender, RoutedEventArgs e)
    {
        if (Directory.GetParent(_localPath) is { } parent) ReadLocal(parent.FullName);
    }

    private async void LocalFolder_Click(object sender, RoutedEventArgs e)
    {
        if (App.MainWindowInstance is not { } window) return;
        var picker = new Microsoft.Windows.Storage.Pickers.FolderPicker(window.AppWindow.Id);
        try
        {
            var folder = await picker.PickSingleFolderAsync();
            if (folder != null && _pageLifetime != null) ReadLocal(folder.Path);
        }
        catch (Exception)
        {
            _notice = T("无法打开目录选择器。", "Unable to open the folder picker.");
            RefreshControls();
        }
    }

    private void LocalFiles_DoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (LocalFiles.SelectedItem is FileTransferEntryRow { Entry.Directory: true } row)
            ReadLocal(Path.Combine(_localPath, row.Name));
    }

    private async void RemoteFiles_DoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (RemoteFiles.SelectedItem is FileTransferEntryRow { Entry.Directory: true } row)
            await ReadRemoteAsync(WithinRemote(row.Name), 0);
    }

    private async void RemoteUp_Click(object sender, RoutedEventArgs e)
    {
        int slash = _remoteRelative.LastIndexOf('/');
        await ReadRemoteAsync(slash < 0 ? "" : _remoteRelative[..slash], 0);
    }

    private async void RemoteRefresh_Click(object sender, RoutedEventArgs e) =>
        await ReadRemoteAsync(_remoteRelative, _offset);

    private async void Previous_Click(object sender, RoutedEventArgs e) =>
        await ReadRemoteAsync(_remoteRelative, Math.Max(0, _offset - 24));

    private async void Next_Click(object sender, RoutedEventArgs e)
    {
        if (_remote?.Next is { } next) await ReadRemoteAsync(_remoteRelative, next);
    }

    private async void RemoteFolder_Click(object sender, RoutedEventArgs e)
    {
        if (!CanUpload || _workspace is not { } workspace || XamlRoot == null || _pageLifetime == null) return;
        var token = _pageLifetime.Token;
        string parent = _remoteRelative;
        var name = new TextBox { Header = T("文件夹名称", "Folder name"), MaxLength = 255 };
        var dialog = new ContentDialog
        {
            Title = T("新建远端文件夹", "New remote folder"),
            Content = name,
            XamlRoot = XamlRoot,
            PrimaryButtonText = T("新建", "Create"),
            CloseButtonText = T("取消", "Cancel"),
            IsPrimaryButtonEnabled = false
        };
        name.TextChanged += (_, _) => dialog.IsPrimaryButtonEnabled = FileWorkspace.IsPortableName(name.Text.Trim());
        if (await dialog.ShowAsync() != ContentDialogResult.Primary || token.IsCancellationRequested) return;
        try
        {
            await workspace.CreateRemoteFolderAsync(JoinRemote(parent, name.Text.Trim()), token);
            await ReadRemoteAsync(parent, 0);
        }
        catch (OperationCanceledException) { }
        catch (FileWorkspaceException ex) { _notice = ErrorText(ex.Code); RefreshControls(); }
    }

    private void Selection_Changed(object sender, SelectionChangedEventArgs e) => RefreshControls();

    private async void UploadSelected_Click(object sender, RoutedEventArgs e) =>
        await EnqueueUploadsAsync(LocalFiles.SelectedItems.OfType<FileTransferEntryRow>()
            .Select(row => Path.Combine(_localPath, row.Name)).ToArray());

    private void DownloadSelected_Click(object sender, RoutedEventArgs e)
    {
        if (!CanDownload || _queue == null || _remote == null) return;
        var files = RemoteFiles.SelectedItems.OfType<FileTransferEntryRow>().Where(row => !row.Entry.Directory)
            .Select(row => (row.Name, WithinRemote(row.Name), _localPath, Path.Combine(_localPath, row.Name),
                row.Entry.Size)).ToArray();
        _queue.Enqueue(false, files);
        RefreshQueue();
    }

    private void Remote_DragOver(object sender, DragEventArgs e)
    {
        bool allowed = CanUpload && !_readingFiles && e.DataView.Contains(StandardDataFormats.StorageItems);
        e.AcceptedOperation = allowed ? DataPackageOperation.Copy : DataPackageOperation.None;
        if (allowed && _remote != null)
            e.DragUIOverride.Caption = T($"上传到 {_remote.Path}", $"Upload to {_remote.Path}");
        e.Handled = true;
    }

    private async void Remote_Drop(object sender, DragEventArgs e)
    {
        if (!CanUpload || !e.DataView.Contains(StandardDataFormats.StorageItems)) return;
        e.Handled = true;
        var deferral = e.GetDeferral();
        string relative = _remoteRelative;
        string? path = _remote?.Path;
        try
        {
            var items = await e.DataView.GetStorageItemsAsync();
            await EnqueueUploadsAsync(items.Select(item => item.Path).ToArray(), relative, path);
        }
        catch (Exception)
        {
            _notice = T("无法读取拖入的文件。", "Unable to read the dropped files.");
            RefreshControls();
        }
        finally { deferral.Complete(); }
    }

    private async void ChooseFiles_Click(object sender, RoutedEventArgs e)
    {
        if (!CanUpload || App.MainWindowInstance is not { } window) return;
        string relative = _remoteRelative;
        string? path = _remote?.Path;
        try
        {
            var picker = new Microsoft.Windows.Storage.Pickers.FileOpenPicker(window.AppWindow.Id);
            picker.FileTypeFilter.Add("*");
            var files = await picker.PickMultipleFilesAsync();
            if (files != null) await EnqueueUploadsAsync(files.Select(file => file.Path).ToArray(), relative, path);
        }
        catch (Exception)
        {
            _notice = T("无法打开文件选择器。", "Unable to open the file picker.");
            RefreshControls();
        }
    }

    private async Task EnqueueUploadsAsync(string[] paths, string? relative = null, string? absolute = null)
    {
        if (!CanUpload || _readingFiles || paths.Length == 0 || _queue is not { } queue || _pageLifetime == null) return;
        var token = _pageLifetime.Token;
        relative ??= _remoteRelative;
        absolute ??= _remote!.Path;
        _readingFiles = true;
        _notice = null;
        RefreshControls();
        try
        {
            var files = await Task.Run(() => CollectFiles(paths, relative, absolute, token), token);
            if (token.IsCancellationRequested || !ReferenceEquals(queue, _queue)) return;
            if (files.Count == 0)
                _notice = T("所选内容里没有可上传的文件。", "No transferable files were selected.");
            else
                queue.Enqueue(true, files);
            RefreshQueue();
        }
        catch (OperationCanceledException) { }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
        {
            _notice = T("无法读取所选文件或目录。", "Unable to read the selected files or folders.");
        }
        finally
        {
            _readingFiles = false;
            if (!token.IsCancellationRequested) RefreshControls();
        }
    }

    private static List<(string Name, string Source, string Target, string DisplayTarget, long Size)> CollectFiles(
        string[] paths, string relative, string absolute, CancellationToken token)
    {
        var result = new List<(string, string, string, string, long)>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var pending = new Stack<(string Source, string Parent)>();
        foreach (var path in paths.Reverse())
            if (!string.IsNullOrWhiteSpace(path)) pending.Push((path, relative));

        char separator = absolute.Contains('\\') ? '\\' : '/';
        while (pending.TryPop(out var item))
        {
            token.ThrowIfCancellationRequested();
            var source = Path.GetFullPath(item.Source);
            var name = Path.GetFileName(source.TrimEnd(Path.DirectorySeparatorChar));
            if (!FileWorkspace.IsPortableName(name) || !seen.Add(source)) continue;
            var attributes = File.GetAttributes(source);
            if ((attributes & (FileAttributes.ReparsePoint | FileAttributes.Device)) != 0) continue;
            string target = JoinRemote(item.Parent, name);
            if ((attributes & FileAttributes.Directory) != 0)
            {
                foreach (var child in Directory.EnumerateFileSystemEntries(source))
                    pending.Push((child, target));
                continue;
            }
            string suffix = relative.Length == 0 ? target : target[(relative.Length + 1)..];
            string displayPath = absolute.TrimEnd('/', '\\') + separator + suffix.Replace('/', separator);
            result.Add((name, source, target, displayPath, new FileInfo(source).Length));
        }
        return result;
    }

    private string WithinRemote(string name) => JoinRemote(_remoteRelative, name);
    private static string JoinRemote(string directory, string name) => directory.Length == 0 ? name : $"{directory}/{name}";

    private void Parallelism_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (Parallelism.SelectedItem is not int value) return;
        _queue?.SetParallelism(value);
        var settings = App.Engine.SettingsService.Settings;
        if (settings.ParallelFileTransfers == value) return;
        settings.ParallelFileTransfers = value;
        App.Engine.SettingsService.SaveSettings();
    }

    private void CancelAll_Click(object sender, RoutedEventArgs e) { _queue?.Cancel(); RefreshQueue(); }
    private void ClearFinished_Click(object sender, RoutedEventArgs e) { _queue?.ClearFinished(); RefreshQueue(); }

    private void CancelJob_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: long id }) _queue?.Cancel(id);
        RefreshQueue();
    }

    private void RefreshQueue()
    {
        var items = _queue?.Snapshot() ?? [];
        var ids = items.Select(job => job.Id).ToHashSet();
        foreach (var expired in _jobRows.Keys.Where(id => !ids.Contains(id)).ToArray())
        {
            _rows.Remove(_jobRows[expired]);
            _jobRows.Remove(expired);
        }
        foreach (var job in items)
        {
            if (_jobRows.TryGetValue(job.Id, out var row))
                row.Update(job);
            else
            {
                _jobRows[job.Id] = row = new FileTransferJobRow(job);
                _rows.Add(row);
            }
        }

        var batch = items.Length == 0 ? [] : items.Where(job => job.Batch == items[^1].Batch).ToArray();
        int done = batch.Count(job => job.State == FileJobState.Completed);
        int failed = batch.Count(job => job.State == FileJobState.Failed);
        int cancelled = batch.Count(job => job.State == FileJobState.Cancelled);
        bool active = batch.Any(job => job.Active);
        long total = batch.Sum(job => job.Size);
        long sent = batch.Sum(job => job.Bytes);
        double percentage = Percentage(sent, total, batch.Length > 0 && done == batch.Length);
        string counts = T($"已完成 {done}/{batch.Length} 个", $"{done}/{batch.Length} completed");
        if (failed > 0) counts += T($" · {failed} 个失败", $" · {failed} failed");
        if (cancelled > 0) counts += T($" · {cancelled} 个已取消", $" · {cancelled} cancelled");
        long remaining = batch.Where(job => job.Active).Sum(job => Math.Max(0, job.Size - job.Bytes));
        TotalProgress.Value = percentage;
        TotalStats.Text = $"{T("本批总进度", "Batch progress")} {percentage:0.00}%  ·  {counts}  ·  {SpeedAndTime(batch.Sum(job => job.Speed), remaining)}";
        EmptyQueue.Visibility = items.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        CancelAll.IsEnabled = active;
        ClearFinished.IsEnabled = !active && items.Any(job => !job.Active);

        if (!active && !_loadingRemote && CanUseWorkspace && _pageLifetime != null)
        {
            long last = items.Where(job => job.State == FileJobState.Completed).Select(job => job.Id).DefaultIfEmpty().Max();
            if (last <= _lastCompletedId) return;
            _lastCompletedId = last;
            ReadLocal(_localPath);
            _ = ReadRemoteAsync(_remoteRelative, _offset);
        }
    }

    internal static double Percentage(long bytes, long total, bool complete) =>
        complete ? 100 : total <= 0 ? 0 : Math.Clamp(100.0 * bytes / total, 0, 99.99);

    internal static string SpeedAndTime(double speed, long remaining)
    {
        var eta = remaining > 0 && speed >= 1
            ? TimeSpan.FromSeconds(Math.Min(remaining / speed, TimeSpan.FromDays(365).TotalSeconds)) : (TimeSpan?)null;
        string time = eta is not { } duration ? "—"
            : duration.TotalDays >= 1 ? T($"{Math.Ceiling(duration.TotalDays)} 天", $"{Math.Ceiling(duration.TotalDays)} days")
            : duration.TotalHours >= 1 ? duration.ToString(@"hh\:mm\:ss")
            : duration.ToString(@"mm\:ss");
        return $"{speed / 1_000_000:0.00} MB/s  ·  {T("剩余约", "ETA")} {time}";
    }

    internal static string DisplaySize(long size) => size >= 1_000_000_000 ? $"{size / 1e9:0.00} GB"
        : size >= 1_000_000 ? $"{size / 1e6:0.00} MB"
        : size >= 1000 ? $"{size / 1000.0:0.00} KB" : $"{size} B";

    internal static string Status(FileJobSnapshot job) => job.State switch
    {
        FileJobState.Queued => T("排队中", "Queued"),
        FileJobState.Transferring when job.Bytes == job.Size => T("等待保存确认", "Waiting for save confirmation"),
        FileJobState.Transferring => T("传输中", "Transferring"),
        FileJobState.Completed => T("已保存", "Saved"),
        FileJobState.Cancelled => T("已取消", "Cancelled"),
        _ => ErrorText(job.Error)
    };

    private static string ErrorText(string? code) => code switch
    {
        "direct" => T("P2P 直连已断开。", "The direct P2P link disconnected."),
        "unsupported" => T("请将远端 Osmium 更新到支持此页面的版本。", "Update Osmium on the remote device to use this page."),
        "denied" => T("远端文件传输权限或方向受限。", "The file transfer permission or direction is restricted."),
        "target" => T("无法访问目标路径。", "Unable to access the destination path."),
        "source" or "changed" => T("源文件已变更或不可读。", "The source file changed or could not be read."),
        "size" => T("文件超过当前传输大小上限。", "The file exceeds the current size limit."),
        "busy" => T("远端文件队列已满。", "The remote transfer queue is full."),
        "timeout" => T("等待远端应答超时。", "The remote device did not respond in time."),
        _ => T("传输中断或文件未能保存。", "The transfer stopped or the file could not be saved.")
    };
}

public sealed record FileTransferEntryRow(WorkspaceEntry Entry)
{
    public string Glyph => Entry.Directory ? "\uE8B7" : "\uE8A5";
    public string Name => Entry.Name;
    public string Size => Entry.Directory ? "—" : FileTransferPage.DisplaySize(Entry.Size);
    public string Modified => DateTimeOffset.FromUnixTimeMilliseconds(Entry.Modified).ToLocalTime().ToString("g");
}

public sealed class FileTransferJobRow : INotifyPropertyChanged
{
    public long Id => Current.Id;
    private FileJobSnapshot Current { get; set; }

    internal FileTransferJobRow(FileJobSnapshot job) => Current = job;
    public string Title => (Current.Upload ? "↑ " : "↓ ") + Current.Name;
    public string Paths => $"{Current.Source}  →  {Current.Destination}";
    public double Percent => FileTransferPage.Percentage(Current.Bytes, Current.Size, Current.State == FileJobState.Completed);
    public string CancelLabel => FileTransferPage.T("取消", "Cancel");
    public Visibility CancelVisibility => Current.Active ? Visibility.Visible : Visibility.Collapsed;
    public string Metrics => $"{FileTransferPage.Status(Current)}  ·  {Percent:0.00}%  ·  " +
        $"{FileTransferPage.DisplaySize(Current.Bytes)} / {FileTransferPage.DisplaySize(Current.Size)}  ·  {FileTransferPage.SpeedAndTime(Current.Speed, Current.Size - Current.Bytes)}";

    public event PropertyChangedEventHandler? PropertyChanged;

    internal void Update(FileJobSnapshot next)
    {
        if (next == Current) return;
        Current = next;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Paths)));
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Percent)));
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Metrics)));
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(CancelVisibility)));
    }
}
