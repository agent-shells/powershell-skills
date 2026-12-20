param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$ScriptPath = $null,
    [AllowNull()]
    [AllowEmptyString()]
    [string]$Text = $null,
    [ValidateSet("5.1", "7")]
    [string]$PowerShellVersion = "5.1"
)

$ErrorActionPreference = "Stop"

function Set-AgentUtf8Output {
    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
        [Console]::OutputEncoding = $utf8NoBom
        $script:OutputEncoding = $utf8NoBom
    }
    catch {}
}

Set-AgentUtf8Output

function Write-JsonResult {
    param($Value, [int]$ExitCode)
    $Value | ConvertTo-Json -Depth 8 -Compress
    exit $ExitCode
}

function New-Finding {
    param([string]$Rule, [string]$Severity, [int]$Line, [string]$Excerpt, [string]$Message)
    @{ rule = $Rule; severity = $Severity; line = $Line; excerpt = $Excerpt; message = $Message }
}

function Remove-QuotedSegments {
    param([string]$Line)
    $result = [regex]::Replace($Line, "'(?:''|[^'])*'", "")
    $result = [regex]::Replace($result, '"(?:`[\s\S]|[^"`])*"', "")
    return $result
}

if (-not [string]::IsNullOrWhiteSpace($ScriptPath)) {
    if (-not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) {
        Write-JsonResult @{ status = "error"; exit_code = 1; classification = "script-preflight"; reason = "ScriptPath does not exist: $ScriptPath"; findings = @(); finding_count = 0 } 1
    }
    $resolvedPath = (Resolve-Path -LiteralPath $ScriptPath).ProviderPath
    $scriptText = Get-Content -LiteralPath $resolvedPath -Raw
}
elseif (-not [string]::IsNullOrWhiteSpace($Text)) {
    $scriptText = $Text
}
else {
    Write-JsonResult @{ status = "error"; exit_code = 1; classification = "script-preflight"; reason = "Provide -ScriptPath or -Text"; findings = @(); finding_count = 0 } 1
}

$lines = @($scriptText -split "\r?\n")
$findings = New-Object System.Collections.ArrayList
$validationPattern = 'Resolve-Path|GetFullPath|Test-Path'

