param([switch]$Recommended, [switch]$Restore, [switch]$SilentConsole, [string]$RepoUrl = "https://raw.githubusercontent.com/keremmss/WinOptimizer/main")
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -ErrorAction SilentlyContinue

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($PSCommandPath -and (Test-Path $PSCommandPath)) {
        $argList = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`"" + $(if ($Recommended) { " -Recommended" }) + $(if ($Restore) { " -Restore" }) + $(if ($SilentConsole) { " -SilentConsole" })
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $argList
    } else {
        $flags = $(if ($Recommended) { " -Recommended" }) + $(if ($Restore) { " -Restore" })
        $cmd = "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; & ([scriptblock]::Create((irm '$RepoUrl/Main.ps1')))$flags"
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
    }
    exit
}

$hideConsole = {
    Add-Type -Name Win32Console -Namespace WinOptimizer -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);' -ErrorAction SilentlyContinue
    $cHwnd = [WinOptimizer.Win32Console]::GetConsoleWindow()
    if ($cHwnd -ne [IntPtr]::Zero) { [WinOptimizer.Win32Console]::ShowWindow($cHwnd, 0) | Out-Null }
}
if ($SilentConsole) { & $hideConsole }

$isLocal = ($PSScriptRoot -and (Test-Path "$PSScriptRoot\Core\Engine.ps1"))
$baseDir = if ($isLocal) { $PSScriptRoot } else { "$env:TEMP\WinOptimizer" }
if (-not $isLocal) {
    New-Item -ItemType Directory -Force -Path "$baseDir\Core", "$baseDir\UI", "$baseDir\Config", "$baseDir\Backups" | Out-Null
    foreach ($rel in @("Core/Backup.ps1", "Core/Engine.ps1", "Config/tweaks.json", "Config/lang.json", "UI/MainWindow.xaml")) {
        Invoke-WebRequest -Uri "$RepoUrl/$rel" -OutFile (Join-Path $baseDir ($rel -replace '/', '\')) -UseBasicParsing -ErrorAction Stop
    }
}

. ([scriptblock]::Create((Get-Content "$baseDir\Core\Backup.ps1" -Raw -Encoding UTF8)))
. ([scriptblock]::Create((Get-Content "$baseDir\Core\Engine.ps1" -Raw -Encoding UTF8)))

if ($Restore) {
    $count = Restore-RegistryState -SnapshotPath "$baseDir\Backups\latest_snapshot.json"
    Write-Host "$count settings restored." -ForegroundColor Green
    exit
}

$tweaks = Get-WinOptimizerTweaks -ConfigPath "$baseDir\Config\tweaks.json"
if ($Recommended) {
    Invoke-WinOptimizerTweaks -SelectedTweaks ($tweaks | Where-Object { $_.Risk -eq "Safe" }) -CreateRestorePoint -Lang "en"
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$langData = Get-Content "$baseDir\Config\lang.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Get-Content "$baseDir\UI\MainWindow.xaml" -Raw -Encoding UTF8))))

$txtSubtitle = $window.FindName("TxtSubtitle"); $txtMetrics = $window.FindName("TxtMetrics"); $txtSearch = $window.FindName("TxtSearch"); $txtHint = $window.FindName("TxtSearchHint")
$txtSelCount = $window.FindName("TxtSelectedCount"); $tweaksList = $window.FindName("TweaksList"); $pbProgress = $window.FindName("PbProgress"); $txtLog = $window.FindName("TxtLog")
$chkRestore = $window.FindName("ChkRestorePoint"); $cmbLang = $window.FindName("CmbLang"); $btnSafe = $window.FindName("BtnSelectSafe"); $btnClear = $window.FindName("BtnClearAll"); $btnRestore = $window.FindName("BtnRestore"); $btnApply = $window.FindName("BtnApply")

$script:activeCat = "All"; $script:currentLang = "en"; $txtLog.Text = $langData.ReadyLog.en
$m = Get-SystemMetrics; $txtMetrics.Text = "RAM: $($m.UsedGB) / $($m.TotalGB) GB ($($m.Percent)%)  |  Services: $($m.RunningService)"

$desktopDir = [Environment]::GetFolderPath("Desktop")
$saveDesktopLog = {
    param([string]$ActionType, [array]$Lines)
    $tsFile = Get-Date -Format "yyyyMMdd_HHmmss"
    $logFileName = "WinOptimizer_${ActionType}_${tsFile}.txt"
    $logFullPath = Join-Path $desktopDir $logFileName
    $osInfo = (Get-CimInstance Win32_OperatingSystem).Caption
    $header = @(
        "============================================================",
        " WinOptimizer v1.0 - Execution Report ($ActionType)",
        " Date     : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
        " System   : $osInfo ($env:COMPUTERNAME)",
        " Language : $($script:currentLang.ToUpper())",
        "============================================================",
        ""
    )
    ($header + $Lines) | Set-Content -Path $logFullPath -Encoding UTF8
    return $logFileName
}

$script:items = @(foreach ($t in $tweaks) {
    $bg = switch ($t.Risk) { "Safe" { "#059669" } "Moderate" { "#D97706" } default { "#DC2626" } }
    [PSCustomObject]@{ Id = $t.Id; Title = $t.Title.en; Category = $t.Category; Risk = $t.Risk; RiskBg = $bg; Description = $t.Description.en; IsChecked = $false; StatusText = if ($t.IsApplied) { $langData.ActiveBadge.en } else { "" }; ActiveVis = if ($t.IsApplied) { "Visible" } else { "Collapsed" }; Raw = $t }
})

$updateCount = { $cnt = @($script:items | Where-Object { $_.IsChecked }).Count; $txtSelCount.Text = ($langData.SelectedCount.($script:currentLang) -f $cnt) }
$refreshList = {
    $q = $txtSearch.Text.Trim().ToLower(); $txtHint.Visibility = if ($q.Length -gt 0) { "Collapsed" } else { "Visible" }
    $tweaksList.ItemsSource = @($script:items | Where-Object { ($script:activeCat -eq "All" -or $_.Category -eq $script:activeCat) -and ($q -eq "" -or $_.Title.ToLower().Contains($q) -or $_.Description.ToLower().Contains($q)) })
    $tweaksList.Items.Refresh(); & $updateCount
}
$syncBadges = {
    $latest = Get-WinOptimizerTweaks -ConfigPath "$baseDir\Config\tweaks.json"
    foreach ($it in $script:items) {
        $match = $latest | Where-Object { $_.Id -eq $it.Id } | Select-Object -First 1
        if ($null -ne $match) { $it.Raw.IsApplied = $match.IsApplied; $it.StatusText = if ($match.IsApplied) { $langData.ActiveBadge.($script:currentLang) } else { "" }; $it.ActiveVis = if ($match.IsApplied) { "Visible" } else { "Collapsed" } }
    }
    & $refreshList
}
& $refreshList
$tweaksList.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{ & $updateCount })

$bc = New-Object System.Windows.Media.BrushConverter
$sideNames = @("BtnCatAll","BtnCatPrivacy","BtnCatAI","BtnCatPerf","BtnCatSystem","BtnCatUI","BtnCatBloat")
foreach ($bName in $sideNames) {
    $window.FindName($bName).Add_Click({
        param($sender, $e)
        foreach ($n in $sideNames) { $b = $window.FindName($n); $b.Background = $bc.ConvertFromString("Transparent"); $b.Foreground = $bc.ConvertFromString("#94A3B8"); $b.BorderThickness = New-Object System.Windows.Thickness(0) }
        $sender.Background = $bc.ConvertFromString("#1E3A8A"); $sender.Foreground = $bc.ConvertFromString("#FFFFFF"); $sender.BorderBrush = $bc.ConvertFromString("#38BDF8"); $sender.BorderThickness = New-Object System.Windows.Thickness(3,0,0,0)
        $script:activeCat = $sender.Tag.ToString(); & $refreshList
    })
}
$txtSearch.Add_TextChanged({ & $refreshList })

$cmbLang.Add_SelectionChanged({
    if ($null -eq $cmbLang.SelectedItem) { return }
    $code = $cmbLang.SelectedItem.Tag.ToString(); $script:currentLang = $code
    $window.FlowDirection = if ($code -eq "ar") { "RightToLeft" } else { "LeftToRight" }
    $txtSubtitle.Text = $langData.Subtitle.$code; $txtHint.Text = $langData.SearchHint.$code; $btnSafe.Content = $langData.BtnSafe.$code; $btnClear.Content = $langData.BtnClear.$code
    $chkRestore.Content = $langData.ChkRestore.$code; $btnRestore.Content = $langData.BtnRestore.$code; $btnApply.Content = $langData.BtnApply.$code; $txtLog.Text = $langData.ReadyLog.$code
    $map = @{ BtnCatAll="CatAll"; BtnCatPrivacy="CatPrivacy"; BtnCatAI="CatAI"; BtnCatPerf="CatPerf"; BtnCatSystem="CatSystem"; BtnCatUI="CatUI"; BtnCatBloat="CatBloat" }
    foreach ($k in $map.Keys) { $window.FindName($k).Content = $langData.($map[$k]).$code }
    foreach ($it in $script:items) { $it.Title = $it.Raw.Title.$code; $it.Description = $it.Raw.Description.$code; $it.StatusText = if ($it.Raw.IsApplied) { $langData.ActiveBadge.$code } else { "" } }
    & $refreshList
})

$btnSafe.Add_Click({ foreach ($i in $script:items) { $i.IsChecked = ($i.Risk -eq "Safe") }; & $refreshList })
$btnClear.Add_Click({ foreach ($i in $script:items) { $i.IsChecked = $false }; & $refreshList })
$btnRestore.Add_Click({
    try {
        $c = Restore-RegistryState -SnapshotPath "$baseDir\Backups\latest_snapshot.json"
        $resMsg = ($langData.LogRestored.($script:currentLang) -f $c)
        $txtLog.AppendText("`r`n$resMsg")
        $savedFile = & $saveDesktopLog "Restore" @("[$(Get-Date -Format 'HH:mm:ss')] $resMsg")
        $txtLog.AppendText("`r`n" + ($langData.LogFileSaved.($script:currentLang) -f $savedFile))
        $txtLog.ScrollToEnd()
        & $syncBadges
    } catch { $txtLog.AppendText("`r`n" + ($langData.LogError.($script:currentLang) -f $_.Exception.Message)); $txtLog.ScrollToEnd() }
})
$btnApply.Add_Click({
    $selected = @($script:items | Where-Object { $_.IsChecked } | ForEach-Object { $_.Raw })
    if ($selected.Count -eq 0) { $txtLog.AppendText("`r`n" + $langData.LogNoSelection.($script:currentLang)); $txtLog.ScrollToEnd(); return }
    $pbProgress.Value = 5
    $sessionLogs = New-Object System.Collections.Generic.List[string]
    $mBefore = Get-SystemMetrics
    $sessionLogs.Add("[$(Get-Date -Format 'HH:mm:ss')] Initial Metrics -> RAM: $($mBefore.UsedGB)/$($mBefore.TotalGB) GB ($($mBefore.Percent)%) | Services: $($mBefore.RunningService)")
    Invoke-WinOptimizerTweaks -SelectedTweaks $selected -CreateRestorePoint:($chkRestore.IsChecked) -Lang $script:currentLang -LangData $langData -OnProgress {
        param($idx, $tot) $pbProgress.Value = [math]::Round(($idx / $tot) * 100); $window.Dispatcher.Invoke([System.Action]{}, [System.Windows.Threading.DispatcherPriority]::Render)
    } -OnLog {
        param($msg)
        $sessionLogs.Add("[$(Get-Date -Format 'HH:mm:ss')] $msg")
        $txtLog.AppendText("`r`n$msg"); $txtLog.ScrollToEnd(); $window.Dispatcher.Invoke([System.Action]{}, [System.Windows.Threading.DispatcherPriority]::Render)
    }
    foreach ($i in $script:items) { $i.IsChecked = $false }
    & $syncBadges
    $m2 = Get-SystemMetrics; $txtMetrics.Text = "RAM: $($m2.UsedGB) / $($m2.TotalGB) GB ($($m2.Percent)%)  |  Services: $($m2.RunningService)"
    $sessionLogs.Add("[$(Get-Date -Format 'HH:mm:ss')] Final Metrics   -> RAM: $($m2.UsedGB)/$($m2.TotalGB) GB ($($m2.Percent)%) | Services: $($m2.RunningService)")
    $savedFile = & $saveDesktopLog "Apply" $sessionLogs.ToArray()
    $txtLog.AppendText("`r`n" + ($langData.LogFileSaved.($script:currentLang) -f $savedFile))
    $txtLog.ScrollToEnd()
})

if (-not $SilentConsole) { & $hideConsole }
$null = $window.ShowDialog()