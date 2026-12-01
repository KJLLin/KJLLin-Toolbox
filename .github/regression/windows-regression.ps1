# Drives the shipped client on a Windows runner like a real user would and
# captures every step, so the store can be regression-tested without a Windows box.
#
# Window layout assumption: the client opens at 908x608 and every coordinate below is
# relative to the window's top-left corner, so the runner's screen size does not matter.

param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [Parameter(Mandatory = $true)][string]$OutDir
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public struct RECT { public int Left, Top, Right, Bottom; }

public class Win {
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(int flags, int dx, int dy, int data, IntPtr extra);

    public static void Click(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(200);
        mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
        System.Threading.Thread.Sleep(80);
        mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
    }

    public static void DoubleClick(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(200);
        for (int i = 0; i < 2; i++) {
            mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
            System.Threading.Thread.Sleep(60);
            mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
            System.Threading.Thread.Sleep(60);
        }
    }
}
'@

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

# --- window helpers -------------------------------------------------------------

function Get-Client {
    Get-Process UniGetUI -ErrorAction SilentlyContinue | Select-Object -First 1
}

function Get-ClientRect {
    $live = Get-Client
    if (-not $live -or $live.MainWindowHandle -eq 0) { return $null }
    $rect = New-Object RECT
    [Win]::GetWindowRect($live.MainWindowHandle, [ref]$rect) | Out-Null
    if ($rect.Right -le $rect.Left -or $rect.Bottom -le $rect.Top) { return $null }
    return $rect
}

# The first-run welcome toast sits over the bottom-right corner of every page and covers a
# row of the table. Click its close glyph once it is on screen; nothing happens without it.
function Dismiss-Notice {
    $live = Get-Client
    $rect = Get-ClientRect
    if (-not $live -or -not $rect) { return $false }

    $targetX = [int]($rect.Right - 38)
    $targetY = [int]($rect.Bottom - 88)
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $win = [System.Windows.Automation.AutomationElement]::FromHandle($live.MainWindowHandle)
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, "欢迎使用 KJLLin Toolbox")
        $match = $null
        foreach ($element in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)) {
            if ($element.Current.IsOffscreen) { continue }
            $match = $element
            break
        }
        if (-not $match) { return $false }
        $box = $match.Current.BoundingRectangle
        if ($box.Width -gt 250 -and $box.Height -gt 40) {
            $targetX = [int]($box.Right - 12)
            $targetY = [int]($box.Top + 14)
        }
    } catch {
        return $false
    }
    [Win]::Click($targetX, $targetY)
    Start-Sleep -Milliseconds 500
    Write-Output "NOTICE-CLOSED $targetX,$targetY"
    return $true
}

function Save-Shot([string]$name) {
    Dismiss-Notice | Out-Null
    $rect = Get-ClientRect
    if (-not $rect) {
        Write-Output "SHOT-SKIP $name (window gone)"
        return
    }
    $w = $rect.Right - $rect.Left
    $h = $rect.Bottom - $rect.Top
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $graphics = [System.Drawing.Graphics]::FromImage($bmp)
    $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, (New-Object System.Drawing.Size $w, $h))
    $graphics.Dispose()
    $path = Join-Path $OutDir "$name.png"
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Output ("SHOT {0} {1}x{2} {3} bytes" -f $name, $w, $h, (Get-Item $path).Length)
}

function Move-Away {
    $screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    [System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point ($screen.Right - 4), ($screen.Bottom - 4)
}

# The list pages keep their filter pane open, and it covers the first columns of the
# table in the shot. Escape does nothing here, so flip the toolbar toggle instead.
function Test-FilterPaneOpen {
    $live = Get-Client
    if (-not $live -or $live.MainWindowHandle -eq 0) { return $false }
    return ($null -ne (Find-VisibleElement $live.MainWindowHandle "搜索选项"))
}

function Collapse-Flyouts {
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        if (-not (Test-FilterPaneOpen)) { return }
        Click-Rel 140 140
        Start-Sleep -Milliseconds 600
    }
    if (Test-FilterPaneOpen) { Write-Host "FILTER-PANE still open" }
}

