# Adapter Behavior

`powershell-skills` currently ships four agent adapters:

- Codex: `adapters/codex/powershell-command-runner/SKILL.md`
- Claude Code: `adapters/claude-code/powershell-command-runner/SKILL.md`
- DeepSeek Harness (DSH): `adapters/dsh/powershell-command-runner/SKILL.md`
- Shared Agent Skills (Pi, Oh My Pi, and other Agent Skills runtimes): `adapters/agents/powershell-command-runner/SKILL.md`

All adapters point to the shared `core/` catalog and scripts. Adapter files should stay thin; reusable behavior belongs in `core/`.

The adapter `SKILL.md` files are generated from `templates/adapter/SKILL.template.md` plus per-adapter overrides in `templates/adapter/adapters.json`. Maintainers edit the template/config and run `npm run build:adapters`; CI runs `npm run check:adapters` so the committed copies cannot drift. Only the adapter-specific description, layout note, approval rule, invocation section, and extra stop rules differ per runtime.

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
dsh plugin --profile web add @agent-shells/powershell-skills@0.10.1
```

The version is pinned because DSH's pnpm profile skips versions published in the last 24 hours: within a day of a release, the unversioned command and `@latest` may resolve an older release (right after v0.7.0 they resolved 0.5.1, which has no DSH bundle and only prints `installed as a plain dependency, not a profile layer`). Pinned versions install immediately; after 24 hours the unversioned command resolves the newest release. Confirm the plugin entered the profile with `dsh --profile web --dump-config | Select-String powershell-command-runner`. The plugin imports `@deepseek-ai/dsh-skill-filesystem` through a `peerDependencies` range (`>=0.3.0-0 <0.4.0`), which the DSH host runtime provides. `powershell-skills doctor` reports a `dsh-plugin` check that lists active profiles and flags a dependency that is not registered as a profile bundle.

The plugin entry (`index.js`) mounts a dedicated `dsh-skill-filesystem` provider over the bundled `adapters/dsh/` directory, registering the same `powershell-command-runner` skill from the installed package. `cordis.patch.yml` inserts the plugin row into a profile composition. This is the installation contract used by community plugin indexes such as the awesome-dsh-plugin list.

The disk installer (`powershell-skills install dsh`) remains supported and unaffected.

## Shared Agent Skills (Pi, Oh My Pi, Pi Desktop)

The shared agents installer copies a self-contained skill to:

```text
%USERPROFILE%\.agents\skills\powershell-command-runner
```

Pi, Oh My Pi, Pi Desktop, and other runtimes that implement the [Agent Skills specification](https://agentskills.io/specification) scan the shared `~/.agents/skills` root (DSH also scans it as its `user-agents` layer). Set `AGENTS_HOME` to install to a non-default home. `pi`, `omp`, `oh-my-pi`, and `pi-desktop` are aliases for the `agents` install target.

When installed globally, the installer bundles `core/` inside the skill directory and rewrites core references to skill-relative `core/...` paths, because Agent Skills runtimes resolve skill-relative resources against the installed skill directory. The installed `SKILL.md` is written without a UTF-8 BOM so strict frontmatter parsers accept it.

`package.json` also declares a `pi` manifest (`"pi": { "skills": ["./adapters/agents"] }`) and the `pi-package` keyword, so Pi can load the same skill straight from the installed npm package:

```powershell
pi install npm:@agent-shells/powershell-skills
```

In that case the source adapter's `../../../core` references resolve inside the npm package (which ships `core/` at its root), so no copy step is needed. The package is eligible for the Pi package gallery.

## PI-Desktop plugin

PI-Desktop (Electron + Rust host + pi Agent Harness) has its own plugin marketplace at [plugins.aiuo.net](https://plugins.aiuo.net). This repository also ships a PI-Desktop plugin package (`.piplug`) built from `pi-desktop/` (manifest, entry, README), the generated `adapters/pi-desktop/powershell-command-runner/SKILL.md`, and the shared `core/` directory:

```powershell
npm run build:pi-desktop
# writes dist/pi-desktop/io.github.agent-shells.powershell-command-runner-<version>.piplug
```

The plugin contributes one skill through `contributes.skills` with the `agent.prompt.inject` permission. PI-Desktop loads skill bodies through its `Skill` tool, and the tool result states the document's location and that references are relative to it, so the bundled `core/...` paths resolve inside the installed plugin without any rewriting.

PI-Desktop also scans the shared `~/.agents/skills` root for user skills, so `powershell-skills install agents` provides the same skill there without the plugin. The `.piplug` is published to the marketplace as a GitHub Release asset (`publisher-release` mode); see `docs/releasing.md` for the batched release cadence.

## Refreshing Discovery

After installing or updating, restart the agent or start a new session so the skill index refreshes.

If automatic discovery does not happen in a current session, use an explicit prompt:

```text
Use $powershell-command-runner when working in Windows or PowerShell shell environments.
```

The goal is to improve first-pass command selection. The project cannot force every agent runtime to invoke a skill if that runtime does not support automatic or implicit skill discovery.
