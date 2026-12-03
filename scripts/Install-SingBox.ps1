[CmdletBinding()]
param([Parameter(Mandatory)][string]$SourceExe, [Parameter(Mandatory)][string]$SourceConfig, [switch]$AdoptExisting)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ProductPaths.ps1')
$directory = $script:lvaHome
$hash = '314EF85CEFF7A847C8C44D99CBFABFB906B1C00E227655AD38B1DBBB2AA563A3'
$SourceExe = (Resolve-Path -LiteralPath $SourceExe).Path
$SourceConfig = (Resolve-Path -LiteralPath $SourceConfig).Path
if ((Get-FileHash -LiteralPath $SourceExe).Hash -ne $hash) { throw 'Unexpected sing-box binary SHA-256.' }
$config = Get-Content -LiteralPath $SourceConfig -Raw -Encoding UTF8 | ConvertFrom-Json
$inbound = @($config.inbounds)
$outbound = @($config.outbounds)
if ($inbound.Count -ne 1 -or $inbound[0].type -ne 'mixed' -or
    $inbound[0].listen -ne '127.0.0.1' -or $inbound[0].listen_port -ne 29881 -or
    $inbound[0].set_system_proxy -ne $false -or $outbound.Count -ne 1 -or
    $outbound[0].type -ne 'ssh' -or $outbound[0].tag -ne $config.route.final -or
    @($outbound[0].host_key).Count -ne 1 -or $outbound[0].host_key[0] -notmatch '^ssh-ed25519 [A-Za-z0-9+/=]+$') {
    throw 'Expected a loopback-only input and one pinned SSH outbound.'
}
& $SourceExe check -c $SourceConfig
if ($LASTEXITCODE) { throw 'sing-box rejected the configuration.' }
[IO.Directory]::CreateDirectory($directory) | Out-Null
$files = @{ 'sing-box.exe'=$SourceExe; 'config.json'=$SourceConfig }
foreach ($name in $files.Keys) {
    $destination = Join-Path $directory $name
    if (-not (Test-Path -LiteralPath $destination)) { Copy-Item -LiteralPath $files[$name] -Destination $destination }
    if ((Get-FileHash -LiteralPath $files[$name]).Hash -ne (Get-FileHash -LiteralPath $destination).Hash) {
        throw "Existing component differs: $destination"
    }
}
$adoption = $null
if ($AdoptExisting) {
    $current = @(Get-NetTCPConnection -State Listen -LocalPort 29881 -ErrorAction SilentlyContinue)
    if ($current.Count -eq 1 -and $current[0].LocalAddress -eq '127.0.0.1') {
        $processId = $current[0].OwningProcess
        $running = Get-CimInstance Win32_Process -Filter "ProcessId=$processId"
        $startTime = (Get-Process -Id $processId).StartTime.ToUniversalTime()
        $command = ('"{0}" run -c "{1}"' -f $SourceExe,$SourceConfig)
        if ($running.ExecutablePath -eq $SourceExe -and $running.CommandLine -eq $command -and
            (Get-Item -LiteralPath $SourceConfig).LastWriteTimeUtc -le $startTime) {
            $adoption = @{ exe=$SourceExe; config=$SourceConfig; processId=$processId; startTicks=[string]$startTime.Ticks }
        }
    }
    if (-not $adoption) { throw 'The existing pilot could not be verified for adoption.' }
}
$state = @{
    sha256 = $hash
    configSha256 = (Get-FileHash -LiteralPath $SourceConfig).Hash
    adoption = $adoption
}
$marker = Join-Path $directory 'install.json'
$temporary = Join-Path $directory ('install-' + [guid]::NewGuid().ToString('N') + '.tmp')
[IO.File]::WriteAllText($temporary, ($state | ConvertTo-Json -Depth 3))
if ([IO.File]::Exists($marker)) {
    $previous = $temporary + '.bak'
    [IO.File]::Replace($temporary,$marker,$previous)
    [IO.File]::Delete($previous)
} else {
    [IO.File]::Move($temporary,$marker)
}
$directory
