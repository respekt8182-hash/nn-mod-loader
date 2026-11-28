param(
    [string]$GameRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$GameRoot = [IO.Path]::GetFullPath($GameRoot)
$win64 = Join-Path $GameRoot 'NuclearNightmare\Binaries\Win64'
$shipping = Join-Path $win64 'NuclearNightmare-Win64-Shipping.exe'
if (-not (Test-Path -LiteralPath $shipping -PathType Leaf)) {
    throw 'Extract the full NN Mod Loader ZIP into the game directory beside NuclearNightmare.exe, then run the CMD there.'
}
if (Get-Process -Name 'NuclearNightmare','NuclearNightmare-Win64-Shipping' -ErrorAction SilentlyContinue) {
    throw 'Close Nuclear Nightmare and run this installer again.'
}

function Assert-Hash([string]$Path, [string]$Expected) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Expected) {
        throw "Unexpected file: $Path. NN Mod Loader requires the official UE4SS 4.0.0 Windows release."
    }
}

function Remove-InstallerStage([string]$Path, [string]$Parent) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    $resolved = (Resolve-Path -LiteralPath $Path).ProviderPath
    $parentPath = (Resolve-Path -LiteralPath $Parent).ProviderPath
    if ([IO.Path]::GetDirectoryName($resolved) -eq $parentPath -and
        [IO.Path]::GetFileName($resolved) -match '^NNLoader-stage-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}

$proxy = Join-Path $win64 'dwmapi.dll'
$ue4ss = Join-Path $win64 'ue4ss'
$mods = Join-Path $ue4ss 'Mods'
$target = Join-Path $mods 'NNModLoader'
$source = Join-Path $PSScriptRoot 'Runtime'
$version = (Get-Content -LiteralPath (Join-Path $source 'version.txt') -Raw).Trim()
$stageName = 'NNLoader-stage-' + [Guid]::NewGuid().ToString('N')
$proxyHash = '21FAFB3E49958E2B16721D57D5C1AF3EFCAAAE6D91A430BB6124A67E80F5FB42'
$runtimeHash = '3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA'

if (-not (Test-Path -LiteralPath (Join-Path $source 'Scripts\main.lua') -PathType Leaf)) {
    throw 'NNLoaderFiles\Runtime is incomplete. Extract the full ZIP again.'
}

if ((Test-Path -LiteralPath $proxy) -or (Test-Path -LiteralPath $ue4ss)) {
    Assert-Hash $proxy $proxyHash
    Assert-Hash (Join-Path $ue4ss 'UE4SS.dll') $runtimeHash
    if (-not (Test-Path -LiteralPath (Join-Path $mods 'shared\UEHelpers\UEHelpers.lua') -PathType Leaf)) {
        throw 'UE4SS is missing Mods\shared\UEHelpers. Restore that directory from the official ZIP.'
    }
    Write-Host 'Using the installed UE4SS 4.0.0.'
} else {
    foreach ($oldName in @('UE4SS.dll', 'xinput1_3.dll')) {
        if (Test-Path -LiteralPath (Join-Path $win64 $oldName)) {
            throw "Existing legacy loader file: $oldName. Install official UE4SS 4.0.0 first."
        }
    }
    $archive = Join-Path $PSScriptRoot 'UE4SS_v4.0.0.zip'
    Assert-Hash $archive '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45'
    $installStage = Join-Path $win64 $stageName
    try {
        $unpacked = Join-Path $installStage 'release'
        Expand-Archive -LiteralPath $archive -DestinationPath $unpacked
        $minimal = Join-Path $installStage 'ue4ss'
        $shared = Join-Path $minimal 'Mods\shared'
        New-Item -ItemType Directory -Path $shared -Force | Out-Null
        $releaseRoot = Join-Path $unpacked 'ue4ss'
        foreach ($name in @('UE4SS.dll', 'UE4SS-settings.ini', 'LICENSE')) {
            Copy-Item -LiteralPath (Join-Path $releaseRoot $name) -Destination $minimal
        }
        Copy-Item -LiteralPath (Join-Path $releaseRoot 'Mods\shared\UEHelpers') -Destination $shared -Recurse
        New-Item -ItemType File -Path (Join-Path $minimal 'Mods\mods.txt') | Out-Null

        [IO.Directory]::Move($minimal, $ue4ss)
        try {
            [IO.File]::Move((Join-Path $unpacked 'dwmapi.dll'), $proxy)
        } catch {
            [IO.Directory]::Move($ue4ss, $minimal)
            throw
        }
    } finally {
        Remove-InstallerStage $installStage $win64
    }
    Write-Host 'Installed official UE4SS 4.0.0.'
}

$rootMods = Join-Path $GameRoot 'Mods'
New-Item -ItemType Directory -Path $rootMods -Force | Out-Null
$stage = Join-Path $ue4ss $stageName
$backup = $null
try {
    Copy-Item -LiteralPath $source -Destination $stage -Recurse
    New-Item -ItemType File -Path (Join-Path $stage 'enabled.txt') -Force | Out-Null
    if (Test-Path -LiteralPath $target) {
        $marker = Join-Path $target 'nn-loader-owned.txt'
        if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) {
            throw "The directory $target already contains another mod. Move it to a different name before installing."
        }
        $backups = Join-Path $ue4ss 'NNModLoader-backups'
        New-Item -ItemType Directory -Path $backups -Force | Out-Null
        $backup = Join-Path $backups $stageName
        [IO.Directory]::Move($target, $backup)
    }
    try {
        [IO.Directory]::Move($stage, $target)
    } catch {
        if ($backup) { [IO.Directory]::Move($backup, $target) }
        throw
    }
} finally {
    Remove-InstallerStage $stage $ue4ss
}

$stive = Join-Path $rootMods 'stive'
$bundled = Join-Path $PSScriptRoot 'BundledMods\stive'
if (-not (Test-Path -LiteralPath $stive)) {
    $stiveStage = Join-Path $GameRoot $stageName
    try {
        Copy-Item -LiteralPath $bundled -Destination $stiveStage -Recurse
        $legacyConfig = Join-Path $mods 'NNDoorDraft\Scripts\config.lua'
        if (Test-Path -LiteralPath $legacyConfig -PathType Leaf) {
            Copy-Item -LiteralPath $legacyConfig -Destination (Join-Path $stiveStage 'Scripts\config.lua') -Force
        }
        [IO.Directory]::Move($stiveStage, $stive)
    } finally {
        Remove-InstallerStage $stiveStage $GameRoot
    }
}
if (Test-Path -LiteralPath (Join-Path $stive 'mod.ini') -PathType Leaf) {
    $legacy = Join-Path $mods 'NNDoorDraft'
    if (Test-Path -LiteralPath $legacy -PathType Container) {
        $backupRoot = Join-Path $ue4ss 'NNModLoader-backups'
        New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
        [IO.Directory]::Move($legacy, (Join-Path $backupRoot ('NNDoorDraft-' + [Guid]::NewGuid().ToString('N'))))
    }
}

Write-Host "NN Mod Loader $version installed. Put mod folders into Mods and press F6 in-game." -ForegroundColor Green
