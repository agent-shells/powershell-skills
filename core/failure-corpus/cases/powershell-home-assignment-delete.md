# powershell-home-assignment-delete

- case_id: powershell-home-assignment-delete
- source: community-report (deepseek-harness discussions #16129, #15649; sanitized)
- date: 2026-12-20
- agent_runtime: DeepSeek Harness (DSH Desktop 0.3.0-rc.4, Windows 11, PowerShell 7)
- shell: PowerShell
- ps_version: 7-compatible
- symptom: Assigning to `$home` fails because it is a read-only automatic variable, but the script continues and a following recursive delete removes the real user profile.
- bad_command: `$home = Join-Path $env:TEMP 'isolated-home'; Remove-Item $home -Recurse -Force`
- error_excerpt: `Cannot overwrite variable HOME because it is read-only or constant` (non-terminating error; execution continues)
- root_cause: PowerShell variable names are case-insensitive; `$home` and `$HOME` are the same read-only automatic variable, and the assignment error is non-terminating by default.
- safe_pattern: Never assign to automatic variables; set `$ErrorActionPreference = 'Stop'`; build temp paths from `$env:TEMP` / `[IO.Path]::GetTempPath()`; resolve and assert recursive delete targets before `Remove-Item -LiteralPath`.
- linked_pattern: `core/pattern-catalog/powershell-variables.md`
- regression_test: `core/tests/run-smoke.ps1` (Test-AgentScript.ps1 cases)
- status: classified
