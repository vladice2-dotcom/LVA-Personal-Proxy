param([ValidateSet('Tray','TraySmoke','TrayAutostart','Restore','Check')][string]$Action='Tray')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SingBox.ps1')
switch ($Action) {
    'Tray' { & (Join-Path $PSScriptRoot 'Personal-Proxy-Tray.ps1') }
    'TraySmoke' { & (Join-Path $PSScriptRoot 'Personal-Proxy-Tray.ps1') -Smoke }
    'TrayAutostart' { Register-SingBoxTray $PSCommandPath }
    'Restore' { & (Join-Path $PSScriptRoot 'Switch-PersonalProxy.ps1') -Action Restore }
    'Check' { Test-SingBoxConnection }
}
