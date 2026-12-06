$ErrorActionPreference='Stop'
$runtime=Join-Path $env:LOCALAPPDATA 'LVA-Personal-Proxy'
$scripts=Join-Path $runtime 'scripts'
if (-not (Test-Path -LiteralPath (Join-Path $runtime 'install.json'))) { return }
& (Join-Path $scripts 'Switch-PersonalProxy.ps1') -Action Restore
. (Join-Path $scripts 'SingBox.ps1')
$task=Get-ScheduledTask -TaskName $script:singTask -TaskPath '\' -ErrorAction SilentlyContinue
if($task) {
    $launcher=Join-Path $scripts 'Personal-Proxy.ps1'
    if(-not (Test-TrayTaskAction $task)) { throw 'Unexpected task owner.' }
    Stop-ScheduledTask -InputObject $task
    Unregister-ScheduledTask -InputObject $task -Confirm:$false
}
foreach($listener in (Get-NetTCPConnection -LocalPort 29881 -State Listen -ErrorAction SilentlyContinue)) {
    $process=Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
    if(Test-SingBoxCommand $process $script:singExe $script:singConfig) {
        Stop-Process -Id $process.ProcessId -ErrorAction Stop
    } else { throw 'Unexpected listener. Installation marker retained.' }
}
Remove-Item -LiteralPath (Join-Path $runtime 'install.json')
'Removed the active registration. Local config and logs were retained.'
