# PowerShell Variables and Error Actions

status: active

## Trigger

Use before assigning variables in PowerShell, or in any multi-step script where a failed statement must stop the next step. Pay special attention to automatic variables: `$HOME`, `$PROFILE`, `$PWD`, `$PID`, `$HOST`, `$ERROR`, `$INPUT`, `$ARGS`, `$MATCHES`, `$LASTEXITCODE`, `$PSVersionTable`, `$MyInvocation`, `$NestedPromptLevel`, `$StackTrace`, `$foreach`, `$switch`, `$true`, `$false`, `$null`, `$?`.

## Safe Shape

- PowerShell variable names are case-insensitive: `$home` and `$HOME` are the same read-only automatic variable, and on Windows it points at the real user profile. Never assign to automatic variables.
- Build temporary directories from `$env:TEMP` or `[IO.Path]::GetTempPath()` with `New-Item -ItemType Directory`; do not try to repurpose `$home`.
- PowerShell errors are non-terminating by default, so a failed assignment does not stop the script. Set `$ErrorActionPreference = 'Stop'` at the top of dependent scripts, and use `-ErrorAction Stop` on cmdlets whose failure must stop execution.
- Check `$LASTEXITCODE` or `$?` explicitly after external commands before acting on their output.
- Validate every recursive delete target first: `Resolve-Path -LiteralPath` or `[IO.Path]::GetFullPath`, assert it is inside the intended workspace, then call `Remove-Item -LiteralPath`. Never pass a computed or unverified variable to `-Recurse`.
- Before executing a generated script that assigns variables or deletes files, run `core/scripts/Test-AgentScript.ps1` (static checks only; it never runs the script).

## Failure Signals

- `Cannot overwrite variable HOME because it is read-only or constant`
- `is read-only or constant` / `A variable that cannot be overwritten`
- a script continues after a failed assignment and then runs `Remove-Item`
- `Remove-Item -Recurse` on a path built from an unverified variable or wildcard
