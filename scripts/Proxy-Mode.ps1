. (Join-Path $PSScriptRoot 'ProductPaths.ps1')
$script:ppRuntime = $script:lvaHome
$script:ppSwitch = Join-Path $script:ppRuntime 'switch.json'
$script:ppRoutes = Join-Path $script:ppRuntime 'routes.json'
$script:ppPacBase = 'http://127.0.0.1:29885/personal-proxy.pac'
$script:ppInternet = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$script:ppPython = $script:lvaPython

function Get-ProxyRoutes {
    if (Test-Path -LiteralPath $script:ppRoutes) {
        $routes = Get-Content -LiteralPath $script:ppRoutes -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $routes.PSObject.Properties['claude']) { $routes | Add-Member -NotePropertyName claude -NotePropertyValue $false }
        if (-not $routes.PSObject.Properties['telegram']) { $routes | Add-Member -NotePropertyName telegram -NotePropertyValue $false }
        return $routes
    }
    [pscustomobject]@{ openai=$true; youtube=$true; antigravity=$false; claude=$false; telegram=$false }
}

function Save-ProxyRoutes($Routes) {
    $temporary = $script:ppRoutes + '.tmp'
    [IO.File]::WriteAllText($temporary,($Routes | ConvertTo-Json -Compress))
    if ([IO.File]::Exists($script:ppRoutes)) {
        $backup = $temporary + '.bak'
        [IO.File]::Replace($temporary,$script:ppRoutes,$backup)
        [IO.File]::Delete($backup)
    } else { [IO.File]::Move($temporary,$script:ppRoutes) }
}

function Get-PersonalProxyEnabled {
    $current = Get-ItemProperty $script:ppInternet
    (-not $current.ProxyEnable -and $current.AutoConfigURL -match '^http://127\.0\.0\.1:29885/personal-proxy\.pac(?:\?v=[0-9a-f]{32})?$')
}

function Invoke-PersonalProxyUtility([string]$File,[string[]]$Arguments) {
    $target = Join-Path $PSScriptRoot $File
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $script:ppPython
    $start.Arguments = '-B "' + $target + '" ' + (($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' ')
    $start.CreateNoWindow = $true
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errorOutput = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(15000)) { $process.Kill(); throw 'Время ожидания операции истекло.' }
        if ($process.ExitCode) {
            Add-Content -LiteralPath (Join-Path $script:ppRuntime 'control.log') -Value $errorOutput.Result -Encoding UTF8
            throw 'Операцию выполнить не удалось. Подробности в журнале.'
        }
        $output.Result
    } finally { $process.Dispose() }
}

function Start-RoutePac {
    $helper = Join-Path $PSScriptRoot 'pac_server.py'
    $listener = @(Get-NetTCPConnection -State Listen -LocalPort 29885 -ErrorAction SilentlyContinue)
    if ($listener.Count) {
        if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1') { throw 'Порт файла маршрутизации занят.' }
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener[0].OwningProcess)"
        if ($process.ExecutablePath -ne $script:ppPython -or
            $process.CommandLine -notlike ('*"' + $helper + '"*--port 29885*')) { throw 'Порт файла маршрутизации занят другим приложением.' }
        return
    }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $script:ppPython
    $start.Arguments = '-B "{0}" --managed "{1}" --port 29885 --routes "{2}"' -f $helper,$script:ppSwitch,$script:ppRoutes
    $start.CreateNoWindow = $true
    $start.UseShellExecute = $false
    $child = [Diagnostics.Process]::Start($start)
    try {
        foreach ($attempt in 1..16) {
            if (Get-NetTCPConnection -State Listen -LocalAddress 127.0.0.1 -LocalPort 29885 -OwningProcess $child.Id -ErrorAction SilentlyContinue) { return }
            if ($child.HasExited) { break }
            Start-Sleep -Milliseconds 150
        }
        throw 'Не удалось запустить локальную выдачу файла маршрутизации.'
    } finally { $child.Dispose() }
}

function Set-ClaudeCodeProxy([bool]$Enabled) {
    $receipt = Join-Path $script:ppRuntime 'claude-proxy-restore.json'
    if (-not $Enabled -and -not (Test-Path -LiteralPath $receipt)) { return }
    $operation = if ($Enabled) { 'enable' } else { 'restore' }
    Invoke-PersonalProxyUtility 'claude_proxy_settings.py' @($operation,$receipt) | Out-Null
}

function Set-PersonalProxyRouting([bool]$Enabled,$Routes) {
    $current = Get-ItemProperty $script:ppInternet
    if ($current.ProxyEnable -or ($current.AutoConfigURL -and -not $current.AutoConfigURL.StartsWith($script:ppPacBase))) {
        throw 'A different Windows proxy is active.'
    }
    $currentRoutes = Get-ProxyRoutes
    $snapshot = Join-Path $script:ppRuntime ('routing-before-' + [guid]::NewGuid().ToString('N') + '.json')
    Invoke-PersonalProxyUtility 'windows_proxy_settings.py' @('save',$snapshot) | Out-Null
    $snapshotRetained = $true
    try {
        Save-ProxyRoutes $Routes
        if (-not $Enabled) {
            Invoke-PersonalProxyUtility 'windows_proxy_settings.py' @('direct') | Out-Null
            Set-ClaudeCodeProxy $false
            $snapshotRetained = $false
            return
        }
        if (-not (Test-Path -LiteralPath $script:ppSwitch)) { throw 'Сначала выполните первоначальное переключение.' }
        Start-RoutePac
        $url = $script:ppPacBase + '?v=' + [guid]::NewGuid().ToString('N')
        Invoke-PersonalProxyUtility 'windows_proxy_settings.py' @('activate',$url,$script:ppRoutes) | Out-Null
        Set-ClaudeCodeProxy $Routes.claude
        $snapshotRetained = $false
    } catch {
        Save-ProxyRoutes $currentRoutes
        Invoke-PersonalProxyUtility 'windows_proxy_settings.py' @('restore',$snapshot) | Out-Null
        $snapshotRetained = $false
        throw
    } finally {
        if (-not $snapshotRetained -and (Test-Path -LiteralPath $snapshot)) { Remove-Item -LiteralPath $snapshot }
    }
}
