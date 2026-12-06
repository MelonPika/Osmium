using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Osmium.App.Services;

namespace Osmium.App.Views;

public sealed partial class AccountPage
{
    private async void BtnManageTouchLayouts_Click(object sender, RoutedEventArgs e)
    {
        var account = App.Engine.AccountService;
        if (!account.IsLoggedIn || XamlRoot == null) return;
        using var manager = new TouchLayoutManager(account);
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = LocalizationService.GetString("Layouts_Title"),
            CloseButtonText = LocalizationService.GetString("Dialog_Close"),
            Content = manager.Content
        };
        dialog.Opened += (_, _) => _ = manager.LoadAsync();
        await dialog.ShowAsync();
    }
}
