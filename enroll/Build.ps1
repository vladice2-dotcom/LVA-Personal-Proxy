param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference='Stop'
$go=Get-Command go.exe -CommandType Application | Select-Object -First 1
$version=& $go.Source version
if($LASTEXITCODE -or $version -notmatch '^go version go1\.26\.11 windows/amd64$'){throw 'Go 1.26.11 x64 is required to build the installer.'}
$out=Join-Path $Destination 'setup-tools'
$licenses=Join-Path $Destination 'licenses'
[void][IO.Directory]::CreateDirectory($out)
Push-Location $PSScriptRoot
try {
    & $go.Source build -mod=readonly -trimpath -buildvcs=false -o (Join-Path $out 'lva-ssh-setup.exe') .
    if($LASTEXITCODE){throw 'SSH setup component did not build.'}
    $goroot=& $go.Source env GOROOT
    Copy-Item -LiteralPath (Join-Path $goroot 'LICENSE') -Destination (Join-Path $licenses 'go-LICENSE.txt')
    Copy-Item -LiteralPath (Join-Path $goroot 'PATENTS') -Destination (Join-Path $licenses 'go-PATENTS.txt')
    foreach($module in 'golang.org/x/crypto','golang.org/x/sys'){
        $library=& $go.Source list -mod=readonly -m -json $module | ConvertFrom-Json
        if($LASTEXITCODE -or -not $library.Dir){throw "Missing module: $module"}
        $name=$module.Split('/')[-1]
        foreach($notice in 'LICENSE','PATENTS'){
            Copy-Item -LiteralPath (Join-Path $library.Dir $notice) -Destination (Join-Path $licenses "go-$name-$notice.txt")
        }
    }
} finally {Pop-Location}
