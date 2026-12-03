param([Parameter(Mandatory)][string]$Destination, [string]$Cache)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (-not $Cache) { $Cache=Join-Path $env:LOCALAPPDATA 'LVA-build-tools/v020' }
[void][IO.Directory]::CreateDirectory($Cache)

function Get-VerifiedArchive($Name,$Url,$Sha256) {
    $target=Join-Path $Cache $Name
    if (-not (Test-Path -LiteralPath $target)) {
        $partial=$target+'.download'
        try {
            $curl=Join-Path $env:WINDIR 'System32/curl.exe'
            & $curl -q --fail --location --silent --show-error --retry 2 --max-time 150 --output $partial $Url
            if ($LASTEXITCODE) { throw "Download failed: $Name" }
            if ((Get-FileHash -LiteralPath $partial).Hash -ne $Sha256) { throw "SHA-256 mismatch: $Name" }
            Move-Item -LiteralPath $partial -Destination $target
        } finally { [IO.File]::Delete($partial) }
    }
    if ((Get-FileHash -LiteralPath $target).Hash -ne $Sha256) { throw "SHA-256 mismatch: $Name" }
    $target
}

$python=Get-VerifiedArchive 'python-3.14.10-embed-amd64.zip' 'https://www.python.org/ftp/python/3.14.10/python-3.14.10-embed-amd64.zip' '90905e64a840557d8c1bc4f5b74db3d7ee85e3ffb217611cac1c7813acea4159'
$psutil=Get-VerifiedArchive 'psutil-7.2.2-cp37-abi3-win_amd64.whl' 'https://files.pythonhosted.org/packages/b4/90/e2159492b5426be0c1fef7acba807a03511f97c5f86b3caeda6ad92351a7/psutil-7.2.2-cp37-abi3-win_amd64.whl' 'eb7e81434c8d223ec4a219b5fc1c47d0417b12be7ea866e24fb5ad6e84b3d988'
$sing=Get-VerifiedArchive 'sing-box-1.14.7-windows-amd64.zip' 'https://github.com/SagerNet/sing-box/releases/download/v1.14.7/sing-box-1.14.7-windows-amd64.zip' '61b1041bf371c8c275fca15987419110a1a4f4fae3221d89b40c6b4b84cb9924'

$runtime=Join-Path $Destination 'runtime'
[IO.Compression.ZipFile]::ExtractToDirectory($python,$runtime)
[IO.Compression.ZipFile]::ExtractToDirectory($psutil,$runtime)
[IO.File]::WriteAllLines((Join-Path $runtime 'python314._pth'),@('python314.zip','.','../scripts'))
$archive=[IO.Compression.ZipFile]::OpenRead($sing)
try {
    $folder=Join-Path $Destination 'transport'
    [void][IO.Directory]::CreateDirectory($folder)
    foreach($name in 'sing-box.exe','LICENSE') {
        $entry=$archive.GetEntry("sing-box-1.14.7-windows-amd64/$name")
        if (-not $entry) { throw "Upstream archive entry missing: $name" }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $folder $name))
    }
} finally { $archive.Dispose() }
