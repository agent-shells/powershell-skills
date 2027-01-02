# PowerShell Command Runner (PI-Desktop plugin)

PowerShell skills and guardrails for reliable Windows command execution by AI agents.

This plugin contributes one skill document (`powershell-command-runner`) plus the shared `core/` helper scripts, pattern catalog, execution contract, and sanitized failure corpus. When the agent loads the skill, the `Skill` tool result states the document's location and that references are relative to it, so the bundled `core/...` paths resolve inside the installed plugin.

## What it does

- Guides the agent through Windows/PowerShell command shapes: quoting, paths with spaces or non-ASCII characters, PowerShell 5.1 vs 7 differences, encoding, timeouts, and process cleanup.
- Routes to helper scripts in `core/scripts/`: tool discovery, path resolution, failure classification, bounded external command running, allowlisted read-only PowerShell running, and static preflight for generated scripts.
- Maintains a local, agent-maintained experience pack under `~/.powershell-skills/experience/` (local-only; nothing is uploaded).

## Boundaries

- Permission: `agent.prompt.inject` only. No network access, no background services. The plugin process writes no files at load time; the helper scripts maintain the local experience store under `~/.powershell-skills/experience/` described above, and `POWERSHELL_SKILLS_EXPERIENCE=off` disables recording.
- Helper scripts run only through the host's normal command tools; the plugin itself executes nothing at load time.
- Destructive commands still require validation outside the runner.

## Source and releases

- Source: <https://github.com/agent-shells/powershell-skills>
- The `.piplug` is built from `pi-desktop/` plus the generated `adapters/pi-desktop/` skill and `core/` by `scripts/build-pi-desktop-plugin.cjs` (`npm run build:pi-desktop`).
- PI-Desktop also scans the shared `~/.agents/skills` root, so `powershell-skills install agents` (npm package) provides the same skill without this plugin.