function Click-Rel($x, $y, [switch]$Double) {
    $rect = Get-ClientRect
    if (-not $rect) { throw "window gone before clicking $x,$y" }
    if ($Double) {
        [Win]::DoubleClick(($rect.Left + $x), ($rect.Top + $y))
    } else {
        [Win]::Click(($rect.Left + $x), ($rect.Top + $y))
    }
    Start-Sleep -Milliseconds 300
}

function Clear-Search {
    Click-Rel 470 25
    Start-Sleep -Milliseconds 300
    [System.Windows.Forms.SendKeys]::SendWait("^a")
    Start-Sleep -Milliseconds 200
    [System.Windows.Forms.SendKeys]::SendWait("{DEL}")
    Start-Sleep -Milliseconds 500
}

function Search([string]$query, [int]$wait) {
    Clear-Search
    [System.Windows.Forms.SendKeys]::SendWait($query)
    Start-Sleep -Milliseconds 500
    [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
    Start-Sleep -Seconds $wait
    Collapse-Flyouts
    Move-Away
    Start-Sleep -Milliseconds 500
}

function Browse {
    Clear-Search
    [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
}

# Each section button publishes its caption as its automation name, so UI Automation can
# press it directly. The sidebar and the settings tiles are ListBoxItems and border tiles
# that expose no Invoke pattern, so those fall back to clicking the element's own bounding
# rectangle — measured from the live UI rather than guessed, so the coordinates follow the
# window size.
function Find-VisibleElement([IntPtr]$handle, [string]$name) {
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $win = [System.Windows.Automation.AutomationElement]::FromHandle($handle)
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, $name)
        $elements = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)

        # A card publishes its caption on the wrapper, the border and the inner button alike.
        # Prefer the match that can actually be invoked, so the click lands on the button and
        # not on the caption beside it.
        $firstVisible = $null
        foreach ($element in $elements) {
            $rect = $element.Current.BoundingRectangle
            if ($element.Current.IsOffscreen -or $rect.Width -lt 1 -or $rect.Height -lt 1) {
                continue
            }
            if ($null -eq $firstVisible) {
                $firstVisible = $element
            }
            try {
                $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern) | Out-Null
                return $element
            } catch {
                # this match has no Invoke pattern; keep looking for one that does
            }
        }
        return $firstVisible
    } catch {
        Write-Host "UIA-SEARCH-FAIL $name $($_.Exception.Message)"
    }
    return $null
}

function Invoke-ByName([IntPtr]$handle, [string]$name) {    $el = Find-VisibleElement $handle $name
    if (-not $el) {
        Write-Host "UIA-MISS $name"
        return $false
    }

    try {
        $pattern = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        $pattern.Invoke()
        Write-Host "UIA-INVOKE $name"
        return $true
    } catch {
        $rect = $el.Current.BoundingRectangle
        if ($rect.Width -gt 1 -and $rect.Height -gt 1) {
            [Win]::Click([int](($rect.Left + $rect.Right) / 2), [int](($rect.Top + $rect.Bottom) / 2))
            Write-Host ("UIA-TAP {0} at {1},{2} {3}x{4}" -f $name, [int]$rect.Left, [int]$rect.Top, [int]$rect.Width, [int]$rect.Height)
            return $true
        }
        Write-Host "UIA-FAIL $name $($_.Exception.Message)"
        return $false
    }
}

# Menus and flyouts are separate top-level windows, so they are not reachable from the
# main window's automation tree; these look from the desktop root instead.
function Find-VisibleElementGlobal([string]$name) {
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $cond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::NameProperty, $name)
        $elements = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
            [System.Windows.Automation.TreeScope]::Descendants, $cond)

        $firstVisible = $null
        foreach ($element in $elements) {
            $rect = $element.Current.BoundingRectangle
            if ($element.Current.IsOffscreen -or $rect.Width -lt 1 -or $rect.Height -lt 1) {
                continue
            }
            if ($null -eq $firstVisible) {
                $firstVisible = $element
            }
            try {
                $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern) | Out-Null
                return $element
            } catch {
            }
        }
        return $firstVisible
    } catch {
        Write-Host "UIA-GLOBAL-FAIL $name $($_.Exception.Message)"
    }
    return $null
}

