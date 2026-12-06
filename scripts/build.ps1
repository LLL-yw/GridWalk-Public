<#
.SYNOPSIS
Build GridWalk using the tools already bundled with DevEco Studio.
.EXAMPLE
./scripts/build.ps1 -Task tasks
.EXAMPLE
./scripts/build.ps1 -DevEcoHome 'E:/DevEco Studio' -Task assembleHap
#>
[CmdletBinding()]
param(
  [string]$DevEcoHome = 'E:/DevEco Studio',
  [ValidateSet('tasks', 'assembleHap', 'assembleApp', 'clean')]
  [string]$Task = 'assembleHap',
  [ValidateSet('debug', 'release')]
  [string]$BuildMode = 'debug',
  [ValidateSet('default', 'networkTest')]
  [string]$Product = 'default'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$devEcoRoot = (Resolve-Path -LiteralPath $DevEcoHome).Path
$bundledNode = Join-Path $devEcoRoot 'tools/node/node.exe'
$bundledHvigor = Join-Path $devEcoRoot 'tools/hvigor/hvigor/bin/hvigor.js'
$sdkRoot = Join-Path $devEcoRoot 'sdk'
$jdkRoot = Join-Path $devEcoRoot 'jbr'

foreach ($requiredPath in @($bundledNode, $bundledHvigor, $sdkRoot, $jdkRoot)) {
  if (-not (Test-Path -LiteralPath $requiredPath)) {
    throw "Required bundled tool was not found: $requiredPath"
  }
}

# Call the bundled Hvigor CLI directly: its wrapper otherwise bootstraps pnpm.
# Resolve the already installed packages through workspace-only junctions and
# NODE_PATH, with no package manager installation or network download.
$cacheRoot = Join-Path $projectRoot '.cache'
$hvigorCache = Join-Path $cacheRoot 'hvigor'
$npmCache = Join-Path $cacheRoot 'npm'
$temporaryFiles = Join-Path $cacheRoot 'tmp'
foreach ($cachePath in @($hvigorCache, $npmCache, $temporaryFiles)) {
  New-Item -ItemType Directory -Force -Path $cachePath | Out-Null
}
$toolModules = Join-Path $cacheRoot 'bundled-tools/node_modules'
$toolPackageScope = Join-Path $toolModules '@ohos'
New-Item -ItemType Directory -Force -Path $toolPackageScope | Out-Null
foreach ($packageName in @('hvigor', 'hvigor-ohos-plugin')) {
  $installedPackage = Join-Path $devEcoRoot "tools/hvigor/$packageName"
  $packageLink = Join-Path $toolPackageScope $packageName
  if (-not (Test-Path -LiteralPath $packageLink)) {
    New-Item -ItemType Junction -Path $packageLink -Target $installedPackage | Out-Null
  }
  else {
    $linkItem = Get-Item -LiteralPath $packageLink
    if ($linkItem.LinkType -ne 'Junction' -or $linkItem.Target -ne $installedPackage) {
      throw "Bundled tool link points to a different installation: $packageLink"
    }
  }
}

$environmentNames = @(
  'DEVECO_SDK_HOME', 'HVIGOR_USER_HOME', 'NODE_HOME', 'NODE_PATH', 'JAVA_HOME',
  'npm_config_cache', 'PATH', 'TEMP', 'TMP'
)
$savedEnvironment = @{}
foreach ($environmentName in $environmentNames) {
  $savedEnvironment[$environmentName] = [Environment]::GetEnvironmentVariable($environmentName, 'Process')
}

Push-Location -LiteralPath $projectRoot
try {
  if ($Task -in @('assembleHap','assembleApp')) {
    $archivePython = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($archivePython) {
      & $archivePython.Source (Join-Path $projectRoot 'tools/practice-archive/bundle_versions.py')
      if ($LASTEXITCODE -ne 0) { throw 'Could not index the packaged race results.' }
    }
  }
  $env:DEVECO_SDK_HOME = $sdkRoot
  $env:HVIGOR_USER_HOME = $hvigorCache
  $env:NODE_HOME = Split-Path -Parent $bundledNode
  $env:NODE_PATH = $toolModules
  $env:JAVA_HOME = $jdkRoot
  $env:npm_config_cache = $npmCache
  $env:TEMP = $temporaryFiles
  $env:TMP = $temporaryFiles
  $env:PATH = "$env:NODE_HOME;$jdkRoot/bin;$devEcoRoot/tools/ohpm/bin;$env:PATH"

  $hvigorArguments = @(
    '--mode', 'module',
    '-p', "product=$Product",
    '-p', 'module=entry@default',
    '-p', "buildMode=$BuildMode",
    $Task,
    '--no-daemon'
  )
  if ($Task -eq 'assembleApp') {
    $hvigorArguments = @('--mode', 'project', '-p', "product=$Product", '-p', "buildMode=release", $Task, '--no-daemon')
  }
  & $bundledNode $bundledHvigor @hvigorArguments
  if ($LASTEXITCODE -ne 0) {
    throw "Hvigor task '$Task' failed with exit code $LASTEXITCODE."
  }
}
finally {
  Pop-Location
  foreach ($environmentName in $environmentNames) {
    [Environment]::SetEnvironmentVariable($environmentName, $savedEnvironment[$environmentName], 'Process')
  }
}
