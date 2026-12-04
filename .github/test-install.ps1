$ErrorActionPreference = 'Stop'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{7E0B5C2A-3F4D-4C8E-9B61-2D5A8F1C4E93}_is1'
$run = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run'
$settings = 'HKCU:\Software\WirelessBattery'
$old = Join-Path $PWD 'legacy-1.0.8.1.exe'
$new = Join-Path $PWD "up/dist/WirelessBattery-Setup-$env:VERSION.exe"
$quiet = '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-'
Invoke-WebRequest https://github.com/Agrysif/wireless-battery-autoupdate/releases/download/v1.0.8.1/WirelessBattery-Setup-1.0.8.1.exe -OutFile $old
if ((Get-FileHash $old -Algorithm SHA256).Hash -ne '70ec4e3113f8552b17b6a3e530ba48efc7f5380ff90e3b1b13036ed948803c8d') { throw 'Legacy installer hash mismatch' }

function Install-Checked($file, $flags) {
    $p = Start-Process $file -ArgumentList ($quiet + $flags) -PassThru
    if (-not $p.WaitForExit(90000)) { $p.Kill(); throw "Timed out: $file" }
    if ($p.ExitCode -ne 0) { throw "$file exited $($p.ExitCode)" }
}

function Assert-Installation([bool]$autostart, [bool]$mustRelaunch) {
    $loc = (Get-ItemProperty $key).InstallLocation
    $exe = Join-Path $loc 'BatteryHub.exe'
    if (-not (Test-Path $exe) -or -not (Test-Path (Join-Path $loc 'TK_MODIFICATIONS.txt'))) {
        throw 'New app or license notice missing'
    }
    if ((Test-Path (Join-Path $loc 'WirelessBattery.exe')) -or (Get-Process WirelessBattery -ErrorAction SilentlyContinue)) {
        throw 'Legacy executable or process remains'
    }
    $start = [Microsoft.Win32.Registry]::GetValue($run, 'WirelessBattery', $null)
    if (($autostart -and $start -ne ('"' + $exe + '"')) -or (-not $autostart -and $start)) {
        throw "Unexpected autostart target: $start"
    }
    Write-Host "Installation in $loc; expected autostart=$autostart; expected relaunch=$mustRelaunch."
    if ($mustRelaunch) {
        Start-Sleep 4
        if (-not (Get-Process BatteryHub -ErrorAction SilentlyContinue | Where-Object Path -eq $exe)) {
            throw 'App did not relaunch following silent update'
        }
    }
}

function Clear-Installation {
    $loc = (Get-ItemProperty $key).InstallLocation
    $uninstaller = Get-ChildItem $loc -Filter 'unins*.exe' | Select-Object -First 1
    if (-not $uninstaller) { throw 'Uninstaller missing' }
    Install-Checked $uninstaller.FullName @()
}

Install-Checked $new @('/MERGETASKS="!autostart"')
Assert-Installation $false $false
Clear-Installation
foreach ($autostart in $false, $true) {
    $task = if ($autostart) { '/MERGETASKS="autostart"' } else { '/MERGETASKS="!autostart"' }
    Install-Checked $old @($task)
    $legacyDir = (Get-ItemProperty $key).InstallLocation
    New-Item $settings -Force | Out-Null
    New-ItemProperty $settings -Name AutoUpdate -PropertyType DWord -Value 0 -Force | Out-Null
    Start-Process (Join-Path $legacyDir 'WirelessBattery.exe')
    Start-Sleep 4
    if (-not (Get-Process WirelessBattery -ErrorAction SilentlyContinue)) { throw 'Legacy app did not start' }
    Install-Checked $new @('/TKUPDATE=1', $task)
    if ((Get-ItemProperty $key).InstallLocation -ne $legacyDir) { throw 'Legacy install path was not preserved' }
    Assert-Installation $autostart $true
    if ((Get-ItemPropertyValue $settings -Name AutoUpdate) -ne 0) { throw 'Opt-out did not persist' }
    $before = (Get-Process BatteryHub).Id
    Install-Checked $new @('/TKUPDATE=1', $task)
    Assert-Installation $autostart $true
    if ((Get-Process BatteryHub).Id -eq $before) { throw 'Running copy was not replaced' }
    Clear-Installation
}
