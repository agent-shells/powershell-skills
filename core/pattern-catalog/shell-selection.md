# Shell Selection

status: active

## Trigger

Use when a command may be written with Bash, cmd.exe, PowerShell, or WSL syntax.

## Safe Shape

- Check the active shell before borrowing syntax from another platform.
- When the runtime provides a native PowerShell tool (for example Pi's built-in `powershell` tool, which prefers `pwsh.exe` and falls back to Windows PowerShell, or DSH's pwsh tool), use that tool for PowerShell commands and apply these rules on top of it.
- Confirm which PowerShell runs the script: Windows PowerShell 5.1 (`powershell.exe`) and PowerShell 7 (`pwsh`) differ. `$PSVersionTable.PSVersion` tells you where you are. `&&` / `||`, ternary `a ? b : c`, and `??` are PowerShell 7 only.
- In PowerShell, use cmdlets, semicolons, and PowerShell variable syntax.
- Treat `&&` as version-sensitive PowerShell syntax; avoid it unless the active shell and PowerShell version support it. Do not use Bash-only idioms such as POSIX command-substitution semantics, `rm -rf`, or unescaped path assumptions unless the active shell supports them.
- PowerShell subexpressions are valid PowerShell syntax; use them with PowerShell semantics.

## Failure Signals

- `The token '&&' is not a valid statement separator`
- `The term 'rm' is not recognized`
- path separators or quoting copied from Bash fail in PowerShell
