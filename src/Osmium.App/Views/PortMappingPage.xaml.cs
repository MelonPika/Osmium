using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Osmium.App.Services;
using Osmium.Core.Network;

namespace Osmium.App.Views;

public sealed partial class PortMappingPage : Page
{
    private sealed record Device(string Id, string Name);
    private sealed record Row(PortMappingRule Rule, ToggleSwitch Toggle, TextBlock Status);
    private readonly DispatcherQueueTimer _timer;
    private readonly List<Row> _rows = [];
    private Device[] _devices = [];
    private string? _selectedDevice;
    private bool _updating;
    private RemoteSessionWindow? _session;

    public PortMappingPage()
    {
        InitializeComponent();
        PageTitle.Text = LocalizationService.GetString("Nav_PortMapping");
        ConnectButton.Content = LocalizationService.GetString("PortMapping_ConnectDevice");
        AddRuleButton.Content = LocalizationService.GetString("PortMapping_AddRule");

        _timer = DispatcherQueue.CreateTimer();
        _timer.Interval = TimeSpan.FromMilliseconds(400);
        _timer.Tick += (_, _) => Refresh();
        Loaded += (_, _) => { Refresh(); _timer.Start(); };
        Unloaded += (_, _) => _timer.Stop();
    }

    private static List<PortMappingRule> Rules => App.Engine.SettingsService.Settings.PortMappingRules;

    private void Refresh()
    {
        var sessions = App.CurrentApp?.GetRemoteWindows() ?? [];
        var devices = sessions.Select(session => new Device(session.MappingDeviceId, session.MappingDeviceName))
            .Concat(Rules.Select(rule => new Device(rule.DeviceId, rule.DeviceId)))
            .DistinctBy(device => device.Id)
            .OrderBy(device => device.Name, StringComparer.CurrentCultureIgnoreCase).ToArray();
        if (!_devices.SequenceEqual(devices))
        {
            _devices = devices;
            _updating = true;
            DeviceSelector.ItemsSource = devices;
            DeviceSelector.DisplayMemberPath = nameof(Device.Name);
            DeviceSelector.SelectedItem = Array.Find(devices, device => device.Id == _selectedDevice)
                ?? devices.FirstOrDefault();
            _updating = false;
            SelectDevice();
        }
        _session = sessions.FirstOrDefault(session =>
            session.MappingDeviceId == _selectedDevice && session.TransferSessionReady);
        ConnectButton.Visibility = _session == null ? Visibility.Visible : Visibility.Collapsed;
        AddRuleButton.IsEnabled = _selectedDevice != null;
        ConnectionStatus.Text = _session == null
            ? LocalizationService.GetString("PortMapping_ConnectFirst")
            : _session.IsDirectTransferRoute
                ? LocalizationService.GetString("PortMapping_ConnectedDirect")
                : LocalizationService.GetString("PortMapping_ConnectedRelay");
        UpdateRows();
    }

