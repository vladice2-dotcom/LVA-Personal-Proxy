$ErrorActionPreference='Stop'
$out=Join-Path $PSScriptRoot 'dist'
[void][IO.Directory]::CreateDirectory($out)
$payload=Join-Path $out 'LVA-Personal-Proxy-Portable-x64.zip'
$includes='INSTALL.ps1','UNINSTALL.ps1','README.md','README.ru.md','LICENSE','THIRD_PARTY_NOTICES.md','docs','scripts'
$paths=foreach($item in $includes){ Join-Path $PSScriptRoot $item }
Compress-Archive -LiteralPath $paths -DestinationPath $payload -Force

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
& $csc /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 "/out:$exe" "/win32icon:$bitmapPath" "/resource:$payload,Payload" /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll (Join-Path $PSScriptRoot 'setup/Setup.cs')
if($LASTEXITCODE){throw 'Setup build failed.'}
$checksum = foreach($path in $exe,$payload) { '{0}  {1}' -f (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant(),[IO.Path]::GetFileName($path) }
[IO.File]::WriteAllLines((Join-Path $out 'SHA256SUMS.txt'),[string[]]$checksum)
