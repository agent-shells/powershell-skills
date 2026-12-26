param(
    [switch]$Check
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).ProviderPath
$PackagePath = Join-Path $RepoRoot "package.json"

function Write-JsonResult {
    param($Value, [int]$ExitCode)

    $Value | ConvertTo-Json -Depth 8 -Compress
    exit $ExitCode
}

$package = [IO.File]::ReadAllText($PackagePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$version = [string]$package.version

$targets = @("README.md", "README.zh.md", "docs\adapters.md")
$packagePinPattern = '(@agent-shells/powershell-skills@)(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)'
$githubPinPattern = '(github:agent-shells/powershell-skills#v)(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)'
$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

$changed = New-Object System.Collections.ArrayList
$mismatches = New-Object System.Collections.ArrayList

foreach ($target in $targets) {
    $path = Join-Path $RepoRoot $target
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }

    $text = [IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    $found = @()
    foreach ($match in [regex]::Matches($text, $packagePinPattern)) { $found += $match.Groups[2].Value }
    foreach ($match in [regex]::Matches($text, $githubPinPattern)) { $found += $match.Groups[2].Value }
    foreach ($foundVersion in $found) {
        if ($foundVersion -ne $version) {
            [void]$mismatches.Add([ordered]@{ file = $target; found = $foundVersion; expected = $version })
        }
    }

    $updated = [regex]::Replace($text, $packagePinPattern, ('${1}' + $version))
    $updated = [regex]::Replace($updated, $githubPinPattern, ('${1}' + $version))
    if ($updated -ne $text) {
        if (-not $Check) {
            [IO.File]::WriteAllText($path, $updated, $utf8NoBom)
        }
        [void]$changed.Add($target)
    }
}

if ($Check) {
    if ($mismatches.Count -gt 0) {
        Write-JsonResult ([ordered]@{ status = "error"; version = $version; mismatches = @($mismatches) }) 1
    }
    Write-JsonResult ([ordered]@{ status = "ok"; version = $version; checked = $targets }) 0
}

if ($changed.Count -gt 0) {
    Write-JsonResult ([ordered]@{ status = "updated"; version = $version; updated = @($changed) }) 0
}
Write-JsonResult ([ordered]@{ status = "ok"; version = $version; updated = @() }) 0