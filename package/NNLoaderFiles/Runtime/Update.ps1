param(
    [Parameter(Mandatory)][ValidateSet('check','install')][string]$Mode,
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$CurrentVersion
)

$ErrorActionPreference = 'Stop'
$repo = 'https://github.com/respekt8182-hash/nn-mod-loader'
$ue4ss = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$gameRoot = [IO.Path]::GetFullPath((Join-Path $ue4ss '..\..\..\..'))
$statusPath = Join-Path $ue4ss 'NNModLoader-update-status.txt'
$stage = $null

function Set-UpdateStatus([string]$State, [string]$NextVersion = '-') {
    $temporary = $statusPath + '.' + [Guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllText($temporary, "$CurrentVersion $State $NextVersion")
    if ([IO.File]::Exists($statusPath)) {
        [IO.File]::Replace($temporary, $statusPath, ($statusPath + '.previous'))
    } else {
        [IO.File]::Move($temporary, $statusPath)
    }
}

try {
    Set-UpdateStatus 'checking'
    $manifestResponse = Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Uri "$repo/releases/latest/download/NN-Mod-Loader-update.json"
    if ($manifestResponse.RawContentLength -gt 4096) { throw 'Oversized release manifest.' }
    $manifestText = $manifestResponse.Content
    if ($manifestText -is [byte[]]) { $manifestText = [Text.Encoding]::UTF8.GetString($manifestText) }
    $release = $manifestText | ConvertFrom-Json
    if ($release.version -cnotmatch '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$' -or
        $release.sha256 -cnotmatch '^[a-f0-9]{64}$' -or
        $release.size -lt 1 -or $release.size -gt 33554432) { throw 'Invalid release manifest.' }
    $next = [string]$release.version
    if ([version]$next -le [version]$CurrentVersion) {
        Set-UpdateStatus 'current'
        exit 0
    }
    if ($Mode -eq 'check') {
        Set-UpdateStatus 'available' $next
        exit 0
    }

    Set-UpdateStatus 'downloading' $next
    $stage = Join-Path $ue4ss ('NNLoader-update-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    $zip = Join-Path $stage 'release.zip'
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 90 -Uri "$repo/releases/download/v$next/NN-Mod-Loader-$next.zip" -OutFile $zip
    if ((Get-Item -LiteralPath $zip).Length -ne $release.size -or
        (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $release.sha256) {
        throw 'The release ZIP failed verification.'
    }
    $unpacked = Join-Path $stage 'release'
    Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
    $installer = Join-Path $unpacked 'NNLoaderFiles\Install.ps1'
    $versionFile = Join-Path $unpacked 'NNLoaderFiles\Runtime\version.txt'
    if ((Get-Content -LiteralPath $versionFile -Raw).Trim() -ne $next) { throw 'Release version mismatch.' }
    Set-UpdateStatus 'ready' $next

    do {
        $runningGames = Get-Process -Name 'NuclearNightmare','NuclearNightmare-Win64-Shipping' -ErrorAction SilentlyContinue
        if ($runningGames) { Start-Sleep -Seconds 1 }
    } while ($runningGames)
    & $installer -GameRoot $gameRoot
    Set-UpdateStatus 'installed' $next
} catch {
    Set-UpdateStatus 'error'
    Add-Content -LiteralPath (Join-Path $ue4ss 'NNModLoader-update.log') -Value ($_ | Out-String)
    exit 1
} finally {
    if ($stage -and (Test-Path -LiteralPath $stage)) {
        $resolved = (Resolve-Path -LiteralPath $stage).ProviderPath
        $parentPath = (Resolve-Path -LiteralPath $ue4ss).ProviderPath
        if ([IO.Path]::GetDirectoryName($resolved) -eq $parentPath -and
            [IO.Path]::GetFileName($resolved) -match '^NNLoader-update-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}
