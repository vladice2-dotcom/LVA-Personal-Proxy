param([Parameter(Mandatory)][string]$Server,
      [ValidateRange(1,65535)][int]$Port=22,
      [Parameter(Mandatory)][string]$SshUser,
      [Parameter(Mandatory)][string]$HostKey,
      [Parameter(Mandatory)][string]$IdentityFile,
      [string]$Profiles='openai,youtube',
      [switch]$NoAutostart,
      [switch]$ValidateOnly)
$ErrorActionPreference='Stop'
if (-not [Environment]::Is64BitOperatingSystem -or [Environment]::OSVersion.Version.Build -lt 10240) { throw 'Windows 10 or 11 x64 required.' }
if ($Server -notmatch '^(?=.{1,253}$)[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])?$') { throw 'Enter a DNS name or IPv4 address.' }
if ($SshUser -notmatch '^[a-zA-Z0-9_.-]{1,64}$') { throw 'Invalid SSH username.' }
if ($HostKey -notmatch '^ssh-ed25519 [A-Za-z0-9+/]+={0,2}$') { throw 'Enter the verified full ssh-ed25519 host public key.' }
$decoded=[Convert]::FromBase64String(($HostKey -split ' ')[1])
if ($decoded.Length -ne 51 -or [Text.Encoding]::ASCII.GetString($decoded,4,11) -ne 'ssh-ed25519') { throw 'Invalid Ed25519 host key.' }
$identity=(Resolve-Path -LiteralPath $IdentityFile).Path
if (-not (Test-Path -LiteralPath $identity -PathType Leaf)) { throw 'SSH private key file missing.' }
$config=[ordered]@{
    log=@{level='warn';timestamp=$true}
    inbounds=@(@{type='mixed';tag='local';listen='127.0.0.1';listen_port=29881;set_system_proxy=$false})
    outbounds=@(@{type='ssh';tag='ssh';server=$Server;server_port=$Port;user=$SshUser;private_key_path=$identity;host_key=@($HostKey);host_key_algorithms=@('ssh-ed25519')})
    route=@{final='ssh'}
}
if ($ValidateOnly) { $config | ConvertTo-Json -Depth 6; return }
$selected=@($Profiles.Split(',') | Where-Object { $_ })
if (@($selected | Where-Object { $_ -cnotin 'openai','youtube','antigravity','claude' }).Count) { throw 'Unknown routing profile.' }
$python=Get-Command python.exe -CommandType Application | Select-Object -First 1
& $python.Source -B -c 'import tomllib,psutil'
if ($LASTEXITCODE) { throw 'Python 3.11+ with psutil is required.' }
$runtime=Join-Path $env:LOCALAPPDATA 'LVA-Personal-Proxy'
if (-not (Test-Path -LiteralPath (Join-Path $runtime 'install.json')) -and
    (Get-NetTCPConnection -State Listen -LocalPort 29881,29885 -ErrorAction SilentlyContinue)) { throw 'A required loopback port is in use.' }
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('lva-dependency-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($tmp)
try {
    $zip=Join-Path $tmp 'sing-box.zip'
    $prepared=Join-Path $tmp 'prepared.json'
    $url='https://github.com/SagerNet/sing-box/releases/download/v1.14.7/sing-box-1.14.7-windows-amd64.zip'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip -TimeoutSec 90
    if ((Get-FileHash -LiteralPath $zip).Hash -ne '61B1041BF371C8C275FCA15987419110A1A4F4FAE3221D89B40C6B4B84CB9924') { throw 'Dependency SHA-256 mismatch.' }
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp
    $exe=Join-Path $tmp 'sing-box-1.14.7-windows-amd64/sing-box.exe'
    [IO.File]::WriteAllText($prepared,($config | ConvertTo-Json -Depth 6))
    & (Join-Path $PSScriptRoot 'scripts/Install-SingBox.ps1') -SourceExe $exe -SourceConfig $prepared | Out-Null
    $routing=Join-Path $runtime 'routes.json'
    if (-not (Test-Path -LiteralPath $routing)) {
        $routes=[ordered]@{}
        foreach($profile in 'openai','youtube','antigravity','claude') { $routes[$profile]=$profile -cin $selected }
        [IO.File]::WriteAllText($routing,($routes | ConvertTo-Json -Compress))
    }
    $scripts=Join-Path $runtime 'scripts'
    [void][IO.Directory]::CreateDirectory($scripts)
    foreach($file in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'scripts') -File) {
        Copy-Item -LiteralPath $file.FullName -Destination $scripts -Force
    }
    $launcher=Join-Path $scripts 'Personal-Proxy.ps1'
    if (-not $NoAutostart) { & $launcher -Action TrayAutostart }
    else { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ('-NoProfile -STA -WindowStyle Hidden -File "{0}" -Action Tray' -f $launcher) }
    'Installed. Select Enable in the tray after reviewing the active Windows proxy.'
} finally {
    $verified=(Get-Item -LiteralPath $tmp).FullName
    if ($verified -eq $tmp) { Remove-Item -LiteralPath $verified -Recurse -Force }
}
