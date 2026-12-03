$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
foreach($file in Get-ChildItem -LiteralPath $root -Filter '*.ps1' -Recurse -File) {
    $tokens=$null; $errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if($errors){throw ($errors|Out-String)}
}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('lva-test-'+[guid]::NewGuid().ToString('N'))
[IO.File]::WriteAllText($temp,'test placeholder')
try {
    $raw=[byte[]]@(0,0,0,11)+[Text.Encoding]::ASCII.GetBytes('ssh-ed25519')+[byte[]]@(0,0,0,32)+[byte[]]::new(32)
    $pin='ssh-ed25519 '+[Convert]::ToBase64String($raw)
    $config=& (Join-Path $root 'INSTALL.ps1') -Server 'vps.example.org' -SshUser 'client' -HostKey $pin -IdentityFile $temp -ValidateOnly | ConvertFrom-Json
    if($config.outbounds[0].host_key[0] -ne $pin -or $config.outbounds[0].server_port -ne 22 -or $config.inbounds[0].listen -ne '127.0.0.1'){throw 'Config check failed.'}
    $rejected=$false
    try { & (Join-Path $root 'INSTALL.ps1') -Server 'vps.example.org' -SshUser 'client' -HostKey 'ssh-ed25519 AAAAAA==' -IdentityFile $temp -ValidateOnly }
    catch { $rejected=$true }
    if(-not $rejected){throw 'Malformed host pin accepted.'}
} finally { Remove-Item -LiteralPath $temp }
python.exe -B (Join-Path $root 'scripts/pac_server.py')
if($LASTEXITCODE){throw 'PAC test failed.'}
powershell.exe -NoProfile -STA -File (Join-Path $root 'scripts/Personal-Proxy.ps1') -Action TraySmoke
if($LASTEXITCODE){throw 'Tray smoke failed.'}
'Local verification passed.'