function Invoke-Global([string]$name) {
    $el = Find-VisibleElementGlobal $name
    if (-not $el) {
        Write-Host "UIA-MISS $name"
        return $false
    }

    try {
        $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Write-Host "UIA-INVOKE $name"
        return $true
    } catch {
        $rect = $el.Current.BoundingRectangle
        if ($rect.Width -gt 1 -and $rect.Height -gt 1) {
            [Win]::Click([int](($rect.Left + $rect.Right) / 2), [int](($rect.Top + $rect.Bottom) / 2))
            Write-Host ("UIA-TAP {0} at {1},{2}" -f $name, [int]$rect.Left, [int]$rect.Top)
            return $true
        }
        Write-Host "UIA-FAIL $name $($_.Exception.Message)"
        return $false
    }
}

# Section clicks are confirmed against the client log, never assumed.
function Click-Section([string]$label, [int]$x) {
    $logBefore = (Get-LogText)
    if (Invoke-ByName $handle $label) {
        Start-Sleep -Seconds 2
        if ((Get-LogText).Length -gt $logBefore.Length) { return }
    }
    foreach ($dy in @(0, -6, 6)) {
        foreach ($dx in @(0, -10, 10)) {
            Click-Rel ($x + $dx) (142 + $dy)
            Start-Sleep -Seconds 2
            if ((Get-LogText).Length -gt $logBefore.Length) {
                Write-Host "SECTION-CLICK $label x=$($x + $dx) y=$(142 + $dy)"
                return
            }
        }
    }
    Write-Host "SECTION-MISS $label x=$x"
}

# --- log helpers ----------------------------------------------------------------

function Get-LogText {
    $text = ""
    $logs = @(Get-ChildItem $env:LOCALAPPDATA -Recurse -Filter "*.log" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -like "*UniGetUI*" -or $_.FullName -like "*KJLLin*" })
    foreach ($log in $logs) {
        try {
            $text += (Get-Content $log.FullName -Raw -Encoding UTF8) + "`n"
        } catch {
            # the client keeps the file open while it writes
        }
    }
    return $text
}

# Polls the client's own log instead of guessing how long a winget round trip takes.
function Wait-ForLog([string]$pattern, [int]$seconds) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if ((Get-LogText) -match $pattern) {
            Write-Host "LOG-HIT $pattern"
            return $true
        }
        Start-Sleep -Seconds 3
    }
    Write-Host "LOG-TIMEOUT $pattern after ${seconds}s"
    return $false
}

# --- run ------------------------------------------------------------------------

# Screenshots are deliverable documentation, so the run has to happen on the Chinese UI.
# The language is a plain settings file that the client reads at startup; writing it here
# keeps the shots stable regardless of the runner's own locale.
$configurationDirectory = Join-Path $env:LOCALAPPDATA "UniGetUI\Configuration"
New-Item -ItemType Directory -Path $configurationDirectory -Force | Out-Null
[System.IO.File]::WriteAllText(
    (Join-Path $configurationDirectory "PreferredLanguage"), "zh_CN")
Write-Output "LOCALE-SET zh_CN"

# The extension pages (Git repositories, agent skills, drivers, the package catalogue)
# only appear in the sidebar once their settings flag exists, so enable them up front.
foreach ($flag in @("EnableGitRepositories", "EnableAgentSkills", "EnableDrivers",
                    "EnableSoftwareCatalog", "EnableCatalogEditor")) {
    $path = Join-Path $configurationDirectory $flag
    if (-not (Test-Path $path)) { New-Item -ItemType File -Path $path -Force | Out-Null }
}
Write-Output "EXTENSIONS-ENABLED"

$proc = Start-Process -FilePath $Exe -PassThru
Write-Output "CLIENT-PID $($proc.Id)"

$handle = 0
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 2
    $live = Get-Client
    if ($live -and $live.MainWindowHandle -ne 0) {
        $handle = $live.MainWindowHandle
        break
    }
}
if ($handle -eq 0) { throw "no window after 120s" }
Write-Output "WINDOW-READY after $((($i + 1) * 2))s"

