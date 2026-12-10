param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'deploy.config.ps1'),
    [switch]$SkipInstall
)

$ErrorActionPreference = 'Stop'

$defaultConfig = @{
    QgisPluginsPath     = (Join-Path $env:APPDATA 'QGIS\QGIS3\profiles\default\python\plugins')
    PluginDirectoryName = 'qgis_itv_plugin'
}

$config = @{}
foreach ($key in $defaultConfig.Keys) {
    $config[$key] = $defaultConfig[$key]
}

if (Test-Path -LiteralPath $ConfigPath) {
    . $ConfigPath
    if ($DeployConfig) {
        foreach ($key in $DeployConfig.Keys) {
            $config[$key] = $DeployConfig[$key]
        }
    }
}

$sourceDir = $PSScriptRoot
$targetRoot = $config['QgisPluginsPath']
$pluginDirName = $config['PluginDirectoryName']

$versionLine = Select-String -LiteralPath (Join-Path $sourceDir 'metadata.txt') -Pattern '^version=(.+)$' | Select-Object -First 1
if (-not $versionLine) {
    throw "Version introuvable dans metadata.txt"
}
$version = $versionLine.Matches[0].Groups[1].Value.Trim()
$zipPath = Join-Path $sourceDir "GeoITV-$version.zip"

$excludeDirs = @('.git', '__pycache__', 'source', '.pytest_cache', '.mypy_cache', '.ruff_cache', '.cache', 'sce', 'extras', 'tools')
$excludeFiles = @('make.bat', 'Makefile', 'deploy.ps1', 'deploy.config.ps1', 'deploy.config.example.ps1', 'pb_tool.cfg', 'pylintrc')
$excludePatterns = @('deploy.config*.ps1', '*.zip', '*.pyc', '*.pyo', '*.bak', 'bandit*.json', '_icon_*')

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-PluginFiles {
    param([string]$Directory)
    foreach ($item in Get-ChildItem -LiteralPath $Directory -Force) {
        # Fichiers et dossiers cachés (.git, .doctrees, .buildinfo, .gitignore...) exclus de l'archive
        if ($item.Name.StartsWith('.')) { continue }
        if ($item.PSIsContainer) {
            if ($excludeDirs -notcontains $item.Name) {
                Get-PluginFiles -Directory $item.FullName
            }
            continue
        }
        if ($excludeFiles -contains $item.Name) { continue }
        $skip = $false
        foreach ($pattern in $excludePatterns) {
            if ($item.Name -like $pattern) { $skip = $true; break }
        }
        if (-not $skip) { $item }
    }
}

if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

Write-Host "Creation de l'archive: $zipPath"
$basePath = (Resolve-Path -LiteralPath $sourceDir).Path.TrimEnd('\')
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in Get-PluginFiles -Directory $sourceDir) {
        $relative = $file.FullName.Substring($basePath.Length + 1).Replace('\', '/')
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $file.FullName, "$pluginDirName/$relative", [System.IO.Compression.CompressionLevel]::Optimal
        )
    }
}
finally {
    $zip.Dispose()
}

if ($SkipInstall) {
    Write-Host "Archive creee (installation ignoree)."
    return
}

if (-not (Test-Path -LiteralPath $targetRoot)) {
    throw "Le dossier cible n'existe pas: $targetRoot"
}

$targetDir = Join-Path $targetRoot $pluginDirName
Write-Host "Deploiement: $zipPath -> $targetDir"

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("geoitv_" + [guid]::NewGuid().ToString('N'))
try {
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $tempDir)
    if (Test-Path -LiteralPath $targetDir) {
        Remove-Item -LiteralPath $targetDir -Recurse -Force
    }
    Move-Item -LiteralPath (Join-Path $tempDir $pluginDirName) -Destination $targetDir
}
finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force
    }
}

Write-Host "Deploiement termine (version $version). Rechargez le plugin ou redemarrez QGIS."
