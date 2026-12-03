param([switch]$Smoke)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SingBox.ps1')
. (Join-Path $PSScriptRoot 'Proxy-Mode.ps1')
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type -Name IconMethods -Namespace PersonalProxy -MemberDefinition @'
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    public static extern bool DestroyIcon(System.IntPtr handle);
'@

function New-ProxyIcon([string]$Color) {
    $bitmap = [Drawing.Bitmap]::new(32,32)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $brush = [Drawing.SolidBrush]::new([Drawing.Color]::FromName($Color))
    try {
        $graphics.SmoothingMode = 'AntiAlias'
        $graphics.FillEllipse($brush,3,3,26,26)
        $handle = $bitmap.GetHicon()
        try { [Drawing.Icon]::FromHandle($handle).Clone() }
        finally { [void][PersonalProxy.IconMethods]::DestroyIcon($handle) }
    } finally { $brush.Dispose(); $graphics.Dispose(); $bitmap.Dispose() }
}

$colors = @{
    'Работает'=(New-ProxyIcon 'ForestGreen'); 'Восстанавливается'=(New-ProxyIcon 'Gold')
    'Ошибка соединения'=(New-ProxyIcon 'Firebrick'); 'Выключен'=(New-ProxyIcon 'Gray')
}
$icon = [Windows.Forms.NotifyIcon]::new()
$menu = [Windows.Forms.ContextMenuStrip]::new()
$icon.ContextMenuStrip = $menu
$script:health = $null
$script:healthTime = [datetime]::MinValue
$script:healthState = 'Выключен'
$script:failures = 0

function Set-Indicator([string]$State) {
    if (-not $Smoke -and $script:healthState -ne $State) {
        $event = @{'Работает'='ready';'Восстанавливается'='recovering';'Ошибка соединения'='failed';'Выключен'='off'}[$State]
        Set-SingEvent "tray-health=$event"
    }
    $script:healthState = $State
    $icon.Icon = $colors[$State]
    $icon.Text = "Personal Proxy — $State"
    $statusItem.Text = "Состояние подключения — $State"
}

function Start-HealthCheck {
    if ($script:health) { return }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = Join-Path $env:WINDIR 'System32\curl.exe'
    $target = if ($script:failures % 2 -eq 0) { 'https://httpbingo.org/get' } else { 'https://example.com/' }
    $start.Arguments = '-q --noproxy none.invalid --silent --max-time 8 --proxy http://127.0.0.1:29881 --output NUL --write-out "%{http_code} %{ssl_verify_result}" ' + $target
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $script:health = [Diagnostics.Process]::Start($start)
}