$probe = @(Get-ChildItem $env:LOCALAPPDATA -Recurse -Filter "*.log" -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -like "*UniGetUI*" -or $_.FullName -like "*KJLLin*" })
Write-Host "LOG-FILES $($probe.Count): $($probe | Select-Object -First 3 -ExpandProperty FullName)"

[Win]::ShowWindow($handle, 9) | Out-Null   # SW_RESTORE: SW_SHOWMAXIMIZED kills the capture
[Win]::SetForegroundWindow($handle) | Out-Null
Start-Sleep -Seconds 3

# Everything below is captured as documentation, so an English UI would make the whole run
# useless. The client logs the locale it loaded; refuse to continue on anything but zh_CN.
$localeReady = Wait-ForLog "Loaded language locale: zh_CN" 60
Write-Output "LOCALE-READY $localeReady"
if (-not $localeReady) { throw "the client did not load the Chinese UI" }

# 1. first paint. Browsing asks winget once per curated id, so this is the slow one.
$firstLoad = Wait-ForLog "\[TOOLBOX\] catalogue curated=" 150
Start-Sleep -Seconds 3
Move-Away
Collapse-Flyouts
Save-Shot "01-home-first-load"
if (-not $firstLoad) { throw "the catalogue never finished loading" }

# 2. the own app, which no winget source knows about
Search "hpcl" 12
Save-Shot "02-search-hpcl"

# 3. something that exists in winget but not in the catalogue: must stay out
Search "scoop" 12
Save-Shot "03-search-not-curated"

# 4. a curated package
Search "chrome" 14
Save-Shot "04-search-chrome"

# 5. browsing again: the catalogue cache should make this instant
Browse
$cached = Wait-ForLog "\[TOOLBOX\] catalogue cache hit" 45
Start-Sleep -Seconds 3
Move-Away
Collapse-Flyouts
Save-Shot "05-home-from-cache"

# 6. cloud sections
Click-Section "游戏" 702
Start-Sleep -Seconds 2
Move-Away
Collapse-Flyouts
Save-Shot "06-section-games"

Click-Section "必备工具" 482
Start-Sleep -Seconds 2
Move-Away
Collapse-Flyouts
Save-Shot "07-section-essentials"

Click-Section "全部" 409
Start-Sleep -Seconds 2
Move-Away
Collapse-Flyouts
Save-Shot "08-section-all"

# 7. details of the first row, which is the own app (it sorts first)
Click-Rel 500 225 -Double
Start-Sleep -Seconds 10
Move-Away
Collapse-Flyouts
Save-Shot "09-package-details"

# 8. Settings, reached through the sidebar like a user would. The sidebar item is a
# ListBoxItem, so the tap happens on its bounding rectangle; the home page is only
# considered open once one of its tiles is actually on screen.
$settingsReady = $false
for ($attempt = 0; $attempt -lt 3 -and -not $settingsReady; $attempt++) {
    Invoke-ByName $handle "设置" | Out-Null
    Start-Sleep -Seconds 3
    $settingsReady = $null -ne (Find-VisibleElement $handle "通用首选项")
}
Write-Output "SETTINGS-READY $settingsReady"
Move-Away
Save-Shot "10-settings-home"

# 9. the cloud configuration page and the manual refresh button it exists for
$cloudPageReady = $false
for ($attempt = 0; $attempt -lt 3 -and -not $cloudPageReady; $attempt++) {
    Invoke-ByName $handle "KJLLin Toolbox 云端配置" | Out-Null
    Start-Sleep -Seconds 3
    $cloudPageReady = $null -ne (Find-VisibleElement $handle "立即更新云端配置")
}
Write-Output "CLOUD-PAGE-READY $cloudPageReady"
Move-Away
Save-Shot "11-settings-cloud-config"

$manualRefresh = $false
if ($cloudPageReady) {
    # The first press can be swallowed by the page transition, so the button gets one more try.
    for ($attempt = 0; $attempt -lt 2 -and -not $manualRefresh; $attempt++) {
        Invoke-ByName $handle "立即更新云端配置" | Out-Null
        $manualRefresh = Wait-ForLog "cloud refresh manual result" 45
    }
}
Write-Output "MANUAL-REFRESH $manualRefresh"
Start-Sleep -Seconds 2
Move-Away
Save-Shot "12-settings-cloud-refresh"

