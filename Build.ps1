param([string]$DependencyCache)
$ErrorActionPreference='Stop'
$out=Join-Path $PSScriptRoot 'dist'
[void][IO.Directory]::CreateDirectory($out)
$portable=Join-Path $out 'LVA-Personal-Proxy-Portable-x64.zip'
$payload=Join-Path $out 'setup-payload.zip'
$stage=Join-Path $out ('build-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$includes='INSTALL.ps1','UNINSTALL.ps1','README.md','README.ru.md','LICENSE','THIRD_PARTY_NOTICES.md','docs','licenses','scripts'
try {
foreach($item in $includes) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $item) -Destination (Join-Path $stage $item) -Recurse
}
& (Join-Path $PSScriptRoot 'Dependencies.ps1') -Destination $stage -Cache $DependencyCache
& (Join-Path $PSScriptRoot 'enroll/Build.ps1') -Destination $stage
$csc=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ "/out:$stage/scripts/LVA-Tray.exe" (Join-Path $PSScriptRoot 'setup/TrayHost.cs')
if($LASTEXITCODE){throw 'Tray host build failed.'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.File]::Delete($payload)
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$payload,[IO.Compression.CompressionLevel]::Fastest,$false)

Add-Type -AssemblyName System.Drawing
$image=[Drawing.Bitmap]::new(32,32)
$graphics=[Drawing.Graphics]::FromImage($image)
$graphics.SmoothingMode='AntiAlias'
$graphics.FillEllipse([Drawing.Brushes]::MidnightBlue,1,1,30,30)
$graphics.DrawLines([Drawing.Pens]::White,[Drawing.Point[]]@([Drawing.Point]::new(7,18),[Drawing.Point]::new(13,11),[Drawing.Point]::new(18,19),[Drawing.Point]::new(25,11)))
$bitmapPath=Join-Path $out 'lva.ico'
$icon=[Drawing.Icon]::FromHandle($image.GetHicon())
$file=[IO.File]::Create($bitmapPath)
try { $icon.Save($file) } finally { $file.Dispose(); $icon.Dispose(); $graphics.Dispose(); $image.Dispose() }
$csc=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$exe=Join-Path $out 'LVA-Personal-Proxy-Setup-x64.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 "/out:$exe" "/win32icon:$bitmapPath" "/resource:$payload,Payload" /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll /reference:System.Web.Extensions.dll (Join-Path $PSScriptRoot 'setup/Setup.cs') (Join-Path $PSScriptRoot 'setup/SshSetup.cs')
if($LASTEXITCODE){throw 'Setup build failed.'}
$portableExe=Join-Path $out 'LVA-Personal-Proxy-Portable-x64.exe'
Copy-Item -LiteralPath $exe -Destination $portableExe -Force
Compress-Archive -LiteralPath @($portableExe,(Join-Path $PSScriptRoot 'README.md'),(Join-Path $PSScriptRoot 'README.ru.md'),(Join-Path $PSScriptRoot 'LICENSE'),(Join-Path $PSScriptRoot 'THIRD_PARTY_NOTICES.md')) -DestinationPath $portable -Force
[IO.File]::Delete($portableExe)
$checksum = foreach($path in $exe,$portable) { '{0}  {1}' -f (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant(),[IO.Path]::GetFileName($path) }
[IO.File]::WriteAllLines((Join-Path $out 'SHA256SUMS.txt'),[string[]]$checksum)
} finally {
    [IO.File]::Delete($payload)
    if ((Get-Item -LiteralPath $stage).FullName -eq $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
