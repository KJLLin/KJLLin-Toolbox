using Avalonia.Controls;
using UniGetUI.Avalonia.ViewModels.Pages.SettingsPages;
using UniGetUI.Core.Tools;

namespace UniGetUI.Avalonia.Views.Pages.SettingsPages;

/// <summary>
/// Settings page for the cloud configuration. It offers a single action — pull a fresh copy
/// — and reports the outcome of that action; the details of the current copy are not shown.
/// </summary>
public sealed partial class ToolboxCloud : UserControl, ISettingsPage
{
    public bool CanGoBack => true;
    public string ShortTitle => CoreTools.Translate("KJLLin Toolbox cloud");

    public event EventHandler? RestartRequired { add { } remove { } }
    public event EventHandler<Type>? NavigationRequested;

    public ToolboxCloud()
    {
        DataContext = new ToolboxCloudViewModel();
        InitializeComponent();
    }
}