# 10. the remaining package list pages, one shot each
Invoke-ByName $handle "软件更新" | Out-Null
Start-Sleep -Seconds 10
Move-Away
Collapse-Flyouts
Save-Shot "13-page-updates"

Invoke-ByName $handle "已安装软件包" | Out-Null
Start-Sleep -Seconds 10
Move-Away
Collapse-Flyouts
Save-Shot "14-page-installed"

Invoke-ByName $handle "软件包合集" | Out-Null
Start-Sleep -Seconds 3
Move-Away
Collapse-Flyouts
Save-Shot "15-page-bundles"

Invoke-ByName $handle "发现软件包" | Out-Null
Start-Sleep -Seconds 4

# 11. the More menu and the diagnostic pages behind it: what a user opens when a
# package will not install. The flyout is its own window, so it is looked up from the
# desktop root instead of the main window's automation tree.
Click-Rel 30 612
Start-Sleep -Milliseconds 1500
Save-Shot "16-more-menu"

$moreMenuReady = $null -ne (Find-VisibleElementGlobal "操作历史")
Write-Output "MORE-MENU $moreMenuReady"

if ($moreMenuReady) {
    Invoke-Global "操作历史"
    Start-Sleep -Seconds 4
    Move-Away
    Save-Shot "17-page-operation-history"

    foreach ($page in @(
        @("软件包管理器日志", "18-page-manager-log"),
        @("KJLLin Toolbox 日志", "19-page-own-log"))) {
        Click-Rel 30 612
        Start-Sleep -Milliseconds 1500
        Invoke-Global $page[0]
        Start-Sleep -Seconds 4
        Move-Away
        Save-Shot $page[1]
    }
}

# 12. the extension pages, enabled by the settings flags written before launch
foreach ($page in @(
    @("Git 仓库", "20-page-git-repositories"),
    @("Agent Skills", "21-page-agent-skills"),
    @("驱动", "22-page-drivers"),
    @("软件目录", "23-page-catalog"))) {
    Invoke-ByName $handle $page[0] | Out-Null
    Start-Sleep -Seconds 5
    Move-Away
    Save-Shot $page[1]
}

# 13. the own app end to end: its details, the install in flight, and the result.
# This runs before the CLI install below, so the shots show a real download.
Invoke-ByName $handle "发现软件包" | Out-Null
Start-Sleep -Seconds 3
Clear-Search
Search "hpcl" 10
Click-Rel 500 225 -Double
Start-Sleep -Seconds 5
Move-Away
Save-Shot "24-hpcl-details"

$detailsReady = $null -ne (Find-VisibleElement $handle "安装")
Write-Output "HPCL-DETAILS $detailsReady"

# The details sheet is its own window, so the install button is reached by position when
# the main window's automation tree does not expose it.
if ($detailsReady) {
    Invoke-ByName $handle "安装" | Out-Null
} else {
    Click-Rel 195 548
}
Start-Sleep -Milliseconds 1200
Save-Shot "25-hpcl-installing"

# The install and the shortcut are done by the client's own downloader, so the arrival
# of the binary on disk is the honest signal that it finished.
$hpclExe = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages\KJLLin.HPCL_3.17.1\HPCL.exe"
$installDeadline = (Get-Date).AddSeconds(240)
while (-not (Test-Path $hpclExe) -and (Get-Date) -lt $installDeadline) { Start-Sleep -Seconds 3 }
Write-Output "GUI-INSTALL $(Test-Path $hpclExe)"
Start-Sleep -Seconds 1
Move-Away
Save-Shot "26-hpcl-installed"

# 14. the history page again, now that the install above has left an entry in it
Click-Rel 30 612
Start-Sleep -Milliseconds 1200
Invoke-Global "操作历史"
Start-Sleep -Seconds 3
Move-Away
Save-Shot "17-page-operation-history"

if (-not $manualRefresh) { throw "the manual cloud refresh never reported a result" }

Write-Output "SCRIPT-DONE"
