function Get-SystemMetrics {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1); $freeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $usedGB = [math]::Round($totalGB - $freeGB, 1); $percent = [math]::Round(($usedGB / $totalGB) * 100, 0)
    $runningSvc = (Get-Service | Where-Object { $_.Status -eq 'Running' }).Count
    return [PSCustomObject]@{ TotalGB = $totalGB; UsedGB = $usedGB; Percent = $percent; RunningService = $runningSvc }
}

function Get-WinOptimizerTweaks {
    param([string]$ConfigPath = "$PSScriptRoot\..\Config\tweaks.json")
    $raw = Get-Content -Path $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($t in $raw.Tweaks) {
        $applied = $false
        if ($t.Registry.Count -gt 0) {
            $first = $t.Registry[0]
            if (Test-Path $first.Path) {
                if ($first.Name -eq "(default)") {
                    $val = (Get-Item -Path $first.Path -ErrorAction SilentlyContinue).GetValue("")
                    if ($null -ne $val -and "$val" -eq "$($first.Value)") { $applied = $true }
                } else {
                    $prop = Get-ItemProperty -Path $first.Path -Name $first.Name -ErrorAction SilentlyContinue
                    if ($null -ne $prop -and "$($prop.($first.Name))" -eq "$($first.Value)") { $applied = $true }
                }
            }
        } elseif ($t.Services.Count -gt 0) {
            $svc = Get-Service -Name $t.Services[0].Name -ErrorAction SilentlyContinue
            if ($null -ne $svc -and $svc.StartType.ToString() -eq $t.Services[0].StartupType) { $applied = $true }
        } elseif ($t.Id -eq "ultimate_performance_plan") {
            if (((powercfg /getactivescheme) -join " ") -match "Ultimate Performance|Nihai Performans") { $applied = $true }
        } elseif ($t.Appx.Count -gt 0) {
            $foundAny = $false
            foreach ($app in $t.Appx) { if (Get-AppxPackage -Name "*$app*" -AllUsers -ErrorAction SilentlyContinue) { $foundAny = $true; break } }
            if (-not $foundAny) { $applied = $true }
        }
        $t | Add-Member -NotePropertyName "IsApplied" -NotePropertyValue $applied -Force
    }
    return $raw.Tweaks
}

function Invoke-WinOptimizerTweaks {
    param([Parameter(Mandatory = $true)][array]$SelectedTweaks, [switch]$CreateRestorePoint, [scriptblock]$OnLog, [scriptblock]$OnProgress, [string]$Lang = "en", $LangData = $null)
    $writeLog = { param([string]$Msg) if ($null -ne $OnLog) { & $OnLog $Msg } else { Write-Host $Msg -ForegroundColor Cyan } }
    $fmt = { param([string]$Key, [string]$Arg = "", [string]$Fallback = "") $tpl = if ($null -ne $LangData -and $LangData.$Key.$Lang) { $LangData.$Key.$Lang } else { $Fallback }; if ($Arg -ne "") { return ($tpl -f $Arg) } else { return $tpl } }
    if ($CreateRestorePoint) { & $writeLog (& $fmt "LogRestorePoint" "" "Creating System Restore Point..."); $rp = New-WinOptimizerRestorePoint; & $writeLog $rp.Message }
    $regTargets = @(); $svcTargets = @()
    foreach ($t in $SelectedTweaks) {
        foreach ($r in $t.Registry) { $regTargets += [PSCustomObject]@{ Path = $r.Path; Name = $r.Name } }
        foreach ($s in $t.Services) { $svcTargets += $s.Name }
    }
    if ($regTargets.Count -gt 0 -or $svcTargets.Count -gt 0) {
        $snap = Backup-RegistryState -Targets $regTargets -ServiceTargets $svcTargets
        & $writeLog (& $fmt "LogBackupSaved" (Split-Path $snap -Leaf) "Registry backup saved: {0}")
    }
    $restartExplorer = $false; $idx = 0; $total = $SelectedTweaks.Count
    foreach ($t in $SelectedTweaks) {
        $idx++; if ($null -ne $OnProgress) { & $OnProgress $idx $total }
        $tName = if ($t.Title.$Lang) { $t.Title.$Lang } else { $t.Title.en }
        & $writeLog (& $fmt "LogApplying" $tName "Applying: {0}")
        if ($t.Category -eq "UI") { $restartExplorer = $true }
        foreach ($r in $t.Registry) {
            if (-not (Test-Path $r.Path)) { New-Item -Path $r.Path -Force | Out-Null }
            if ($r.Name -eq "(default)") { Set-Item -Path $r.Path -Value $r.Value -Force -ErrorAction SilentlyContinue }
            else { New-ItemProperty -Path $r.Path -Name $r.Name -Value $r.Value -PropertyType $r.Type -Force -ErrorAction SilentlyContinue | Out-Null }
        }
        foreach ($s in $t.Services) { Set-Service -Name $s.Name -StartupType $s.StartupType -ErrorAction SilentlyContinue; if ($s.StartupType -eq "Disabled") { Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue } }
        foreach ($app in $t.Appx) {
            Get-AppxPackage -Name "*$app*" -AllUsers -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue
            Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*$app*" } | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null
        }
        if ($t.Id -eq "ultimate_performance_plan") {
            $out = (powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61) -join " "
            if ($out -match "([a-f0-9\-]{36})") { powercfg -setactive $matches[1] | Out-Null }
        } elseif (-not [string]::IsNullOrWhiteSpace($t.Command)) {
            Start-Process cmd.exe -ArgumentList "/c $($t.Command)" -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
        }
    }
    if ($restartExplorer) { & $writeLog (& $fmt "LogExplorer" "" "Restarting Windows Explorer for UI changes..."); Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue }
    & $writeLog (& $fmt "LogDone" "$total" "Completed ({0} tweaks applied).")
}
