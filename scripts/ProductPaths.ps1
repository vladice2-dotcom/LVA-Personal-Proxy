$script:lvaPortable = [bool]$env:LVA_PORTABLE_HOME
$script:lvaHome = if ($script:lvaPortable) {
    [IO.Path]::GetFullPath($env:LVA_PORTABLE_HOME)
} else {
    Join-Path $env:LOCALAPPDATA 'LVA-Personal-Proxy'
}
$script:lvaShell = Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
$script:lvaPython = Join-Path $script:lvaHome 'runtime/python.exe'
