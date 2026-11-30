using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using UniGetUI.Core.Logging;
using UniGetUI.Core.Tools;
using UniGetUI.PackageEngine.Toolbox;

namespace UniGetUI.Avalonia.ViewModels.Pages.SettingsPages;

/// <summary>
/// The "KJLLin Toolbox cloud" settings page. It deliberately offers one action only: pulling
/// a fresh configuration. The details of the current copy (sync time, mirrors, cache path)
/// are not listed — the button and its outcome are the whole page.
/// </summary>
public partial class ToolboxCloudViewModel : ViewModelBase
{
    [ObservableProperty] private string _statusLabel = "";
    [ObservableProperty] private bool _isStatusVisible;
    [ObservableProperty] private bool _isBusy;

    [RelayCommand]
    private async Task RefreshNow()
    {
        if (IsBusy)
        {
            return;
        }

        IsBusy = true;
        StatusLabel = CoreTools.Translate("Fetching the cloud configuration…");

        try
        {
            bool ok = await ToolboxCloudConfig.RefreshNowAsync();
            StatusLabel = ok
                ? CoreTools.Translate("Cloud configuration updated")
                : CoreTools.Translate("No source answered; the cached copy is still in use");
        }
        catch (Exception e)
        {
            StatusLabel = CoreTools.Translate("Update failed: {0}", e.Message);
            Logger.Warn($"Toolbox cloud manual refresh failed: {e.Message}");
        }
        finally
        {
            IsBusy = false;
        }
    }

    partial void OnStatusLabelChanged(string value) =>
        IsStatusVisible = !string.IsNullOrWhiteSpace(value);
}
