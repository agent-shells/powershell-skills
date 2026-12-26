# Windows Failures and Safe Shapes

These are recurring failure shapes the skill targets. Error excerpts come from smoke-test fixtures and the [failure corpus](../core/failure-corpus/cases/); the matching guidance lives in the [pattern catalog](../core/pattern-catalog/).

| Failing shape | What you see | Safer shape |
| --- | --- | --- |
| `$home = Join-Path $env:TEMP 'isolated-home'; Remove-Item $home -Recurse -Force` | `Cannot overwrite variable HOME because it is read-only or constant` (non-terminating; the delete still runs) | Never assign automatic variables (`$home` is `$HOME`, the read-only profile path). Set `$ErrorActionPreference = 'Stop'`, use `$env:TEMP`, and run `Test-AgentScript.ps1` before executing generated scripts. |
| `git status && npm test` in Windows PowerShell 5.1 | `The token '&&' is not a valid statement separator in this version.` | Use `;` or `if ($LASTEXITCODE -eq 0) { ... }`; avoid Bash-only `rm -rf`. |
| `rg MARKER C:\Projects\example` when `rg` is not installed | `The term 'rg' is not recognized` | Run `Get-Command rg` first, or fall back to `Select-String`. |
| `Get-Content C:\Projects\example path\file.txt` | `Cannot find path` | Quote the path and use `-LiteralPath 'C:\Projects\example path\file.txt'`. |
| `$rows = foreach ($x in $items) { [pscustomobject]@{ name=$x } } \| Format-Table` | `An empty pipe element is not allowed.` | Assign the `foreach` output first, then pipe `$rows`. |
| `python -c "print('中文输出')"` | `UnicodeEncodeError` or mojibake | Set `PYTHONIOENCODING=utf-8` and `PYTHONUTF8=1`. |
| `Remove-Item $target -Recurse -Force` on a computed or wildcarded target | destructive command without resolved target verification | Resolve and verify the target inside the workspace first, then use `-LiteralPath`. |
| A command that hangs or leaves child processes running | command never returns | Run it through `Invoke-AgentCommand.ps1` with a positive `timeout_seconds`; exit code `124` means timed out. |
| Retrying the same command after a failure | same command text is retried unchanged | Classify first with `Classify-AgentFailure.ps1`; change the shape, and stop after the second failed shape. |

Routine read-only cmdlets (`Test-Path`, `Resolve-Path`, `Get-Item`, `Get-ChildItem`, `Get-Content`, `Get-Command`, `Get-Location`, `Get-Process`, `Get-Service`, `Select-String`) run through the allowlisted `Invoke-AgentPowerShell.ps1`; external applications run through `Invoke-AgentCommand.ps1`. See [helper scripts](helpers.md) and [the security model](security-model.md).