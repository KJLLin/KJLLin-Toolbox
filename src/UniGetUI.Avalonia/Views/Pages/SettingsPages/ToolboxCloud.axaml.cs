using Avalonia.Controls;
using UniGetUI.Avalonia.ViewModels.Pages.SettingsPages;
using UniGetUI.Core.Tools;

namespace UniGetUI.Avalonia.Views.Pages.SettingsPages;

/// <summary>
/// Settings page that exposes the cloud configuration: it reports where the copy came from
/// and lets the user pull a fresh one on demand.
/// </summary>
public sealed partial class ToolboxCloud : UserControl, ISettingsPage
{
    private ToolboxCloudViewModel VM => (ToolboxCloudViewModel)DataContext!;

    public bool CanGoBack => true;
    public string ShortTitle => CoreTools.Translate("KJLLin Toolbox cloud");

    public event EventHandler? RestartRequired { add { } remove { } }
    public event EventHandler<Type>? NavigationRequested;

    public ToolboxCloud()
    {
        DataContext = new ToolboxCloudViewModel();
        InitializeComponent();

        // Re-read the cache timestamp every time the page is shown, so a refresh made on
        // another screen is reflected here.
        AttachedToVisualTree += (_, _) => VM.RefreshLabels();
    }
}
