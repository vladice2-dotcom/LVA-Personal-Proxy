param([string]$PreviousReleaseZip)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$exe=Join-Path $root 'dist/LVA-Personal-Proxy-Setup-x64.exe'
$testRoot=Join-Path ([IO.Path]::GetTempPath()) ('lva-offline-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($testRoot)
$prior=@{}
foreach($name in 'PATH','PYTHONHOME','PYTHONPATH','LVA_PORTABLE_HOME','LOCALAPPDATA') { $prior[$name]=[Environment]::GetEnvironmentVariable($name,'Process') }
try {
    $env:PATH="$env:WINDIR\System32;$env:WINDIR"
    $env:PYTHONHOME=Join-Path $testRoot 'nonexistent-python'
    $env:PYTHONPATH=$env:PYTHONHOME
    if(Get-Command python.exe,pip.exe,git.exe -ErrorAction SilentlyContinue){throw 'External tools visible in isolated PATH.'}
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $portable=Join-Path $testRoot 'portable-bundle'
    [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $root 'dist/LVA-Personal-Proxy-Portable-x64.zip'),$portable)
    if ((Get-FileHash -LiteralPath (Join-Path $portable 'LVA-Personal-Proxy-Portable-x64.exe')).Hash -ne (Get-FileHash -LiteralPath $exe).Hash) {
        throw 'Portable launcher does not match the setup binary.'
    }
    foreach($launcher in $exe,(Join-Path $portable 'LVA-Personal-Proxy-Portable-x64.exe')) {
        $process=Start-Process -FilePath $launcher -ArgumentList '--smoke' -WindowStyle Hidden -Wait -PassThru
        if($process.ExitCode) { throw 'Launcher smoke check failed.' }
    }
    $payload=Join-Path $testRoot 'payload'
    [void][IO.Directory]::CreateDirectory($payload)
    $assembly=[Reflection.Assembly]::LoadFile($exe)
    $stream=$assembly.GetManifestResourceStream('Payload')
    $archive=[IO.Compression.ZipArchive]::new($stream)
    try { [IO.Compression.ZipFileExtensions]::ExtractToDirectory($archive,$payload) }
    finally { $archive.Dispose();$stream.Dispose() }
    $generated=Join-Path $testRoot 'fresh-device'
    $helper=[string](Join-Path $payload 'setup-tools/lva-ssh-setup.exe')
    $parameters=[Collections.Generic.Dictionary[string,object]]::new()
    $parameters.Add('Mode','generate')
    $parameters.Add('Identity',[string]$generated)
    $runner=$assembly.GetType('SshSetup').GetMethod('Run',[Reflection.BindingFlags]'Static,NonPublic')
    $result=$runner.Invoke($null,[object[]]@($helper,$parameters))
    if($result.status -ne 'ok'){throw "Bundled key generator failed with status $($result.status)."}
    if([IO.File]::ReadAllText("$generated.pub") -notmatch '^ssh-ed25519 '){throw 'Bundled key generator returned an invalid public key.'}
    $profileType=$assembly.GetType('ConnectionProfile')
    $loaded=$profileType::Read((Join-Path $payload 'docs/server-profile.example.json'))
    if($loaded.Version -ne 1 -or $loaded.Server -ne 'vps.example.org' -or $loaded.Port -ne 22){throw 'Profile import failed.'}
    $badProfile=Join-Path $testRoot 'invalid-profile.json'
    [IO.File]::WriteAllText($badProfile,'{"Version":1,"Server":"vps.example.org","Port":22,"User":"test","HostKey":"SHA256:dummy","Password":"dummy"}')
    $rejected=$false
    try { $profileType::Read($badProfile) | Out-Null } catch { $rejected=$true }
    if(-not $rejected){throw 'Profile import accepted an unexpected credential field.'}
    $env:LVA_PORTABLE_HOME=Join-Path $testRoot 'portable-data'
    $pin='ssh-ed25519 '+[Convert]::ToBase64String([byte[]]@(0,0,0,11)+[Text.Encoding]::ASCII.GetBytes('ssh-ed25519')+[byte[]]@(0,0,0,32)+[byte[]]::new(32))
    $identity=Join-Path $testRoot 'fixture-identity'
    $keyParameters=[Security.Cryptography.CngKeyCreationParameters]::new()
    $keyParameters.ExportPolicy=[Security.Cryptography.CngExportPolicies]::AllowPlaintextExport
    $key=[Security.Cryptography.CngKey]::Create([Security.Cryptography.CngAlgorithm]::Rsa,[NullString]::Value,$keyParameters)
    try { $encoded=[Convert]::ToBase64String($key.Export([Security.Cryptography.CngKeyBlobFormat]::Pkcs8PrivateBlob),'InsertLineBreaks') }
    finally { $key.Dispose() }
    $format='PRIVATE KEY'
    [IO.File]::WriteAllLines($identity,@("-----BEGIN $format-----",$encoded,"-----END $format-----"))
    $connection=@{Server='vps.example.org';SshUser='test-user';HostKey=$pin;IdentityFile=$identity}
    & (Join-Path $payload 'INSTALL.ps1') @connection -StageOnly
    $runtime=Join-Path $env:LVA_PORTABLE_HOME 'runtime/python.exe'
    & $runtime -I -B (Join-Path $env:LVA_PORTABLE_HOME 'scripts/pac_server.py')
    if($LASTEXITCODE){throw 'Bundled PAC/WinHTTP check failed.'}
    & $runtime -I -B (Join-Path $PSScriptRoot 'telegram_pac.py')
    if($LASTEXITCODE){throw 'Telegram PAC selection check failed.'}
    foreach($probe in @(
        @('claude_proxy_settings.py','processes'),
        @('check_codex_environment.py','--report-desktop'),
        @('check_codex_environment.py','--windows-proxy')
    )){
        & $runtime -I -B (Join-Path $env:LVA_PORTABLE_HOME "scripts/$($probe[0])") $probe[1] | Out-Null
        if($LASTEXITCODE){throw "Bundled diagnostic failed: $($probe[0])"}
    }
    $shell=Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
    & $shell -NoProfile -STA -File (Join-Path $env:LVA_PORTABLE_HOME 'scripts/Personal-Proxy.ps1') -Action TraySmoke
    if($LASTEXITCODE){throw 'Installed tray smoke check failed.'}
    'PASS: offline staged install, installed tray, portable launcher, PAC and diagnostics with restricted PATH'

    if($PreviousReleaseZip) {
        if((Get-FileHash -LiteralPath $PreviousReleaseZip).Hash -ne '01C0E4A3D69D4CF21BB0C61489733ED27BC62E340242B6F960942A985A2E51A9'){throw 'Previous release archive checksum mismatch.'}
        $v1=Join-Path $testRoot 'v1-source'
        [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path -LiteralPath $PreviousReleaseZip).Path,$v1)
        $env:LVA_PORTABLE_HOME=$null
        $env:LOCALAPPDATA=Join-Path $testRoot 'v1-user'
        $installed=Join-Path $env:LOCALAPPDATA 'LVA-Personal-Proxy'
        $oldConfig=Join-Path $testRoot 'v1-config.json'
        $config=& (Join-Path $v1 'INSTALL.ps1') @connection -ValidateOnly
        [IO.File]::WriteAllText($oldConfig,$config)
        & (Join-Path $v1 'scripts/Install-SingBox.ps1') -SourceExe (Join-Path $payload 'transport/sing-box.exe') -SourceConfig $oldConfig | Out-Null
        Copy-Item -LiteralPath (Join-Path $v1 'scripts') -Destination (Join-Path $installed 'scripts') -Recurse
        [IO.File]::WriteAllText((Join-Path $installed 'routes.json'),'{"openai":false,"youtube":false,"antigravity":true,"claude":false}')
        [IO.File]::WriteAllText((Join-Path $installed 'lifecycle.log'),'synthetic user log')
        $before=@{}
        foreach($file in 'config.json','install.json','routes.json','lifecycle.log'){$before[$file]=(Get-FileHash -LiteralPath (Join-Path $installed $file)).Hash}
        & (Join-Path $payload 'INSTALL.ps1') -Update -StageOnly
        foreach($file in $before.Keys){if ((Get-FileHash -LiteralPath (Join-Path $installed $file)).Hash -ne $before[$file]) {throw "Update changed $file"}}
        & (Join-Path $installed 'runtime/python.exe') -I -B -c 'import psutil'
        if($LASTEXITCODE){throw 'Updated dependency check failed.'}
        'PASS: v0.1.0-beta staged update preserved config, routes, registration marker and logs byte for byte'
    }
} finally {
    foreach($name in $prior.Keys){[Environment]::SetEnvironmentVariable($name,$prior[$name],'Process')}
    if((Get-Item -LiteralPath $testRoot).FullName -eq $testRoot){Remove-Item -LiteralPath $testRoot -Recurse -Force}
}
