$ErrorActionPreference = 'Stop'
$package = Get-AppxPackage -Name OpenAI.Codex | Select-Object -First 1
if (-not $package) { throw 'OpenAI.Codex MSIX package not found. Use Windows PowerShell 5.1.' }
$aumid = "$($package.PackageFamilyName)!App"
if (-not (Get-StartApps | Where-Object AppID -eq $aumid)) { throw 'The Desktop application is not registered.' }
Start-Process -FilePath "$env:WINDIR\explorer.exe" -ArgumentList "shell:AppsFolder\$aumid" -WindowStyle Hidden
