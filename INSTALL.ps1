param([string]$Server,
      [ValidateRange(1,65535)][int]$Port=22,
      [string]$SshUser,
      [string]$HostKey,
      [string]$IdentityFile,
      [string]$Profiles='openai,youtube',
      [switch]$EmptyProfiles,
      [switch]$NoAutostart,
      [switch]$ValidateOnly,
      [switch]$Update,
      [switch]$StageOnly)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'scripts/SingBox.ps1')
if (-not [Environment]::Is64BitOperatingSystem -or [Environment]::OSVersion.Version.Build -lt 10240) { throw 'Windows 10 or 11 x64 required.' }
if (-not $Update) {
if ($Server -notmatch '^(?=.{1,253}$)[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])?$') { throw 'Enter a DNS name or IPv4 address.' }
if ($SshUser -notmatch '^[a-zA-Z0-9_.-]{1,64}$') { throw 'Invalid SSH username.' }
if ($HostKey -notmatch '^ssh-ed25519 [A-Za-z0-9+/]+={0,2}$') { throw 'Enter the verified full ssh-ed25519 host public key.' }
$decoded=[Convert]::FromBase64String(($HostKey -split ' ')[1])
if ($decoded.Length -ne 51 -or [Text.Encoding]::ASCII.GetString($decoded,4,11) -ne 'ssh-ed25519') { throw 'Invalid Ed25519 host key.' }
$identity=(Resolve-Path -LiteralPath $IdentityFile).Path
if (-not (Test-Path -LiteralPath $identity -PathType Leaf)) { throw 'SSH private key file missing.' }
$config=[ordered]@{
    log=@{level='warn';timestamp=$true;output=(Join-Path $script:lvaHome 'sing-box.log')}
    inbounds=@(@{type='mixed';tag='local';listen='127.0.0.1';listen_port=29881;set_system_proxy=$false})
    outbounds=@(@{type='ssh';tag='ssh';server=$Server;server_port=$Port;user=$SshUser;private_key_path=$identity;host_key=@($HostKey);host_key_algorithms=@('ssh-ed25519')})
    route=@{final='ssh'}
}
if ($ValidateOnly) { $config | ConvertTo-Json -Depth 6; return }
}
$required = @{
    'Microsoft.PowerShell.Utility' = @('Get-FileHash')
    'NetTCPIP' = @('Get-NetTCPConnection')
    'ScheduledTasks' = @('Get-ScheduledTask')
}
if (-not $script:lvaPortable) {
    $required.ScheduledTasks += @('New-ScheduledTaskAction','New-ScheduledTaskTrigger','New-ScheduledTaskPrincipal',
        'New-ScheduledTaskSettingsSet','Register-ScheduledTask','Start-ScheduledTask','Stop-ScheduledTask')
}
foreach ($module in $required.Keys) {
    try { Import-Module -Name (Join-Path $PSHOME "Modules/$module") -ErrorAction Stop }
    catch { throw "Required Windows PowerShell module is unavailable: $module" }
    foreach ($command in $required[$module]) {
        if (-not (Get-Command "$module\$command" -ErrorAction SilentlyContinue)) {
            throw "Required Windows PowerShell command is unavailable: $command"
        }
    }
}
$selected=@(if(-not $EmptyProfiles) { $Profiles.Split(',') | Where-Object { $_ } })
if (@($selected | Where-Object { $_ -cnotin 'openai','youtube','antigravity','claude','telegram' }).Count) { throw 'Unknown routing profile.' }
$runtime=$script:lvaHome
$owned=Test-Path -LiteralPath $script:singMarker -PathType Leaf
if($Update -ne $owned){throw 'Use the matching clean installation or update option.'}
$transport=Join-Path $PSScriptRoot 'transport/sing-box.exe'
if ((Get-FileHash -LiteralPath $transport).Hash -ne '314EF85CEFF7A847C8C44D99CBFABFB906B1C00E227655AD38B1DBBB2AA563A3') { throw 'Bundled sing-box checksum mismatch.' }
$bundled=Join-Path $PSScriptRoot 'runtime'
& (Join-Path $bundled 'python.exe') -I -B -c "import ctypes, tomllib, psutil; assert psutil.__version__ == '7.2.2'"
if ($LASTEXITCODE) { throw 'Bundled runtime integrity check failed.' }
if (-not $StageOnly -and -not $owned -and (Get-NetTCPConnection -State Listen -LocalPort 29881,29885 -ErrorAction SilentlyContinue)) {
    throw 'A required loopback port is in use.'
}
if ($Update) {
    $current=Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    if (-not $StageOnly -and $current.AutoConfigURL -match '^http://127\.0\.0\.1:29885/') { throw 'Turn off LVA routing in the existing tray before updating.' }
    $marker=Get-Content -LiteralPath $script:singMarker -Raw -Encoding UTF8 | ConvertFrom-Json
    if ((Get-FileHash -LiteralPath $script:singConfig).Hash -ne $marker.configSha256 -or
        (Get-FileHash -LiteralPath $script:singExe).Hash -ne $marker.sha256 -or
        $marker.sha256 -ne (Get-FileHash -LiteralPath $transport).Hash) { throw 'The existing installation failed its integrity check.' }
}
$task=if(-not $StageOnly -and -not $script:lvaPortable) { Get-ScheduledTask -TaskName $script:singTask -ErrorAction SilentlyContinue }
$launcher=Join-Path $runtime 'scripts/Personal-Proxy.ps1'
$customTask=$task -and -not (Test-TrayTaskAction $task)
if ($task) {
    $account=[Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $Update -or $task.Principal.UserId -notin $account.Name,$account.User.Value -or
        $task.Principal.RunLevel -ne 'Limited' -or $task.Principal.LogonType -ne 'Interactive' -or
        @($task.Actions).Count -ne 1) { throw 'Unexpected task owner or principal. Original registration preserved.' }
}
if ($customTask) {
    Add-Type -AssemblyName System.Windows.Forms
    $message="Задача LVA использует локальный запускатель $($task.Actions.Execute). Сохранить резервную копию задачи и ярлыка и заменить действие штатным запускателем LVA?"
    if ([Windows.Forms.MessageBox]::Show($message,'LVA Personal Proxy','YesNo','Question','Button2') -ne 'Yes') { throw 'Task migration cancelled.' }
}
$taskWasRunning=$task.State -eq 'Running'
$tmp=Join-Path $runtime ('stage-'+[guid]::NewGuid().ToString('N'))
$previous=Join-Path $tmp 'previous'
[void][IO.Directory]::CreateDirectory($previous)
$moved=[Collections.Generic.List[string]]::new()
$installed=[Collections.Generic.List[string]]::new()
$retainStage=$false
$integrationStarted=$false
$shortcutPath=Join-Path ([Environment]::GetFolderPath('Programs')) 'LVA Personal Proxy.lnk'
if ($task) { $taskXml=Export-ScheduledTask -TaskName $script:singTask -TaskPath '\' }
if ($customTask) {
    $recovery=Join-Path $runtime ('startup-backup-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($recovery)
    [IO.File]::WriteAllText((Join-Path $recovery 'task.xml'),$taskXml,[Text.Encoding]::Unicode)
    if(Test-Path -LiteralPath $shortcutPath){Copy-Item -LiteralPath $shortcutPath -Destination (Join-Path $recovery 'startup.lnk')}
}
$createdFiles=@('install.json','routes.json','config.json','sing-box.exe') | Where-Object { -not (Test-Path -LiteralPath (Join-Path $runtime $_)) }
try {
    foreach($part in 'scripts','runtime','LICENSE','THIRD_PARTY_NOTICES.md','transport','licenses') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $part) -Destination (Join-Path $tmp $part) -Recurse
    }
    if ($taskWasRunning -and -not $StageOnly) { Stop-ScheduledTask -InputObject $task }
    foreach($part in 'scripts','runtime','LICENSE','THIRD_PARTY_NOTICES.md','transport','licenses') {
        $destination=Join-Path $runtime $part
        if (Test-Path -LiteralPath $destination) {
            Move-Item -LiteralPath $destination -Destination (Join-Path $previous $part)
            $moved.Add($part)
        }
        Move-Item -LiteralPath (Join-Path $tmp $part) -Destination $destination
        $installed.Add($part)
    }
    if (-not $Update) {
        $prepared=Join-Path $tmp 'prepared.json'
        [IO.File]::WriteAllText($prepared,($config | ConvertTo-Json -Depth 6))
        & (Join-Path $runtime 'scripts/Install-SingBox.ps1') -SourceExe $transport -SourceConfig $prepared | Out-Null
    }
    $routing=Join-Path $runtime 'routes.json'
    if (-not (Test-Path -LiteralPath $routing)) {
        $routes=[ordered]@{}
        foreach($profile in 'openai','youtube','antigravity','claude','telegram') { $routes[$profile]=$profile -cin $selected }
        [IO.File]::WriteAllText($routing,($routes | ConvertTo-Json -Compress))
    }
    if (-not $StageOnly) {
        if (-not $script:lvaPortable) {
            $savedShortcut=Join-Path $previous 'startup.lnk'
            if (Test-Path -LiteralPath $shortcutPath) { Copy-Item -LiteralPath $shortcutPath -Destination $savedShortcut }
            $integrationStarted=$true
            $shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
            $shortcut.TargetPath=$script:trayHost
            $shortcut.Arguments=''
            $shortcut.WorkingDirectory=$runtime
            $shortcut.Save()
        }
        if ($customTask -or ($task -and $task.State -eq 'Disabled' -and $task.Actions.Execute -ne $script:trayHost)) {
            Set-ScheduledTask -TaskName $script:singTask -TaskPath '\' -Action (New-ScheduledTaskAction -Execute $script:trayHost) | Out-Null
            if ($task.State -eq 'Disabled') { Disable-ScheduledTask -TaskName $script:singTask -TaskPath '\' | Out-Null }
        }
        if (-not $script:lvaPortable -and (($task -and $task.State -ne 'Disabled') -or (-not $task -and -not $NoAutostart))) {
            & $launcher -Action TrayAutostart
        } else {
            Start-Process -FilePath $script:trayHost -WindowStyle Hidden
        }
    }
} catch {
    $retainStage=$true
    foreach($part in $installed) { Move-Item -LiteralPath (Join-Path $runtime $part) -Destination (Join-Path $tmp $part) }
    foreach($part in $moved) { Move-Item -LiteralPath (Join-Path $previous $part) -Destination (Join-Path $runtime $part) }
    foreach($part in $createdFiles) { [IO.File]::Delete((Join-Path $runtime $part)) }
    if ($integrationStarted) {
        if (Test-Path -LiteralPath $savedShortcut) { Copy-Item -LiteralPath $savedShortcut -Destination $shortcutPath -Force }
        else { [IO.File]::Delete($shortcutPath) }
        if ($taskXml) { Register-ScheduledTask -TaskName $script:singTask -TaskPath '\' -Xml $taskXml -Force | Out-Null }
        elseif ($createdTask=Get-ScheduledTask -TaskName $script:singTask -TaskPath '\' -ErrorAction SilentlyContinue) {
            if(Test-TrayTaskAction $createdTask) { Unregister-ScheduledTask -InputObject $createdTask -Confirm:$false }
        }
    }
    if ($taskWasRunning -and -not $StageOnly) { Start-ScheduledTask -TaskName $script:singTask }
    $retainStage=$false
    throw
} finally {
    $verified=(Get-Item -LiteralPath $tmp).FullName
    if (-not $retainStage -and $verified -eq $tmp) { Remove-Item -LiteralPath $verified -Recurse -Force }
}
if ($StageOnly) { return }
'Installed. Select Enable in the tray after reviewing the active Windows proxy.'
