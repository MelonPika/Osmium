using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Osmium.App.Services;
using Osmium.Core.Models;

namespace Osmium.App.Views;

public sealed partial class AccountPage
{
    private readonly HistoryPager _loginPager = new();
    private readonly HistoryPager _remotePager = new();
    private bool _loadingDevicesPage;
    private int _devicePageOffset;
    private int? _nextDeviceOffset;
    private int? _totalDevices;
    private int _maximumDevices = 1000;

    private sealed class HistoryPager
    {
        public readonly Stack<string?> Previous = new();
        public string? Current { get; private set; }
        public string? Next { get; private set; }
        public bool Loading { get; set; }

        public void Move(int direction, string? cursor, string? next)
        {
            if (direction == 0) Previous.Clear();
            if (direction > 0) Previous.Push(Current);
            if (direction < 0) Previous.Pop();

            Current = cursor;
            Next = next is { Length: > 0 and <= 256 } ? next : null;
        }
    }

    private async Task<T?> ReadHistoryPageAsync<T>(
        HistoryPager pager, int direction, Func<string?, Task<AccountApiResult<T>>> read,
        Func<T, string?> readNext) where T : class
    {
        if (pager.Loading || (direction < 0 && pager.Previous.Count == 0) ||
            (direction > 0 && pager.Next == null)) return null;

        string? cursor = direction > 0 ? pager.Next : direction < 0 ? pager.Previous.Peek() : null;
        pager.Loading = true;
        try
        {
            var result = await read(cursor);
            if (!result.Ok || result.Data == null)
            {
                ShowStatus(InfoBarSeverity.Error,
                    App.Engine.AccountService.FormatFriendlyError(result.Code, result.HttpStatusCode));
                return null;
            }

            pager.Move(direction, cursor, readNext(result.Data));
            return result.Data;
        }
        finally
        {
            pager.Loading = false;
        }
    }

    private static void AddAccountPagination(Panel panel, Func<Task>? previous, Func<Task>? next)
    {
        if (previous == null && next == null) return;
        var navigation = new StackPanel
        {
            HorizontalAlignment = HorizontalAlignment.Right,
            Orientation = Orientation.Horizontal,
            Spacing = 8
        };
        var previousButton = new Button
        {
            Content = LocalizationService.GetString("Acc_PreviousPage"),
            IsEnabled = previous != null
        };
        var nextButton = new Button
        {
            Content = LocalizationService.GetString("Acc_NextPage"),
            IsEnabled = next != null
        };
        if (previous != null) previousButton.Click += async (_, _) => await previous();
        if (next != null) nextButton.Click += async (_, _) => await next();
        navigation.Children.Add(previousButton);
        navigation.Children.Add(nextButton);
        panel.Children.Add(navigation);
    }
}
