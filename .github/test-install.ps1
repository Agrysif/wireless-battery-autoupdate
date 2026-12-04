$ErrorActionPreference = 'Stop'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{7E0B5C2A-3F4D-4C8E-9B61-2D5A8F1C4E93}_is1'
$run = 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run'
$settings = 'HKEY_CURRENT_USER\Software\WirelessBattery'
$old = Join-Path $PWD 'legacy-1.0.8.1.exe'
$new = Join-Path $PWD "up/dist/WirelessBattery-Setup-$env:VERSION.exe"
$quiet = '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-'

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

if ($env:TEST_MODE -eq 'clean') {
    Install-Checked $new @('/MERGETASKS="!autostart"')
    Assert-Installation $false $false
    exit 0
}

if ($env:TEST_MODE -notin 'legacy-off', 'legacy-on') { throw 'Unknown test mode' }
$autostart = $env:TEST_MODE -eq 'legacy-on'
$task = if ($autostart) { '/MERGETASKS="autostart"' } else { '/MERGETASKS="!autostart"' }
Invoke-WebRequest https://github.com/Agrysif/wireless-battery-autoupdate/releases/download/v1.0.8.1/WirelessBattery-Setup-1.0.8.1.exe -OutFile $old
if ((Get-FileHash $old -Algorithm SHA256).Hash -ne '70ec4e3113f8552b17b6a3e530ba48efc7f5380ff90e3b1b13036ed948803c8d') { throw 'Legacy installer hash mismatch' }
Install-Checked $old @($task)
$legacyDir = (Get-ItemProperty $key).InstallLocation
$legacyExe = Join-Path $legacyDir 'WirelessBattery.exe'
Start-Process $legacyExe
Start-Sleep 4
if (-not (Get-Process WirelessBattery -ErrorAction SilentlyContinue)) { throw 'Legacy app did not start' }
$start = [Microsoft.Win32.Registry]::GetValue($run, 'WirelessBattery', $null)
if (($autostart -and $start -ne ('"' + $legacyExe + '"')) -or (-not $autostart -and $start)) {
    throw "Legacy installation did not set the expected autostart state: $start"
}
[Microsoft.Win32.Registry]::SetValue($settings, 'AutoUpdate', 0, [Microsoft.Win32.RegistryValueKind]::DWord)
function Assert-OptOut {
    if ([Microsoft.Win32.Registry]::GetValue($settings, 'AutoUpdate', -1) -ne 0) { throw 'Opt-out did not persist' }
}
Assert-OptOut
Install-Checked $new @('/TKUPDATE=1', $task)
if ((Get-ItemProperty $key).InstallLocation -ne $legacyDir) { throw 'Legacy install path was not preserved' }
Assert-Installation $autostart $true
Assert-OptOut
$before = (Get-Process BatteryHub).Id
Install-Checked $new @('/TKUPDATE=1', $task)
Assert-Installation $autostart $true
Assert-OptOut
if ((Get-Process BatteryHub).Id -eq $before) { throw 'Running copy was not replaced' }
