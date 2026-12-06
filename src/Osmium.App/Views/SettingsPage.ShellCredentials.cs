using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Osmium.App.Services;
using Osmium.Core.Services;

namespace Osmium.App.Views;

public sealed partial class SettingsPage
{
    private async void ManageShellCredentials_Click(object sender, RoutedEventArgs args)
    {
        var button = (Button)sender;
        var account = App.Engine.AccountService;
        var list = new ListBox { MaxHeight = 340, MinWidth = 260 };
        var info = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var panel = new StackPanel { Spacing = 8 };
        panel.Children.Add(info);
        panel.Children.Add(list);
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot, Title = LocalizationService.GetString("Shell_Credentials"), Content = panel,
            PrimaryButtonText = LocalizationService.GetString("Shell_DeleteSelectedCredential"),
            CloseButtonText = LocalizationService.GetString("Dialog_Close"), IsPrimaryButtonEnabled = false,
            DefaultButton = ContentDialogButton.Close
        };
        list.SelectionChanged += (_, _) => dialog.IsPrimaryButtonEnabled = list.SelectedItem != null;
        dialog.PrimaryButtonClick += async (_, action) =>
        {
            action.Cancel = true;
            if (list.SelectedItem is not ListBoxItem { Tag: ValueTuple<string, bool> entry } selected) return;
            var deferral = action.GetDeferral();
            try
            {
                if (entry.Item2)
                {
                    if (!(await account.DeleteShellCredentialAsync(entry.Item1)).Ok)
                        throw new InvalidOperationException();
                }
                else ShellCredentialStore.Delete(entry.Item1);
                list.Items.Remove(selected);
                info.Text = LocalizationService.GetString("Shell_SelectedCredentialDeleted");
            }
            catch { info.Text = LocalizationService.GetString("Shell_CredentialDeleteFailed"); }
            finally { deferral.Complete(); }
        };

        void Add(string id, bool cloud) => list.Items.Add(new ListBoxItem
        {
            Content = $"{id}  ({(cloud ? LocalizationService.GetString("Shell_CloudCredential") : LocalizationService.GetString("Shell_LocalCredential"))})",
            Tag = (id, cloud)
        });
        button.IsEnabled = false;
        try
        {
            foreach (string id in ShellCredentialStore.ListDevices()) Add(id, cloud: false);
            if (account.HasLtoken)
            {
                var cloud = await account.ListShellCredentialsAsync();
                if (cloud.Ok && cloud.Data?.Devices is { } ids)
                    foreach (string id in ids) Add(id, cloud: true);
                else info.Text = LocalizationService.GetString("Shell_CloudLoadFailed");
            }
            if (list.Items.Count == 0 && info.Text.Length == 0) info.Text = LocalizationService.GetString("Shell_NoCredentials");
            await dialog.ShowAsync();
        }
        catch { }
        finally { button.IsEnabled = true; }
    }
}
