using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using UniGetUI.Core.Logging;
using UniGetUI.Core.Tools;
using UniGetUI.PackageEngine.Toolbox;

namespace UniGetUI.Avalonia.ViewModels.Pages.SettingsPages;

/// <summary>
/// The "KJLLin Toolbox cloud" settings page: shows where the configuration came from and
/// offers a manual refresh, so a config push can be pulled in without restarting the client
/// or waiting for the automatic interval.
/// </summary>
public partial class ToolboxCloudViewModel : ViewModelBase
{
    [ObservableProperty] private string _lastSyncLabel = "";
    [ObservableProperty] private string _catalogueLabel = "";
    [ObservableProperty] private string _mirrorsLabel = "";
    [ObservableProperty] private string _statusLabel = "";
    [ObservableProperty] private bool _isBusy;

    public string CachePathLabel => ToolboxCloudConfig.CacheFile;

    public IReadOnlyList<string> InfoLines { get; } =
    [
        " \u25cf " + CoreTools.Translate(
            "The store reads its curated catalogue, section buttons, blocked ids and owner-app metadata from one cloud JSON file."),
        " \u25cf " + CoreTools.Translate(
            "A copy is cached on disk, so the store still opens when every mirror is unreachable."),
        " \u25cf " + CoreTools.Translate(
            "The client refreshes this copy on its own every few hours; the button below pulls it immediately."),
    ];

    public ToolboxCloudViewModel()
    {
        RefreshLabels();
    }

    public void RefreshLabels()
    {
        ToolboxConfig? config = ToolboxCloudConfig.Current ?? ToolboxCloudConfig.TryGetCurrent();
        DateTime? sync = ToolboxCloudConfig.LastSyncUtc;

        LastSyncLabel = sync is null
            ? CoreTools.Translate("Never synced")
            : sync.Value.ToLocalTime().ToString("yyyy-MM-dd HH:mm");

        MirrorsLabel = string.Join("\n", ToolboxCloudConfig.ActiveMirrors);

        CatalogueLabel = config is null
            ? CoreTools.Translate("No configuration loaded")
            : CoreTools.Translate(
                "{0} curated packages · {1} owner apps · schema {2}",
                config.Curated.Length,
                config.OwnedApps.Length,
                config.Schema);
    }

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
            RefreshLabels();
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
}
