# Helper Scripts

The helper scripts live in `core/scripts/`. They are designed for agent use and return structured output where practical.

## Discovery and Diagnosis

- `Test-AgentCommand.ps1`: checks command availability and returns structured JSON.
- `Resolve-AgentPath.ps1`: resolves paths with spaces, non-ASCII names, and `-LiteralPath`-safe behavior.
- `Classify-AgentFailure.ps1`: maps common PowerShell and Windows command errors to failure classes (including mojibake/U+FFFD as `encoding` and DSH `PERSISTENT_PWSH_TIMEOUT` / `PTY shell exited` as `timeout-and-process`).
- `Test-AgentScript.ps1`: static preflight for a generated PowerShell script (`-ScriptPath`) or inline snippet (`-Text`); flags automatic-variable assignments (`$home`), recursive deletes on variable/wildcard targets without prior `Resolve-Path`/`GetFullPath`/`Test-Path`, `&&`/`||` under a PowerShell 5.1 target, and BOM-risky writes. Returns JSON; exits 1 when high-severity findings exist.

## External Application Runner

`Invoke-AgentCommand.ps1` runs external applications from structured JSON specs.

It supports:

- explicit executable path or command name
- argument arrays
- working directory
- environment overrides
- UTF-8 stdout and stderr capture
- timeout handling
- process-tree cleanup
- JSON result output

It intentionally rejects PowerShell cmdlets, aliases, and functions. Use the read-only PowerShell helper for supported cmdlets.

## Read-Only PowerShell Helper

`Invoke-AgentPowerShell.ps1` runs a constrained set of read-only PowerShell cmdlets from structured JSON specs.

V0.5 allowlist:

- `Test-Path`
- `Resolve-Path`
- `Get-Item`
- `Get-ChildItem`
- `Get-Content`
- `Get-Command`
- `Get-Location`
- `Get-Process`
- `Get-Service`
- `Select-String`

It rejects aliases, functions, unknown cmdlets, unknown parameters, unsupported parameter shapes, and destructive risk.

## Agent Experience Store (Local-Only)

Agents maintain a private local experience store under `~/.powershell-skills/experience/` (`POWERSHELL_SKILLS_HOME` overrides the root; `POWERSHELL_SKILLS_EXPERIENCE=off` disables recording). It never leaves the machine: no network calls, no transcripts, no command arguments.

- `Invoke-AgentCommand.ps1` and `Invoke-AgentPowerShell.ps1` append an anonymous event to `events.jsonl` whenever they return `status: "error"`: `ts, helper, category, exit_code, timed_out, risk, shell, ps_version, skill_version`.
- `Add-AgentLesson.ps1 -Category <classification> -Symptom "<text>" -SafePattern "<text>" [-PatternRef "<path>"]` records a model-reported lesson in `lessons.jsonl`; repeated reports for the same category and safe pattern increment `hits`.
- `Get-AgentExperience.ps1 [-Category <classification>] [-Limit <n>]` returns compact Top-N summaries (one-line style, never the whole store).
- `Get-AgentExperienceReport.ps1 [-Days <n>]` produces a local review: category counts for the recent window versus the previous window, promotion candidates, and unverified model-only lessons.
- `Optimize-AgentExperience.ps1 [-Apply] [-MaxEvents <n>] [-MaxLessons <n>]` previews (default) or applies compaction: deduplicates lessons, trims events to the newest 1000, and caps lessons at 200.
- `Export-AgentExperience.ps1 -Id <id>` drafts a sanitized failure-corpus entry (`status: raw`) for the human to review and submit manually.

Evidence model: entries written by `Add-AgentLesson.ps1` start as `proposed`; they become `confirmed` only after two helper-recorded failures of the same category occur after the lesson was first seen. Model self-reports never confirm a lesson by themselves. Text fields are sanitized on write (user profile, temp, computer name, token shapes, `key=value` secrets) and again on export.

## Runner Boundary

Use this split:

- external application or `.exe`: `Invoke-AgentCommand.ps1`
- allowlisted read-only cmdlet: `Invoke-AgentPowerShell.ps1`
- generated PowerShell script with variable assignments or deletes: `Test-AgentScript.ps1` static preflight first, then normal agent shell execution
- general PowerShell script logic: normal agent shell execution with the adapter guidance

The project does not provide a general-purpose destructive command runner.