function Update-Indicator {
    if (-not (Get-PersonalProxyEnabled)) {
        $script:failures = 0
        $script:healthTime = [datetime]::MinValue
        Set-Indicator 'Выключен'
        if ($script:health -and $script:health.HasExited) { $script:health.Dispose(); $script:health = $null }
        return
    }
    $listener = Update-SingBox
    $pacAddress = (Get-ItemProperty $script:ppInternet).AutoConfigURL
    if ($pacAddress.StartsWith($script:ppPacBase) -and
        -not ([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port -contains 29885)) {
        Set-Indicator 'Восстанавливается'
        Start-RoutePac
    }
    if ($listener -notlike 'Listening*') {
        $script:failures++
        if ($script:failures -ge 3) { Set-Indicator 'Ошибка соединения' } else { Set-Indicator 'Восстанавливается' }
        return
    }
    if ($script:health -and $script:health.HasExited) {
        $result = $script:health.StandardOutput.ReadToEnd()
        $passed = $script:health.ExitCode -eq 0 -and $result -eq '200 0'
        $script:health.Dispose()
        $script:health = $null
        $script:healthTime = [datetime]::UtcNow
        if ($passed) {
            $script:failures = 0
            Set-Indicator 'Работает'
        } else {
            $script:failures++
            if ($script:failures -ge 2) { Set-Indicator 'Ошибка соединения' } else { Set-Indicator 'Восстанавливается' }
        }
    }
    $delay = if ($script:healthState -eq 'Работает') { 20 } else { 4 }
    if (-not $script:health -and ([datetime]::UtcNow - $script:healthTime).TotalSeconds -ge $delay) {
        if ($script:healthState -eq 'Выключен') { Set-Indicator 'Восстанавливается' }
        Start-HealthCheck
    }
}

function Show-ProxyMessage([string]$Message) {
    [void][Windows.Forms.MessageBox]::Show($Message,'Personal Proxy')
}

function Confirm-ProxyAction([string]$Message) {
    [Windows.Forms.MessageBox]::Show($Message,'Personal Proxy','YesNo','Question') -eq 'Yes'
}

function Invoke-ProxyMenu([scriptblock]$Action) {
    $timer.Stop()
    try { & $Action }
    catch {
        Add-Content -LiteralPath (Join-Path $script:ppRuntime 'control.log') -Value $_.Exception.Message -Encoding UTF8
        Show-ProxyMessage 'Операцию выполнить не удалось. Проверьте состояние Karing и закройте проверяемые приложения, если меняете режим. Подробности доступны в журнале.'
    } finally { $timer.Start() }
}

$timer = [Windows.Forms.Timer]::new()
$timer.Interval = 3000
$timer.Add_Tick({
    try { Update-Indicator }
    catch { Set-Indicator 'Ошибка соединения'; Set-SingEvent 'tray-health-error' }
})
$enable = $menu.Items.Add('Включить прокси')
$enable.Add_Click({ Invoke-ProxyMenu {
    foreach ($attempt in 1..16) {
        if ((Update-SingBox) -like 'Listening*') { break }
        Start-Sleep -Milliseconds 250
    }
    Test-SingBoxConnection | Out-Null
    if (-not (Test-Path -LiteralPath $script:ppSwitch)) {
        & (Join-Path $PSScriptRoot 'Switch-PersonalProxy.ps1') -Action Switch | Out-Null
    }
    Set-PersonalProxyRouting $true (Get-ProxyRoutes)
    $script:healthTime = [datetime]::MinValue
    Update-Indicator
}})
$disable = $menu.Items.Add('Выключить прокси')
$disable.Add_Click({ Invoke-ProxyMenu {
    if (Confirm-ProxyAction 'Выключить маршрутизацию? Новые запросы будут идти напрямую.') {
        & (Join-Path $PSScriptRoot 'Switch-PersonalProxy.ps1') -Action Restore
        Update-Indicator
    }
}})
$statusItem = $menu.Items.Add('Состояние подключения')
$statusItem.Add_Click({ Show-ProxyMessage ("Статус: $script:healthState" + [Environment]::NewLine + 'Проверка HTTPS через 127.0.0.1:29881') })
$menu.Items.Add('-') | Out-Null
$routeItems = [ordered]@{}
$labels = [ordered]@{ openai='Маршрут ChatGPT и Codex'; youtube='Маршрут YouTube'; antigravity='Маршрут Antigravity'; claude='Claude и Claude Code'; telegram='Telegram' }
foreach ($key in $labels.Keys) {
    $item = $menu.Items.Add($labels[$key])
    $item.Tag = $key
    $routeItems[$key] = $item
    $item.Add_Click({
        param($sender,$eventArgs)
        Invoke-ProxyMenu {
            $routes = Get-ProxyRoutes
            $routes.($sender.Tag) = -not $routes.($sender.Tag)
            if (Get-PersonalProxyEnabled) { Set-PersonalProxyRouting $true $routes }
            else {
                if ($sender.Tag -eq 'claude' -and -not $routes.claude) { Set-ClaudeCodeProxy $false }
                Save-ProxyRoutes $routes
            }
            if ($sender.Tag -eq 'telegram') {
                if ($routes.telegram) {
                    Show-ProxyMessage 'Маршрут Telegram Web выбран. Для Telegram Desktop, Store или Portable откройте «Открыть приложения → Telegram → Подключить SOCKS5».'
                } else {
                    Show-ProxyMessage 'Маршрут Telegram Web выключен. Для настольного клиента верните прежний способ подключения в настройках прокси самого Telegram.'
                }
            }
        }
    })
}
$applications = $menu.Items.Add('Открыть приложения')
$applications.DropDownItems.Add('ChatGPT и Codex').Add_Click({ Invoke-ProxyMenu {
    & (Join-Path $PSScriptRoot 'Launch-CodexDesktop.ps1')
}})
$applications.DropDownItems.Add('YouTube в Chrome').Add_Click({ Invoke-ProxyMenu {
    $chrome = Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'
    Start-Process -FilePath $chrome -ArgumentList 'https://www.youtube.com/'
}})
$applications.DropDownItems.Add('Antigravity').Add_Click({ Invoke-ProxyMenu {
    Start-Process -FilePath (Join-Path $env:LOCALAPPDATA 'Programs\antigravity\Antigravity.exe')
}})
$applications.DropDownItems.Add('Claude Desktop').Add_Click({ Invoke-ProxyMenu {
    $application = Get-StartApps | Where-Object Name -eq 'Claude' | Select-Object -First 1
    if ($application) {
        Start-Process -FilePath "$env:WINDIR\explorer.exe" -ArgumentList "shell:AppsFolder\$($application.AppID)"
    } else { Show-ProxyMessage 'Claude Desktop не найден в меню «Пуск».' }
}})
$applications.DropDownItems.Add('Claude в браузере').Add_Click({ Invoke-ProxyMenu {
    Start-Process 'https://claude.ai/'
}})
$telegramApps = $applications.DropDownItems.Add('Telegram')
$telegramApps.DropDownItems.Add('Подключить SOCKS5').Add_Click({ Invoke-ProxyMenu {
    if (-not (Get-PersonalProxyEnabled) -or $script:healthState -ne 'Работает') {
        Show-ProxyMessage 'Сначала включите Personal Proxy и дождитесь зелёного значка.'
        return
    }
    if (Confirm-ProxyAction 'Запомните текущие настройки прокси Telegram. Открыть запрос на добавление SOCKS5 127.0.0.1:29881? Подтвердите его в самом Telegram.') {
        try { Start-Process 'tg://socks?server=127.0.0.1&port=29881' }
        catch { Show-ProxyMessage 'Windows не открыла ссылку Telegram. В настройках Telegram выберите SOCKS5, введите 127.0.0.1 и порт 29881. Логин и пароль оставьте пустыми.' }
    }
}})
$telegramApps.DropDownItems.Add('Открыть Telegram Web').Add_Click({ Invoke-ProxyMenu {
    Start-Process 'https://web.telegram.org/'
}})
$telegramApps.DropDownItems.Add('Вернуть настройки Telegram').Add_Click({
    Show-ProxyMessage 'В Telegram откройте «Настройки → Продвинутые настройки → Тип соединения». Выберите прежний прокси или «Без прокси», если раньше подключались напрямую. Переключатель Personal Proxy управляет только Telegram Web.'
})
$diagnostics = $menu.Items.Add('Диагностика')
$diagnostics.DropDownItems.Add('Проверить HTTPS и сертификат').Add_Click({ Invoke-ProxyMenu {
    Test-SingBoxConnection | Out-Null
    Show-ProxyMessage 'HTTPS через sing-box работает. Сертификат проверен.'
}})
$diagnostics.DropDownItems.Add('Маршруты процессов Desktop').Add_Click({ Invoke-ProxyMenu {
    $raw = Invoke-PersonalProxyUtility 'check_codex_environment.py' @('--report-desktop')
    $rows = foreach ($process in ($raw | ConvertFrom-Json)) {
        $kind = switch ($process.role) {
            'desktop-app-server' { 'Сервер Codex' }
            'desktop-main' { 'Приложение' }
            'utility' { 'Служебный процесс' }
            default { 'Дочерний процесс' }
        }
        "$kind $($process.pid) — прокси: $($process.connectedProxyPorts -join ', '), прямой TCP/443: $($process.directTlsSocketCount)"
    }
    if ($rows) { Show-ProxyMessage ($rows -join [Environment]::NewLine) }
    else { Show-ProxyMessage 'Процессы ChatGPT и Codex не найдены.' }
}})
$diagnostics.DropDownItems.Add('Сеть и процессы Claude').Add_Click({ Invoke-ProxyMenu {
    $network = Invoke-PersonalProxyUtility 'claude_proxy_settings.py' @('probe')
    $rows = foreach ($line in ($network -split '\r?\n' | Where-Object { $_ })) {
        $hostName,$exitCode,$connect,$tls,$http = $line -split ' '
        $status = if ($exitCode -eq '0' -and $connect -eq '200' -and $tls -eq '0') {
            "TLS проверен, HTTP $http"
        } elseif ($exitCode -in '35','51','58','60') { "Ошибка TLS (curl $exitCode)" }
        else { "Ошибка транспорта (curl $exitCode, CONNECT $connect)" }
        "$hostName — $status"
    }
    $processes = Invoke-PersonalProxyUtility 'claude_proxy_settings.py' @('processes')
    $sockets = foreach ($process in ($processes | ConvertFrom-Json)) {
        $observation = if (-not $process.readable) { 'Сокеты недоступны' }
        else { "Через 29881: $($process.proxy). Других TCP/443: $($process.tls)" }
        "$($process.name) PID $($process.pid) — $observation"
    }
    if (-not $sockets) { $sockets = 'Локальные процессы Claude не найдены.' }
    Show-ProxyMessage ((@($rows) + '' + @($sockets)) -join [Environment]::NewLine)
}})
$recover = $menu.Items.Add('Восстановление соединения')
$recover.DropDownItems.Add('Проверить и восстановить sing-box').Add_Click({ Invoke-ProxyMenu {
    $script:healthTime = [datetime]::MinValue
    if (Get-PersonalProxyEnabled) { Update-Indicator }
    else { Update-SingBox | Out-Null; Show-ProxyMessage 'Маршрутизация выключена. Включите её через меню.' }
}})
$recover.DropDownItems.Add('Аварийный возврат прежних настроек').Add_Click({ Invoke-ProxyMenu {
    if (Confirm-ProxyAction 'Вернуть исходные параметры Windows? Сначала сохраните работу и закройте проверяемые приложения.') {
        $result = & (Join-Path $PSScriptRoot 'Switch-PersonalProxy.ps1') -Action Restore
        if (($result | Out-String) -match 'changed|needs attention|does not match') {
            Add-Content -LiteralPath (Join-Path $script:ppRuntime 'control.log') -Value $result -Encoding UTF8
            Show-ProxyMessage 'Сетевые параметры возвращены. Дополнительные параметры приложения требуют проверки. Подробности в журнале.'
        } else { Show-ProxyMessage 'Возврат выполнен. При необходимости включите Karing самостоятельно.' }
        Update-Indicator
    }
}})
$autostart = $menu.Items.Add('Автозапуск')
$autostart.Visible = -not $script:lvaPortable
$autostart.Add_Click({ Invoke-ProxyMenu {
    $task = Get-ScheduledTask -TaskName $script:singTask -TaskPath '\' -ErrorAction SilentlyContinue
    if ($task -and $task.State -ne 'Disabled') { Disable-ScheduledTask -InputObject $task | Out-Null }
    elseif ($task) { Enable-ScheduledTask -InputObject $task | Out-Null }
    else { throw 'Задача автозапуска не найдена.' }
}})
$menu.Items.Add('Просмотр журналов').Add_Click({ Invoke-ProxyMenu { Invoke-Item -LiteralPath $script:ppRuntime } })
$menu.Items.Add('Выход').Add_Click({
    if ($script:lvaPortable) {
        Invoke-ProxyMenu {
            & (Join-Path $PSScriptRoot 'Switch-PersonalProxy.ps1') -Action Restore
            if ($script:singOwner -and -not $script:singOwner.HasExited) { $script:singOwner.Kill() }
            [Windows.Forms.Application]::ExitThread()
        }
    } else { [Windows.Forms.Application]::ExitThread() }
})
$menu.Add_Opening({
    $routes = Get-ProxyRoutes
    foreach ($key in $routeItems.Keys) { $routeItems[$key].Checked = $routes.$key }
    $autostart.Checked = (Get-SingBoxStatus).AutoStart
    $enabled = Get-PersonalProxyEnabled
    $enable.Enabled = -not $enabled
    $disable.Enabled = $enabled
})
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$created = $false
$mutex = $null
try {
    Set-Indicator 'Выключен'
    if ($Smoke) {
        foreach ($state in $colors.Keys) { Set-Indicator $state; if (-not $icon.Icon.Handle) { throw 'Значок недоступен.' } }
        $menu.Items | Where-Object Text -ne '-' | ForEach-Object Text
        return
    }
    $mutex = [Threading.Mutex]::new($false,"Local\LVAPersonalProxyTray-$sid")
    try { $created = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $created = $true }
    if (-not $created) { return }
    $icon.Visible = $true
    $timer.Start()
    [Windows.Forms.Application]::Run()
} finally {
    if ($created) { $mutex.ReleaseMutex() }
    if ($mutex) { $mutex.Dispose() }
    if ($script:health) { $script:health.Dispose() }
    $timer.Dispose()
    $icon.Dispose()
    $menu.Dispose()
    foreach ($value in $colors.Values) { $value.Dispose() }
}
