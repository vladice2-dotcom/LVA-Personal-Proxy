param([Parameter(Mandatory)][string]$Payload,[Parameter(Mandatory)][string]$Fixture)
$ErrorActionPreference = 'Stop'
$runtime = Join-Path (Split-Path -Parent $Fixture) 'tray-lifecycle'
[void][IO.Directory]::CreateDirectory($runtime)
$shell = Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
$exe = Join-Path $runtime 'sing-box.exe'
Copy-Item -LiteralPath (Join-Path $Payload 'transport/sing-box.exe') -Destination $exe
$config = Join-Path $runtime 'config.json'
$marker = Join-Path $runtime 'install.json'
$controller = Join-Path $Payload 'scripts/SingBox.ps1'
$probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$probe.Start()
$port = $probe.LocalEndpoint.Port
$probe.Stop()
$candidate = Get-Content -LiteralPath (Join-Path $Fixture 'config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$candidate.inbounds[0].listen_port = $port
$candidate.outbounds[0].server = '127.0.0.1'
$candidate.outbounds[0].server_port = 1
[IO.File]::WriteAllText($config,($candidate | ConvertTo-Json -Depth 6))
$state = @{
    sha256=(Get-FileHash -LiteralPath $exe).Hash
    configSha256=(Get-FileHash -LiteralPath $config).Hash
    adoption=$null
}
[IO.File]::WriteAllText($marker,($state | ConvertTo-Json -Depth 4))
$observer = Join-Path $runtime 'observe.ps1'
[IO.File]::WriteAllText($observer,@'
param($Controller,$Runtime,[int]$Port)
$ErrorActionPreference='Stop'
$env:LVA_PORTABLE_HOME=$Runtime
. $Controller
$script:singPort=$Port
$object = [pscustomobject]@{
    ExecutablePath=$script:singExe
    CommandLine=('"{0}" run -c "{1}"' -f $script:singExe,$script:singConfig) + [char]0xA0
}
if (Test-SingBoxCommand $object $script:singExe $script:singConfig) {
    throw 'A non-ASCII argument suffix was treated as a Windows command separator.'
}
Update-SingBox
'@)
$start = [Diagnostics.ProcessStartInfo]::new($exe,('run -c "{0}" ' -f $config))
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardError = $true
$start.StandardErrorEncoding = [Text.Encoding]::UTF8
$process = [Diagnostics.Process]::Start($start)
$tcp = $null
try {
    foreach ($attempt in 1..50) {
        if (Get-NetTCPConnection -LocalPort $port -OwningProcess $process.Id -State Listen -ErrorAction SilentlyContinue) { break }
        if ($process.HasExited) { throw "Fixture transport exited: $($process.StandardError.ReadToEnd())" }
        Start-Sleep -Milliseconds 100
    }
    $live = Get-CimInstance Win32_Process -Filter "ProcessId=$($process.Id)"
    if (-not $live.CommandLine.EndsWith(' ')) { throw 'Fixture omitted command-line whitespace.' }
    $first = & $shell -NoProfile -File $observer $controller $runtime $port
    if ($LASTEXITCODE -or $first -ne "Listening on $port") { throw "First controller failed to adopt listener: $first" }
    $tcp = [Net.Sockets.TcpClient]::new('127.0.0.1',$port)
    $socket = $tcp.GetStream()
    $socket.ReadTimeout = 4000
    $socket.Write([byte[]]@(5,1),0,2)
    $second = & $shell -NoProfile -File $observer $controller $runtime $port
    if ($LASTEXITCODE -or $second -ne "Listening on $port" -or $process.HasExited) { throw 'Second controller failed to adopt live listener.' }
    $socket.WriteByte(0)
    if ($socket.ReadByte() -ne 5 -or $socket.ReadByte() -ne 0) { throw 'Existing SOCKS negotiation was interrupted.' }
} finally {
    if ($tcp) { $tcp.Dispose() }
    if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() }
    $process.Dispose()
}
$probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port)
$probe.Start()
try {
    $foreign = & $shell -NoProfile -File $observer $controller $runtime $port
    if ($LASTEXITCODE -or $foreign -ne 'Port occupied') { throw 'Unrelated loopback process was adopted.' }
} finally { $probe.Stop() }
'PASS: two independent transport controllers adopted the same live sing-box with a trailing space and preserved its SOCKS connection'

# Exercise the product start path as well as adoption of the independently started child.
$result = & $shell -NoProfile -File $observer $controller $runtime $port
if ($LASTEXITCODE -or $result -ne 'Starting') { throw 'Managed launch failed.' }
$started=$null
try {
    foreach ($attempt in 1..30) {
        $listener=Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
        if ($listener) { break }
        Start-Sleep -Milliseconds 100
    }
    if (-not $listener) { throw 'Managed launch did not open the fixture port.' }
    $started=Get-Process -Id $listener.OwningProcess
    if ($started.Path -ne $exe) { $started=$null; throw 'Unexpected owner of fixture port.' }
    $adopted=& $shell -NoProfile -File $observer $controller $runtime $port
    if ($LASTEXITCODE -or $adopted -ne "Listening on $port") { throw 'Managed launch could not be adopted.' }
} finally {
    if ($started) { $started.Kill(); $started.WaitForExit(); $started.Dispose() }
}
'PASS: production sing-box start and adoption by a fresh controller'

$tokens=$null; $errors=$null
$tray = Join-Path $Payload 'scripts/Personal-Proxy-Tray.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($tray,[ref]$tokens,[ref]$errors)
$exitFunction = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Close-PersonalProxyTray'},$true)
$exitFixture = Join-Path $runtime 'check-exit.ps1'
[IO.File]::WriteAllText($exitFixture,($exitFunction.Extent.Text + [Environment]::NewLine + @'
Add-Type -AssemblyName System.Windows.Forms
$script:lvaPortable=$false
$script:ppSwitch=Join-Path $PSScriptRoot 'switch.json'
$script:approve=$false
function Get-PersonalProxyEnabled { -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'restored')) }
function Confirm-ProxyAction { $script:approve }
function Get-ItemProperty { [pscustomobject]@{ProxyEnable=0;AutoConfigURL=$null} }
function Set-SingEvent($Event) { if($Event -ne 'tray-exit-menu'){throw 'Unexpected exit event.'} }
Close-PersonalProxyTray
if (-not (Get-PersonalProxyEnabled)) { throw 'Exit cancellation restored proxy unexpectedly.' }
$script:approve=$true
Close-PersonalProxyTray
if (Get-PersonalProxyEnabled) { throw 'Confirmed exit failed to restore proxy.' }
'@),[Text.UTF8Encoding]::new($true))
[IO.File]::WriteAllText((Join-Path $runtime 'Switch-PersonalProxy.ps1'), @'
param($Action)
if ($Action -ne 'Restore') { throw 'Unexpected action.' }
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'restored'),'yes')
'@)
& $exitFixture
'PASS: simulated tray Exit honors cancel and restores before closing when confirmed'
