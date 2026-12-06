param([string]$Payload,[string]$Fixture,[switch]$DesktopEntries)
$ErrorActionPreference='Stop'
$directory=Join-Path (Split-Path -Parent $Fixture) 'host-check'
$scripts=Join-Path $directory 'scripts'
[void][IO.Directory]::CreateDirectory($scripts)
$hostExe=Join-Path $scripts 'LVA-Tray.exe'
Copy-Item -LiteralPath (Join-Path $Payload 'scripts/LVA-Tray.exe') -Destination $hostExe
$probe=Join-Path $scripts 'Personal-Proxy.ps1'
[IO.File]::WriteAllText($probe,@'
param($Action)
$ErrorActionPreference='Stop'
Add-Type -Name ConsoleProbe -Namespace Test -MemberDefinition '[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();'
if ([Test.ConsoleProbe]::GetConsoleWindow() -ne [IntPtr]::Zero) { exit 21 }
if ($Action -ne 'Tray' -or -not (Get-Command Get-FileHash)) { exit 22 }
$marker=Join-Path $PSScriptRoot 'first.txt'
if (-not [IO.File]::Exists($marker)) {
    [IO.File]::WriteAllText($marker,'first')
    [Environment]::Exit(-1073741510)
}
exit 0
'@)
$start=[Diagnostics.ProcessStartInfo]::new($hostExe)
$start.UseShellExecute=$false
$start.EnvironmentVariables['PSModulePath']=Join-Path $directory 'missing-modules'
$hostProcess=[Diagnostics.Process]::Start($start)
try {
    if (-not $hostProcess.WaitForExit(45000)) { $hostProcess.Kill(); throw 'Tray recovery timed out.' }
    if($hostProcess.ExitCode){throw "Tray launcher failed: $($hostProcess.ExitCode)"}
    $log=[IO.File]::ReadAllText((Join-Path $directory 'tray-startup.log'))
    if($log -notmatch 'exit=0xC000013A' -or $log -notmatch 'exit=0x00000000' -or
        [regex]::Matches($log,'starting attempt=').Count -ne 2 -or
        (Test-Path -LiteralPath (Join-Path $directory 'tray-running.flag'))) { throw 'Unexpected tray restart history.' }
} finally { $hostProcess.Dispose() }
'PASS: packaged windowless host, isolated module resolution, 0xC000013A retry and clean exit'
if ($DesktopEntries) {
    $logPath=Join-Path $directory 'tray-startup.log'
    $link=Join-Path $directory 'LVA.lnk'
    $shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut($link)
    $shortcut.TargetPath=$hostExe
    $shortcut.Save()
    Start-Process -FilePath $link -Wait
    $taskName='LVA-Tray-Test-'+[guid]::NewGuid().ToString('N')
    $principal=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value) -LogonType Interactive -RunLevel Limited
    $action=New-ScheduledTaskAction -Execute $hostExe
    Register-ScheduledTask -TaskName $taskName -Principal $principal -Action $action | Out-Null
    try {
        Start-ScheduledTask -TaskName $taskName
        $deadline=[datetime]::UtcNow.AddSeconds(35)
        do {
            Start-Sleep -Milliseconds 250
            $count=[regex]::Matches([IO.File]::ReadAllText($logPath),'exit=0x00000000').Count
        } until ($count -ge 3 -or [datetime]::UtcNow -gt $deadline)
        if ($count -ne 3) { throw 'Expected normal exits from the initial run, shortcut and task.' }
    } finally { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false }
    'PASS: actual Windows shortcut and interactive scheduled task'
}
