# Adapter Behavior

`powershell-skills` currently ships three agent adapters:

- Codex: `adapters/codex/powershell-command-runner/SKILL.md`
- Claude Code: `adapters/claude-code/powershell-command-runner/SKILL.md`
- DeepSeek Harness (DSH): `adapters/dsh/powershell-command-runner/SKILL.md`

All adapters point to the shared `core/` catalog and scripts. Adapter files should stay thin; reusable behavior belongs in `core/`.

## Codex

The global installer copies a self-contained skill to:

```text
%USERPROFILE%\.codex\skills\powershell-command-runner
```

The adapter description is written to trigger on Windows, PowerShell, Windows shell tasks, external CLI calls, `.ps1` execution, path handling, encoding-sensitive output, filesystem operations, and command failure debugging.

The Codex adapter also includes:

```text
adapters/codex/powershell-command-runner/agents/openai.yaml
```

That metadata enables implicit invocation on OpenAI-compatible agent surfaces that honor it.

## Claude Code

The global installer copies a self-contained skill to:

```text
%USERPROFILE%\.claude\skills\powershell-command-runner
```

The Claude Code adapter is written for personal skill discovery and can also be invoked directly:

```text
/powershell-command-runner
```

When installed globally, the installer rewrites core references to use `${CLAUDE_SKILL_DIR}/core` so the skill remains self-contained outside the repository.

## DeepSeek Harness (DSH)

The global installer copies a self-contained skill to:

```text
%USERPROFILE%\.dsh\skills\powershell-command-runner
```

DSH discovers skills from `~/.dsh/skills` (user), `<project>/.dsh/skills` or `<project>/.agents/skills` (project), and `~/.agents/skills` (shared user root). Set `DSH_HOME` to install to a non-default home.

When installed globally, the installer bundles `core/` inside the skill directory and rewrites core references to skill-relative `core/...` paths, because DSH resolves skill-relative resources against the installed skill directory.

## DeepSeek Harness plugin bundle

The npm package also declares a `dsh.bundle` manifest, so it installs as a DSH plugin:

```powershell
dsh plugin --profile web add @agent-shells/powershell-skills@0.8.0
```

The version is pinned because DSH's pnpm profile skips versions published in the last 24 hours; see the README for details. The plugin imports `@deepseek-ai/dsh-skill-filesystem` through a `peerDependencies` range (`>=0.3.0-0 <0.4.0`), which the DSH host runtime provides. `powershell-skills doctor` reports a `dsh-plugin` check that lists active profiles and flags a dependency that is not registered as a profile bundle.

The plugin entry (`index.js`) mounts a dedicated `dsh-skill-filesystem` provider over the bundled `adapters/dsh/` directory, registering the same `powershell-command-runner` skill from the installed package. `cordis.patch.yml` inserts the plugin row into a profile composition. This is the installation contract used by community plugin indexes such as the awesome-dsh-plugin list.

The disk installer (`powershell-skills install dsh`) remains supported and unaffected.

## Refreshing Discovery

After installing or updating, restart the agent or start a new session so the skill index refreshes.

If automatic discovery does not happen in a current session, use an explicit prompt:

```text
Use $powershell-command-runner when working in Windows or PowerShell shell environments.
```

The goal is to improve first-pass command selection. The project cannot force every agent runtime to invoke a skill if that runtime does not support automatic or implicit skill discovery.