    private void DeviceSelector_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_updating) return;
        SelectDevice();
        Refresh();
    }

    private void SelectDevice()
    {
        _selectedDevice = (DeviceSelector.SelectedItem as Device)?.Id;
        ActionStatus.Text = "";
        RenderRules();
    }

    private void RenderRules()
    {
        _rows.Clear();
        RuleList.Children.Clear();
        if (_selectedDevice == null)
        {
            RuleList.Children.Add(Label(LocalizationService.GetString("PortMapping_ConnectToAdd")));
            return;
        }

        var rules = Rules.Where(rule => rule.DeviceId == _selectedDevice).ToList();
        if (rules.Count == 0)
        {
            RuleList.Children.Add(Label(LocalizationService.GetString("PortMapping_NoRules")));
            return;
        }

        var header = MakeRuleGrid();
        Add(header, Label(LocalizationService.GetString("PortMapping_Name")), 0);
        Add(header, Label(LocalizationService.GetString("PortMapping_LocalPort")), 1);
        Add(header, Label(LocalizationService.GetString("PortMapping_TargetHostAndPort")), 2);
        Add(header, Label(LocalizationService.GetString("PortMapping_Status")), 3);
        Add(header, Label(LocalizationService.GetString("PortMapping_Actions")), 4);
        RuleList.Children.Add(header);

        foreach (var rule in rules)
        {
            var line = MakeRuleGrid();
            string address = rule.TargetAddress.Contains(':')
                ? $"[{rule.TargetAddress}]:{rule.TargetPort}"
                : $"{rule.TargetAddress}:{rule.TargetPort}";
            Add(line, Label(rule.Name), 0);
            Add(line, Label(rule.LocalPort.ToString()), 1);
            Add(line, Label(address), 2);
            var status = Label("");
            Add(line, status, 3);

            var toggle = new ToggleSwitch
            {
                Style = (Style)Application.Current.Resources["OsmiumCompactToggleStyle"],
                OnContent = "",
                OffContent = "",
                VerticalAlignment = VerticalAlignment.Center
            };
            AutomationProperties.SetName(toggle, LocalizationService.Format("PortMapping_EnableRuleFmt", rule.Name));
            toggle.Toggled += async (_, _) => await ToggleRuleAsync(rule, toggle);
            var menu = new MenuFlyout();
            var edit = new MenuFlyoutItem { Text = LocalizationService.GetString("PortMapping_Edit") };
            edit.Click += async (_, _) => await EditRuleAsync(rule);
            var delete = new MenuFlyoutItem { Text = LocalizationService.GetString("PortMapping_Delete") };
            delete.Click += (_, _) =>
            {
                SessionFor(rule)?.PortMapping?.Stop(rule.Id);
                Rules.Remove(rule);
                App.Engine.SettingsService.SaveSettings();
                RenderRules();
            };
            menu.Items.Add(edit);
            menu.Items.Add(delete);
            var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
            actions.Children.Add(toggle);
            var menuButton = new Button { Content = "⋯", Flyout = menu };
            AutomationProperties.SetName(menuButton, LocalizationService.Format("PortMapping_RuleActionsFmt", rule.Name));
            actions.Children.Add(menuButton);
            Add(line, actions, 4);
            RuleList.Children.Add(line);
            _rows.Add(new Row(rule, toggle, status));
        }
        UpdateRows();
    }

    private void UpdateRows()
    {
        _updating = true;
        try
        {
            var client = _session?.PortMapping;
            foreach (var row in _rows)
            {
                bool pending = client?.IsPending(row.Rule.Id) == true;
                bool enabled = client?.IsEnabled(row.Rule.Id) == true;
                row.Toggle.IsEnabled = client != null;
                row.Toggle.IsOn = pending || enabled;
                row.Status.Text = pending ? LocalizationService.GetString("PortMapping_AwaitingApproval")
                    : enabled ? LocalizationService.GetString("PortMapping_Active") : LocalizationService.GetString("PortMapping_Off");
            }
        }
        finally { _updating = false; }
    }

    private static Grid MakeRuleGrid()
    {
        var grid = new Grid { ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(82) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.2, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(95) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(125) });
        return grid;
    }

    private static TextBlock Label(string text) => new()
    {
        Text = text,
        VerticalAlignment = VerticalAlignment.Center,
        TextTrimming = TextTrimming.CharacterEllipsis
    };

    private static void Add(Grid grid, FrameworkElement element, int column)
    {
        Grid.SetColumn(element, column);
        grid.Children.Add(element);
    }

    private RemoteSessionWindow? SessionFor(PortMappingRule rule) =>
        (App.CurrentApp?.GetRemoteWindows() ?? []).FirstOrDefault(
            session => session.MappingDeviceId == rule.DeviceId && session.TransferSessionReady);

    private async Task ToggleRuleAsync(PortMappingRule rule, ToggleSwitch toggle)
    {
        if (_updating) return;
        var client = SessionFor(rule)?.PortMapping;
        if (client == null) return;
        if (toggle.IsOn)
            ActionStatus.Text = PortMappingMessages.GetError(await client.StartAsync(rule));
        else
        {
            client.Stop(rule.Id);
            ActionStatus.Text = "";
        }
        UpdateRows();
    }

    private void ConnectButton_Click(object sender, RoutedEventArgs e) =>
        App.MainWindowInstance?.NavigateToRemoteConnect();

    private async void AddRuleButton_Click(object sender, RoutedEventArgs e) =>
        await EditRuleAsync(null);

    private async Task EditRuleAsync(PortMappingRule? existing)
    {
        string? device = existing?.DeviceId ?? _selectedDevice;
        if (device == null) return;
        var name = new TextBox { Header = LocalizationService.GetString("PortMapping_Name"), Text = existing?.Name ?? "", MaxLength = 80 };
        var local = new TextBox { Header = LocalizationService.GetString("PortMapping_LocalPort"), Text = existing?.LocalPort.ToString() ?? "" };
        var target = new TextBox { Header = LocalizationService.GetString("PortMapping_TargetAddress"), Text = existing?.TargetAddress ?? "127.0.0.1" };
        var targetPort = new TextBox { Header = LocalizationService.GetString("PortMapping_TargetPort"), Text = existing?.TargetPort.ToString() ?? "" };
        var message = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var fields = new StackPanel { Spacing = 10, MinWidth = 300 };
        foreach (var element in new UIElement[] { name, local, target, targetPort, message })
            fields.Children.Add(element);
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = existing == null ? LocalizationService.GetString("PortMapping_AddMapping") : LocalizationService.GetString("PortMapping_EditMapping"),
            Content = fields,
            PrimaryButtonText = LocalizationService.GetString("PortMapping_Save"),
            CloseButtonText = LocalizationService.GetString("Dialog_Cancel")
        };
        PortMappingRule? saved = null;
        dialog.PrimaryButtonClick += (_, args) =>
        {
            if (name.Text.Trim().Length == 0 ||
                !int.TryParse(local.Text, out int localPort) || localPort is < 1 or > 65535 ||
                !int.TryParse(targetPort.Text, out int port) || port is < 1 or > 65535 ||
                !PortMappingClient.IsTargetAddress(target.Text.Trim()))
            {
                args.Cancel = true;
                message.Text = LocalizationService.GetString("PortMapping_InvalidRule");
                return;
            }
            saved = new PortMappingRule(existing?.Id ?? Guid.NewGuid(), device, name.Text.Trim(),
                localPort, target.Text.Trim(), port);
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary || saved == null) return;
        if (existing != null)
        {
            SessionFor(existing)?.PortMapping?.Stop(existing.Id);
            Rules.Remove(existing);
        }
        Rules.Add(saved);
        App.Engine.SettingsService.SaveSettings();
        RenderRules();
        if (existing == null && SessionFor(saved)?.PortMapping is { } client)
            ActionStatus.Text = PortMappingMessages.GetError(await client.StartAsync(saved));
        UpdateRows();
    }

}
