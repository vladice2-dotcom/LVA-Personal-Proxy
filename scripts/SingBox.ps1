. (Join-Path $PSScriptRoot 'ProductPaths.ps1')
$script:singDirectory = $script:lvaHome
$script:singTask = 'LVA-Personal-Proxy-' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$script:singPort = 29881
$script:singExe = Join-Path $script:singDirectory 'sing-box.exe'
$script:singConfig = Join-Path $script:singDirectory 'config.json'
$script:singMarker = Join-Path $script:singDirectory 'install.json'
$script:singOwner = $null
$script:singLastEvent = $null

function Set-SingEvent([string]$Event) {
    if ($script:singLastEvent -eq $Event) { return }
    $script:singLastEvent = $Event
    ('{0:o} {1}' -f [datetime]::UtcNow,$Event) |
        Add-Content -LiteralPath (Join-Path $script:singDirectory 'lifecycle.log') -Encoding UTF8
}

function Test-SingBoxCommand($Process,[string]$Exe,[string]$Config) {
    $expected = '"{0}" run -c "{1}"' -f $Exe,$Config
    $Process.ExecutablePath -eq $Exe -and ([string]$Process.CommandLine).TrimEnd([char[]]@(32,9)) -ceq $expected
}

function Update-SingBox {
    if (-not (Test-Path -LiteralPath $script:singMarker -PathType Leaf)) { return 'Not installed' }
    $listener = @(Get-NetTCPConnection -State Listen -LocalPort $script:singPort -ErrorAction SilentlyContinue)
    if ($listener.Count) {
        if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1') { return 'Port occupied' }
        $processId = $listener[0].OwningProcess
        if ($script:singOwner -and $script:singOwner.Id -eq $processId -and -not $script:singOwner.HasExited) {
            return "Listening on $script:singPort"
        }
        $state = Get-Content -LiteralPath $script:singMarker -Raw -Encoding UTF8 | ConvertFrom-Json
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$processId"
        $owner = Get-Process -Id $processId
        $pairs = @(@{exe=$script:singExe;config=$script:singConfig})
        if ($state.adoption) { $pairs += $state.adoption }
        foreach ($pair in $pairs) {
            if (-not (Test-SingBoxCommand $process $pair.exe $pair.config)) { continue }
            $started = $owner.StartTime.ToUniversalTime()
            if ($pair.processId -and ($pair.processId -ne $processId -or $pair.startTicks -ne [string]$started.Ticks)) { continue }
            if ((Get-FileHash -LiteralPath $pair.exe).Hash -ne $state.sha256 -or
                (Get-FileHash -LiteralPath $pair.config).Hash -ne $state.configSha256 -or
                (Get-Item -LiteralPath $pair.config).LastWriteTimeUtc -gt $started) { continue }
            if ($script:singOwner) { $script:singOwner.Dispose() }
            $script:singOwner = $owner
            Set-SingEvent "listener-ready pid=$processId"
            return "Listening on $script:singPort"
        }
        $owner.Dispose()
        Set-SingEvent 'port-occupied'
        return 'Port occupied'
    }
    if ($script:singOwner) {
        if (-not $script:singOwner.HasExited) { return 'Starting' }
        Set-SingEvent "child-exited pid=$($script:singOwner.Id)"
        $script:singOwner.Dispose()
        $script:singOwner = $null
    }
    $state = Get-Content -LiteralPath $script:singMarker -Raw -Encoding UTF8 | ConvertFrom-Json
    if ((Get-FileHash -LiteralPath $script:singExe).Hash -ne $state.sha256 -or
        (Get-FileHash -LiteralPath $script:singConfig).Hash -ne $state.configSha256) {
        throw 'Managed sing-box file integrity check failed.'
    }
    $start = @{
        FilePath=$script:singExe; ArgumentList=('run -c "' + $script:singConfig + '"')
        WindowStyle='Hidden'; PassThru=$true
        RedirectStandardError=(Join-Path $script:singDirectory 'sing-box.log')
    }
    $script:singOwner = Start-Process @start
    Set-SingEvent "child-started pid=$($script:singOwner.Id)"
    'Starting'
}

function Get-SingBoxStatus {
    $listener = @(Get-NetTCPConnection -State Listen -LocalPort $script:singPort -ErrorAction SilentlyContinue)
    $task = Get-ScheduledTask -TaskName $script:singTask -TaskPath '\' -ErrorAction SilentlyContinue
    [pscustomobject]@{
        Installed = (Test-Path -LiteralPath $script:singMarker -PathType Leaf)
        Listener = ($listener | ForEach-Object { "$($_.LocalAddress):$($_.LocalPort)" }) -join ', '
        ListenerPid = ($listener.OwningProcess -join ', ')
        AutoStart = [bool]($task -and $task.State -ne 'Disabled')
        TaskState = $task.State
        Logs = $script:singDirectory
    }
}

function Test-SingBoxConnection {
    $curl = Join-Path $env:WINDIR 'System32\curl.exe'
    $arguments = '-q','--noproxy','none.invalid','--silent','--show-error','--max-time','12',
        '--proxy',"http://127.0.0.1:$script:singPort",'--output','NUL','--write-out','%{http_code} %{ssl_verify_result}',
        'https://httpbingo.org/get'
    $result = & $curl @arguments
    if ($LASTEXITCODE -or $result -ne '200 0') { throw "sing-box HTTPS check failed: $result" }
    Get-SingBoxStatus
    'HTTPS 200, certificate verified'
}

function Register-SingBoxTray([string]$TrayScript) {
    if ($script:lvaPortable) { throw 'Autostart is unavailable in portable mode.' }
    if (-not (Test-Path -LiteralPath $script:singMarker -PathType Leaf)) { throw 'Install sing-box first.' }
    $shell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '-NoProfile -STA -WindowStyle Hidden -File "{0}" -Action Tray' -f $TrayScript
    $existing = Get-ScheduledTask -TaskName $script:singTask -TaskPath '\' -ErrorAction SilentlyContinue
    if ($existing) {
        if (@($existing.Actions).Count -ne 1 -or $existing.Actions.Execute -ne $shell -or
            $existing.Actions.Arguments -ne $arguments) { throw 'The existing tray task has a different action.' }
        if ($existing.State -eq 'Disabled') { Enable-ScheduledTask -InputObject $existing | Out-Null }
    } else {
        $account = [Security.Principal.WindowsIdentity]::GetCurrent()
        $settings = @{
            ExecutionTimeLimit=[TimeSpan]::Zero; MultipleInstances='IgnoreNew'
            RestartCount=3; RestartInterval=(New-TimeSpan -Minutes 1)
            AllowStartIfOnBatteries=$true; DontStopIfGoingOnBatteries=$true
        }
        $definition = @{
            TaskName=$script:singTask; TaskPath='\'
            Action=(New-ScheduledTaskAction -Execute $shell -Argument $arguments)
            Trigger=(New-ScheduledTaskTrigger -AtLogOn -User $account.Name)
            Principal=(New-ScheduledTaskPrincipal -UserId $account.User.Value -LogonType Interactive -RunLevel Limited)
            Settings=(New-ScheduledTaskSettingsSet @settings)
        }
        Register-ScheduledTask @definition | Out-Null
    }
    Start-ScheduledTask -TaskName $script:singTask -TaskPath '\'
}
