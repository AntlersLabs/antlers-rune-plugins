<#
.SYNOPSIS
Install the Antlers Labs Rune plugins into OpenCode Rune's user plugins folder.

.PARAMETER Channel
Which OpenCode Rune profile to install into: auto, dev, stable, beta or debug.
auto uses the only existing profile, or dev when none exists.

.PARAMETER Dest
Install into this profile folder directly (the folder that holds plugins/).

.EXAMPLE
pwsh ./install.ps1

.EXAMPLE
pwsh ./install.ps1 -Channel stable
#>
[CmdletBinding()]
param(
    [ValidateSet('auto', 'dev', 'stable', 'beta', 'debug')]
    [string]$Channel = 'auto',

    [string]$Dest = ''
)

$ErrorActionPreference = 'Stop'

$Root = $PSScriptRoot
$Plugins = @('git', 'secrets', 'duck')
$Base = $env:APPDATA
if (-not $Base) {
    throw 'APPDATA is not set; this script is for Windows.'
}

function Get-Suffix([string]$Name) {
    switch ($Name) {
        'dev' { return '' }
        'stable' { return '.stable' }
        'beta' { return '.beta' }
        'debug' { return '.debug' }
        default { throw "Unknown channel: $Name" }
    }
}

if ($Dest -ne '') {
    $Target = $Dest
}
elseif ($Channel -eq 'auto') {
    $Found = @(
        @('dev', 'stable', 'beta', 'debug') | Where-Object {
            Test-Path (Join-Path $Base ('rune-opencode' + (Get-Suffix $_)))
        }
    )
    if ($Found.Count -eq 0) {
        $Channel = 'dev'
        $Target = Join-Path $Base 'rune-opencode'
        Write-Host 'No Rune profile found; using the dev profile.'
    }
    elseif ($Found.Count -eq 1) {
        $Channel = $Found[0]
        $Target = Join-Path $Base ('rune-opencode' + (Get-Suffix $Channel))
    }
    else {
        throw "Multiple Rune profiles found: $($Found -join ', '). Choose one with -Channel dev|stable|beta|debug."
    }
}
else {
    $Target = Join-Path $Base ('rune-opencode' + (Get-Suffix $Channel))
}

$PluginsDir = Join-Path $Target 'plugins'
Write-Host 'Installing Antlers Labs Rune plugins'
Write-Host "  from:    $(Join-Path $Root 'plugins')"
Write-Host "  into:    $PluginsDir"
Write-Host "  profile: $Channel"

New-Item -ItemType Directory -Force -Path $PluginsDir | Out-Null
foreach ($p in $Plugins) {
    $Source = Join-Path $Root "plugins/$p"
    if (-not (Test-Path (Join-Path $Source 'plugin.toml'))) {
        throw "Missing $Source/plugin.toml"
    }
    $Final = Join-Path $PluginsDir $p
    if (Test-Path $Final) {
        Remove-Item -Recurse -Force $Final
    }
    Copy-Item -Recurse -Force $Source $Final
    Write-Host "  installed $p"
}

Write-Host ''
Write-Host 'Done. Restart OpenCode Rune and click Enable when it asks about each plugin.'