for ($i = 0; $i -lt $lines.Count; $i++) {
    $rawLine = [string]$lines[$i]
    $lineNo = $i + 1
    $excerpt = $rawLine.Trim()
    if ($excerpt.Length -gt 160) { $excerpt = $excerpt.Substring(0, 160) + "..." }
    $code = Remove-QuotedSegments -Line $rawLine

    $autoMatch = [regex]::Match($rawLine, '(?i)\$\{?(home|profile|pwd|pid|host|error|input|args|matches|lastexitcode|psversiontable|myinvocation|nestedpromptlevel|stacktrace|foreach|switch|shellid|true|false|null)\}?\s*=')
    if ($autoMatch.Success) {
        $name = $autoMatch.Groups[1].Value
        [void]$findings.Add((New-Finding -Rule "automatic-variable-assignment" -Severity "high" -Line $lineNo -Excerpt $excerpt -Message ('Assigning to automatic variable ${0} (read-only, case-insensitive: $home is $HOME, the real user profile on Windows). The assignment fails as a non-terminating error and the next statement still runs. Use $env:TEMP or [IO.Path]::GetTempPath() for temp paths; see core/pattern-catalog/powershell-variables.md.' -f $name)))
    }

    if (($code -match '(?i)\b(Remove-Item|rm|ri|del|erase|rd|rmdir)\b') -and ($code -match '(?i)-Recurse\b')) {
        $hasRiskyTarget = ($rawLine -match '\$|[*?]')
        $validatedBefore = ($code -match $validationPattern)
        if (-not $validatedBefore) {
            for ($j = 0; $j -lt $i; $j++) {
                if ([string]$lines[$j] -match $validationPattern) { $validatedBefore = $true; break }
            }
        }
        if ($hasRiskyTarget -and (-not $validatedBefore)) {
            [void]$findings.Add((New-Finding -Rule "destructive-delete-unverified" -Severity "high" -Line $lineNo -Excerpt $excerpt -Message 'Recursive delete uses a variable or wildcard target without an earlier Resolve-Path, GetFullPath, or Test-Path validation. A failed assignment (for example $home) leaves the real path in place. Resolve and assert the target is inside the workspace first, then use Remove-Item -LiteralPath.'))
        }
        if ($hasRiskyTarget -and ($code -notmatch '(?i)-LiteralPath\b')) {
            [void]$findings.Add((New-Finding -Rule "destructive-delete-without-literal-path" -Severity "medium" -Line $lineNo -Excerpt $excerpt -Message 'Recursive delete on a variable or wildcard target should pass -LiteralPath after validation.'))
        }
    }

    if (($PowerShellVersion -eq "5.1") -and ($code -match '&&|\|\|')) {
        [void]$findings.Add((New-Finding -Rule "bash-operator-powershell-5-1" -Severity "high" -Line $lineNo -Excerpt $excerpt -Message 'The && and || chain operators are not valid in Windows PowerShell 5.1 (parser error: The token is not a valid statement separator). Use a semicolon, or an if ($LASTEXITCODE -eq 0) block, or run the script with pwsh 7.'))
    }

    if ($code -match '(?i)\b(Out-File|Set-Content|Add-Content)\b') {
        if ($PowerShellVersion -eq "5.1") {
            if ($code -match '(?i)-Encoding\s+UTF8\b') {
                [void]$findings.Add((New-Finding -Rule "bom-write-risk" -Severity "medium" -Line $lineNo -Excerpt $excerpt -Message 'Windows PowerShell 5.1 -Encoding UTF8 writes a UTF-8 BOM (Out-File defaults to UTF-16LE). Readers such as JSON.parse can fail on the BOM. Write BOM-less UTF-8 with [IO.File]::WriteAllText($path, $text, [Text.UTF8Encoding]::new($false)), or use -Encoding utf8NoBOM on PowerShell 7.'))
            }
            elseif ($code -notmatch '(?i)-Encoding\b') {
                [void]$findings.Add((New-Finding -Rule "implicit-write-encoding" -Severity "low" -Line $lineNo -Excerpt $excerpt -Message 'Set-Content or Out-File without -Encoding uses a version-dependent default on Windows PowerShell 5.1 (Out-File: UTF-16LE; Set-Content: ANSI). Specify BOM-less UTF-8 or use [IO.File]::WriteAllText with UTF8Encoding($false).'))
            }
        }
        elseif ($code -match '(?i)-Encoding\s+utf8BOM\b') {
            [void]$findings.Add((New-Finding -Rule "bom-write-risk" -Severity "medium" -Line $lineNo -Excerpt $excerpt -Message 'Explicit utf8BOM writes a UTF-8 BOM that can break JSON.parse and other readers; prefer utf8NoBOM or BOM-less UTF-8.'))
        }
    }
}

$high = @($findings | Where-Object { $_.severity -eq "high" }).Count
$medium = @($findings | Where-Object { $_.severity -eq "medium" }).Count
$low = @($findings | Where-Object { $_.severity -eq "low" }).Count
if ($high -gt 0) { $risk = "high" } elseif ($medium -gt 0) { $risk = "medium" } elseif ($low -gt 0) { $risk = "low" } else { $risk = "none" }
if ($high -gt 0) { $status = "error" } else { $status = "success" }
$exitCode = if ($high -gt 0) { 1 } else { 0 }
$payload = @{
    status = $status
    exit_code = $exitCode
    classification = "script-preflight"
    target_powershell_version = $PowerShellVersion
    risk_level = $risk
    finding_count = $findings.Count
    summary = "$high high, $medium medium, $low low"
    findings = @($findings)
}
if ($resolvedPath) { $payload.script_path = $resolvedPath }
Write-JsonResult $payload $exitCode
