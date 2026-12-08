using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Osmium.App.Helpers;
using Osmium.App.Services;
using Osmium.Core.Models;

namespace Osmium.App.Views;

public sealed partial class RemoteSessionWindow
{
    private TextBlock? _connectionHeading;
    private TextBlock? _connectionStage;
    private TextBlock? _connectionTimeRemaining;
    private DispatcherQueueTimer? _connectionCountdown;
    private long? _connectionDeadlineMs;
    private long? _countdownVisibleAtMs;
    private ProgressRing? _connectionProgress;
    private Button? _connectionCloseButton;
    private bool _connectionFailed;
    private bool _sessionUiStarted;

    internal bool HasAttachedSession => _launchArgs != null;
    internal bool IsClosed => _isClosed;

    internal RemoteSessionWindow(string targetName, string? heading, string? initialStage) : this()
    {
        string device = string.IsNullOrWhiteSpace(targetName)
            ? LocalizationService.GetString("Session_DefaultHostTitle")
            : targetName;
        Title = LocalizationService.Format("Session_WindowTitleFmt", device);

        _connectionHeading = new TextBlock
        {
            Text = heading ?? LocalizationService.GetString("Assist_ConnectingTitle"),
            FontSize = 20,
            FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            TextWrapping = TextWrapping.Wrap
        };
        var deviceText = new TextBlock
        {
            Text = LocalizationService.Format("Assist_TargetLabel", device),
            Opacity = 0.72,
            TextWrapping = TextWrapping.Wrap
        };
        _connectionProgress = new ProgressRing
        {
            IsActive = true,
            Width = 22,
            Height = 22,
            VerticalAlignment = VerticalAlignment.Top
        };
        _connectionStage = new TextBlock
        {
            Text = initialStage ?? LocalizationService.GetString("Assist_Connecting"),
            TextWrapping = TextWrapping.Wrap
        };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetLiveSetting(
            _connectionStage, Microsoft.UI.Xaml.Automation.Peers.AutomationLiveSetting.Polite);
        var statusRow = new Grid { ColumnSpacing = 12 };
        statusRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        statusRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        _connectionTimeRemaining = new TextBlock { Opacity = 0.72, Visibility = Visibility.Collapsed };
        var status = new StackPanel { Spacing = 4 };
        status.Children.Add(_connectionStage);
        status.Children.Add(_connectionTimeRemaining);
        Grid.SetColumn(status, 1);
        statusRow.Children.Add(_connectionProgress);
        statusRow.Children.Add(status);

        var body = new StackPanel { Spacing = 12 };
        body.Children.Add(_connectionHeading);
        body.Children.Add(deviceText);
        body.Children.Add(statusRow);

        _connectionCloseButton = new Button
        {
            Content = LocalizationService.GetString("Assist_CancelBtn"),
            HorizontalAlignment = HorizontalAlignment.Right,
            MinWidth = 92
        };
        _connectionCloseButton.Click += (_, _) => Close();
        Grid.SetRow(_connectionCloseButton, 1);

        var layout = new Grid { Margin = new Thickness(24), RowSpacing = 16 };
        layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        layout.Children.Add(new ScrollViewer
        {
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Content = body
        });
        layout.Children.Add(_connectionCloseButton);

        var root = new Grid
        {
            RequestedTheme = App.Engine.SettingsService.Settings.UiTheme switch
            {
                AppThemePreference.Light => ElementTheme.Light,
                AppThemePreference.Dark => ElementTheme.Dark,
                _ => ElementTheme.Default
            }
        };
        root.Children.Add(layout);
        try
        {
            SystemBackdrop = new MicaBackdrop();
        }
        catch
        {
            root.Background = (Brush)Application.Current.Resources["ApplicationPageBackgroundThemeBrush"];
        }
        Content = root;

        SetSessionWindowIcon(AppWindow);
        WindowManagerHelper.ResizeWithDpi(AppWindow, this, 480, 300);
        WindowManagerHelper.CenterWindowOnScreen(AppWindow, 480, 300);
    }

    internal void ReportConnectionStage(string stage, long? deadlineMs)
    {
        long reportedAt = Environment.TickCount64;
        void Apply()
        {
            if (_isClosed || _connectionFailed || _connectionStage is not { } status) return;
            status.Text = stage;
            _connectionDeadlineMs = deadlineMs;
            if (deadlineMs != null)
            {
                _countdownVisibleAtMs ??= reportedAt + 5000;
                if (_connectionCountdown == null)
                {
                    _connectionCountdown = DispatcherQueue.CreateTimer();
                    _connectionCountdown.Interval = TimeSpan.FromMilliseconds(250);
                    _connectionCountdown.Tick += (_, _) => UpdateConnectionCountdown();
                }
            }

            UpdateConnectionCountdown();
            if (deadlineMs > Environment.TickCount64 && _connectionCountdown is { IsRunning: false } timer)
                timer.Start();
        }

        if (DispatcherQueue.HasThreadAccess) Apply();
        else DispatcherQueue.TryEnqueue(Apply);
    }

    private void UpdateConnectionCountdown()
    {
        if (_connectionTimeRemaining is not { } text) return;
        if (_connectionDeadlineMs is not long deadline)
        {
            _connectionCountdown?.Stop();
            text.Visibility = Visibility.Collapsed;
            return;
        }

        long now = Environment.TickCount64;
        bool expired = now >= deadline;
        if (expired) _connectionCountdown?.Stop();
        text.Visibility = !expired && now >= _countdownVisibleAtMs
            ? Visibility.Visible : Visibility.Collapsed;
        if (text.Visibility == Visibility.Visible)
            text.Text = LocalizationService.Format("Conn_StageCountdownFmt", (deadline - now + 999) / 1000);
    }

    internal void ShowConnectionFailure(string message)
    {
        if (_isClosed || _connectionStage == null || _connectionHeading == null ||
            _connectionProgress == null || _connectionCloseButton == null) return;

        _connectionFailed = true;
        _connectionDeadlineMs = null;
        _countdownVisibleAtMs = null;
        UpdateConnectionCountdown();
        _connectionHeading.Text = LocalizationService.GetString("Assist_ErrorTitle");
        _connectionStage.Text = message;
        _connectionStage.IsTextSelectionEnabled = true;
        _connectionProgress.IsActive = false;
        _connectionProgress.Visibility = Visibility.Collapsed;
        _connectionCloseButton.Content = LocalizationService.GetString("Assist_OkBtn");
    }

    private void ClearConnectionProgress()
    {
        _connectionDeadlineMs = null;
        _countdownVisibleAtMs = null;
        _connectionCountdown?.Stop();
        _connectionCountdown = null;
        _connectionTimeRemaining = null;
        if (_connectionProgress != null) _connectionProgress.IsActive = false;
        _connectionProgress = null;
        _connectionHeading = null;
        _connectionStage = null;
        _connectionCloseButton = null;
    }

    private static void SetSessionWindowIcon(AppWindow appWindow)
    {
        string icon = Path.Combine(AppContext.BaseDirectory, "Assets", "osmium.ico");
        if (File.Exists(icon)) appWindow.SetIcon(icon);
    }
}
