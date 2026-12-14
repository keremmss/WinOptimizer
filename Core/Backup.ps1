function New-WinOptimizerRestorePoint {
    param([string]$Description = "WinOptimizer Backup")
    try {
        $srKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
        if (Test-Path $srKey) { Set-ItemProperty -Path $srKey -Name "SystemRestorePointCreationFrequency" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue }
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description $Description -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        return @{ Success = $true; Message = "System Restore Point created." }
    } catch { return @{ Success = $false; Message = "Restore point skipped: $($_.Exception.Message)" } }
}

function Backup-RegistryState {
    param([array]$Targets = @(), [array]$ServiceTargets = @(), [string]$BackupDir = "$PSScriptRoot\..\Backups")
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force -ErrorAction SilentlyContinue | Out-Null }
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"; $snapPath = Join-Path $BackupDir "snapshot_$ts.json"; $latestPath = Join-Path $BackupDir "latest_snapshot.json"; $basePath = Join-Path $BackupDir "baseline_backup.json"
    $records = @(foreach ($item in $Targets) {
        $exists = $false; $valData = $null; $valKind = "DWord"
        if (Test-Path $item.Path) {
            if ($item.Name -eq "(default)") {
                $v = (Get-Item -Path $item.Path -ErrorAction SilentlyContinue).GetValue("")
                if ($null -ne $v) { $exists = $true; $valData = $v; $valKind = "String" }
            } else {
                $prop = Get-ItemProperty -Path $item.Path -Name $item.Name -ErrorAction SilentlyContinue
                if ($null -ne $prop) { $exists = $true; $valData = $prop.($item.Name); try { $valKind = (Get-Item -Path $item.Path).GetValueKind($item.Name).ToString() } catch { $valKind = "DWord" } }
            }
        }
        [PSCustomObject]@{ Path = $item.Path; Name = $item.Name; Exists = $exists; Value = $valData; Kind = $valKind }
    })
    $svcRecords = @(foreach ($sName in ($ServiceTargets | Select-Object -Unique)) {
        $svc = Get-Service -Name $sName -ErrorAction SilentlyContinue
        if ($null -ne $svc) { [PSCustomObject]@{ Name = $sName; StartType = $svc.StartType.ToString(); Status = $svc.Status.ToString() } }
    })
    $json = [PSCustomObject]@{ CreatedAt = (Get-Date).ToString("o"); Items = $records; Services = $svcRecords } | ConvertTo-Json -Depth 5
    $json | Set-Content -Path $snapPath -Encoding UTF8; $json | Set-Content -Path $latestPath -Encoding UTF8
    $baseData = if (Test-Path $basePath) { Get-Content $basePath -Raw -Encoding UTF8 | ConvertFrom-Json } else { [PSCustomObject]@{ Items = @(); Services = @() } }
    $bItems = @($baseData.Items); $bSvcs = @($baseData.Services)
    foreach ($rec in $records) { if (-not ($bItems | Where-Object { $_.Path -eq $rec.Path -and $_.Name -eq $rec.Name })) { $bItems += $rec } }
    foreach ($sr in $svcRecords) { if (-not ($bSvcs | Where-Object { $_.Name -eq $sr.Name })) { $bSvcs += $sr } }
    [PSCustomObject]@{ Items = $bItems; Services = $bSvcs } | ConvertTo-Json -Depth 5 | Set-Content -Path $basePath -Encoding UTF8
    return $snapPath
}

function Restore-RegistryState {
    param([string]$SnapshotPath = "$PSScriptRoot\..\Backups\latest_snapshot.json")
    if (-not (Test-Path $SnapshotPath)) { throw "Backup not found: $SnapshotPath" }
    $payload = Get-Content -Path $SnapshotPath -Raw -Encoding UTF8 | ConvertFrom-Json; $count = 0
    foreach ($entry in $payload.Items) {
        if ($entry.Exists -eq $true) {
            if (-not (Test-Path $entry.Path)) { New-Item -Path $entry.Path -Force -ErrorAction SilentlyContinue | Out-Null }
            if ($entry.Name -eq "(default)") { Set-Item -Path $entry.Path -Value $entry.Value -Force -ErrorAction SilentlyContinue }
            else { New-ItemProperty -Path $entry.Path -Name $entry.Name -Value $entry.Value -PropertyType $(if ($entry.Kind -and $entry.Kind -ne "Unknown") { $entry.Kind } else { "DWord" }) -Force -ErrorAction SilentlyContinue | Out-Null }
        } elseif (Test-Path $entry.Path) {
            if ($entry.Name -eq "(default)") { Remove-Item -Path ($entry.Path -replace '\\InprocServer32$','') -Recurse -Force -ErrorAction SilentlyContinue }
            else { Remove-ItemProperty -Path $entry.Path -Name $entry.Name -ErrorAction SilentlyContinue }
        }
        $count++
    }
    foreach ($s in $payload.Services) {
        if ($s.StartType) { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction SilentlyContinue }
        if ($s.Status -eq "Running") { Start-Service -Name $s.Name -ErrorAction SilentlyContinue }
        $count++
    }
    return $count
}

