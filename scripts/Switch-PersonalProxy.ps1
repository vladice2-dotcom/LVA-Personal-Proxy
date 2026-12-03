param([ValidateSet('Switch','Restore')][string]$Action)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Proxy-Mode.ps1')
$snapshot = Join-Path $script:ppRuntime 'windows-proxy-original.json'
if ($Action -eq 'Switch') {
    if (Test-Path -LiteralPath $script:ppSwitch) { return }
    $current = Get-ItemProperty $script:ppInternet
    if ($current.ProxyEnable -or $current.AutoConfigURL) { throw 'Another Windows proxy is active.' }
    if (Test-Path -LiteralPath $snapshot) { throw 'Resolve the previous recovery snapshot before switching.' }
    Invoke-PersonalProxyUtility 'windows_proxy_settings.py' @('save',$snapshot) | Out-Null
    try { [IO.File]::WriteAllText($script:ppSwitch,'{}') }
    catch { Remove-Item -LiteralPath $snapshot; throw }
} elseif (Test-Path -LiteralPath $script:ppSwitch) {
    $current = Get-ItemProperty $script:ppInternet
    if ($current.ProxyEnable -or ($current.AutoConfigURL -and -not (Get-PersonalProxyEnabled))) {
        throw 'A different proxy was configured after activation.'
    }
    Invoke-PersonalProxyUtility 'windows_proxy_settings.py' @('restore',$snapshot) | Out-Null
    Set-ClaudeCodeProxy $false
    Remove-Item -LiteralPath $script:ppSwitch
    Remove-Item -LiteralPath $snapshot
}
