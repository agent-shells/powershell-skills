# powershell-skills

中文 | [English](README.md)

**面向 AI agent 的 PowerShell 技能与护栏，让 Windows 上的命令执行更可靠。**

[![npm version](https://img.shields.io/npm/v/@agent-shells/powershell-skills.svg)](https://www.npmjs.com/package/@agent-shells/powershell-skills)
[![GitHub release](https://img.shields.io/github/v/release/agent-shells/powershell-skills)](https://github.com/agent-shells/powershell-skills/releases)
[![CI](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![powershell-skills 演示：带空格的 Windows 路径报错，powershell-command-runner 技能给出指引，然后 Get-Content -LiteralPath 成功](https://raw.githubusercontent.com/agent-shells/powershell-skills/main/docs/assets/powershell-skills-demo.gif)

*演示（4 帧）：带空格的路径在 Windows PowerShell 5.1 上失败 → `powershell-command-runner` 给出指引 → `-LiteralPath` 修复 → 安装命令。*

通用编码 agent 在 Windows 和 PowerShell 上往往不如 Linux / macOS shell 顺手。本项目为 agent 提供一套小而经过测试的运行时辅助：面向 agent 的技能、安全的命令形态、兼容性检查、本地自维护的经验包以及辅助脚本，用来减少常见的 Windows 命令失败。

**快速跳转：** [安装](#安装) · [功能特性](#功能特性) · [Windows 常见失败](#windows-常见失败与安全写法) · [本地经验](#本地经验) · [文档](#文档)

## 安装

### DeepSeek Harness（DSH 插件）

```powershell
dsh plugin --profile web add @agent-shells/powershell-skills@0.10.1
```

固定版本是因为 DSH 的 pnpm profile 会跳过最近 24 小时内发布的版本。可用 `dsh --profile web --dump-config | Select-String powershell-command-runner` 或 `powershell-skills doctor` 确认。详情见 [适配器文档](docs/adapters.md#deepseek-harness-plugin-bundle)。

### Pi 包（Pi、Oh My Pi、Pi Desktop）

```powershell
pi install npm:@agent-shells/powershell-skills
```

通过 `pi.skills` 直接从 npm 包加载 `powershell-command-runner`。对于只扫描 `~/.agents/skills` 的运行时，仍可使用 `powershell-skills install agents`。

### npm CLI：Codex、Claude Code、DSH 与共享 agents

```powershell
npm install -g @agent-shells/powershell-skills
powershell-skills install all   # 或：install codex | claude-code | dsh | agents
powershell-skills doctor        # 加 --env 输出 Windows 编码/运行时环境快照
powershell-skills update        # 仅显式更新
```

从指定 tag 安装：`npm install -g github:agent-shells/powershell-skills#v0.10.1`。各适配器路径与安装说明见 [适配器文档](docs/adapters.md)。

## 功能特性

- **适配器**：Codex（`~/.codex/skills`）、Claude Code（`~/.claude/skills`）、DeepSeek Harness（`~/.dsh/skills`）以及共享的 Agent Skills（`~/.agents/skills`，面向 Pi、Oh My Pi、Pi Desktop 和 DSH）；包含 DSH 插件包与 Pi 包画廊清单。
- **`powershell-skills` CLI**：安装、更新与 doctor 诊断工作流。
- **辅助脚本**（`core/scripts/`）：`Test-AgentCommand.ps1`、`Resolve-AgentPath.ps1`、`Classify-AgentFailure.ps1`、`Invoke-AgentCommand.ps1`（受控外部应用）、`Invoke-AgentPowerShell.ps1`（白名单只读 cmdlet）、`Test-AgentScript.ps1`（生成脚本的静态预检）。
- **本地经验包（由 agent 自维护）**：辅助脚本失败会自动追加脱敏事件；agent 负责记录经验、周期复盘、压缩整理并生成可手动投稿的草稿——全部在本地完成，不上传。
- **共享资产**：执行契约、模式目录和脱敏的失败语料。
- **已在 Windows PowerShell 5.1 和 PowerShell 7 上通过 GitHub Actions CI 验证。**

## 触发方式

适配器是为 agent 编写的，不需要人手动给每条命令加前缀。各运行时会从自己的 skills 根目录发现 `powershell-command-runner`（见 [功能特性](#功能特性)）；如果当前会话技能索引未刷新，请重启 agent 或新建会话。详情见 [docs/adapters.md](docs/adapters.md)。

## 兼容性

已在 Windows PowerShell 5.1（`powershell.exe`）、PowerShell 7（`pwsh`）以及 npm CLI 所需的 Node.js 18+ 上测试。PowerShell 脚本仍是兼容性的唯一事实来源；参见 [docs/compatibility.md](docs/compatibility.md)。

## Windows 常见失败与安全写法

报错片段来自冒烟测试夹具和 [失败语料](core/failure-corpus/cases/)；对应指导在 [模式目录](core/pattern-catalog/) 中。

| 失败形态 | 你会看到什么 | 更安全的写法 |
| --- | --- | --- |
| `Get-Content C:\Projects\example path\file.txt` | `Cannot find path` | 给路径加引号，并使用 `-LiteralPath`。 |
| `$home = Join-Path $env:TEMP 'isolated-home'; Remove-Item $home -Recurse -Force` | `Cannot overwrite variable HOME because it is read-only or constant` | 不要给自动变量赋值；设置 `$ErrorActionPreference = 'Stop'`，并在执行前用 `Test-AgentScript.ps1` 预检生成脚本。 |
| Windows PowerShell 5.1 里执行 `git status && npm test` | `The token '&&' is not a valid statement separator in this version.` | 改用 `;` 或 `if ($LASTEXITCODE -eq 0) { ... }`；避免 Bash 风格写法。 |
| 命令挂起或留下子进程 | command never returns | 通过 `Invoke-AgentCommand.ps1` 运行并设置正整数 `timeout_seconds`；退出码 `124` 表示超时。 |

完整表格（9 种失败形态及只读辅助脚本路由）：[docs/windows-failures.md](docs/windows-failures.md)。

## 本地经验

安装后的 agent 会维护一个私有本地经验包，用户不需要为此运行任何 CLI 命令。

- **存放位置**：`~/.powershell-skills/experience/`（`events.jsonl`、`lessons.jsonl`），UTF-8 无 BOM。可用 `POWERSHELL_SKILLS_HOME` 覆盖根目录，用 `POWERSHELL_SKILLS_EXPERIENCE=off` 关闭记录。
- **由 agent 自维护**：`Add-AgentLesson.ps1` 记录脱敏经验（初始为 `proposed`）；辅助脚本在该经验之后实际观测到至少两次同类失败（`observed_hits` ≥ 2）才会升级为 `confirmed`。`Get-AgentExperience.ps1`、`Get-AgentExperienceReport.ps1`、`Optimize-AgentExperience.ps1` 与 `Export-AgentExperience.ps1` 分别负责查询、周期复盘、压缩整理和生成供人工投稿的脱敏草稿。
- **仅本地**：不含任何网络代码（由静态检查强制保证），不记录命令文本、参数、输出或对话；经验与导出内容在写入前都会脱敏。详情见 [辅助脚本](docs/helpers.md) 和 [安全模型](docs/security-model.md)。

## 验证

```powershell
npm test
npm run validate:manifests
npm run check:adapters
npm run test:package
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1 -PowerShellExe pwsh
```

期望输出：`[OK] release verification passed`。CI 同时覆盖两个 PowerShell 版本和打包 tarball 校验。

## 文档

| 主题 | 文档 |
| --- | --- |
| Agent 适配器与自动触发行为 | [docs/adapters.md](docs/adapters.md) |
| 辅助脚本与本地经验存储 | [docs/helpers.md](docs/helpers.md) |
| Windows 失败速查表 | [docs/windows-failures.md](docs/windows-failures.md) |
| PowerShell 5.1 / 7 兼容性 | [docs/compatibility.md](docs/compatibility.md) |
| 架构与仓库布局 | [docs/architecture.md](docs/architecture.md) |
| 安全模型与贡献边界 | [docs/security-model.md](docs/security-model.md) |
| 发布流程与节奏 | [docs/releasing.md](docs/releasing.md) |
| 实测记录 | [docs/field-tests/README.md](docs/field-tests/README.md) |
| 更新日志与发布说明 | [CHANGELOG.md](CHANGELOG.md) · [docs/releases/README.md](docs/releases/README.md) |

## 发布说明

完整历史：[docs/releases/README.md](docs/releases/README.md)。最新：[v0.10.1](docs/releases/v0.10.1.md) · 上一个版本：[v0.10.0](docs/releases/v0.10.0.md)。

## 贡献与安全

- [贡献指南](CONTRIBUTING.md) · [安全策略](SECURITY.md) · [更新日志](CHANGELOG.md)
- 本项目不包含自动遥测、自动上传失败信息、周期性采集或上传用户命令上下文。

## 当前限制

- 支持的适配器：Codex、Claude Code、DeepSeek Harness 以及共享 Agent Skills 运行时（Pi、Oh My Pi、Pi Desktop 等）。
- 更新需要显式执行，没有后台自动更新。
- `Invoke-AgentCommand.ps1` 只运行外部应用程序；`Invoke-AgentPowerShell.ps1` 只读且基于白名单。
- 破坏性命令需要在 runner 之外完成校验；失败语料只接受经过维护者评审、脱敏并最小化的案例。
- 本地经验包仅存在于本机；跨项目分享只通过人工审核的脱敏投稿进行。
- DSH 宿主/桌面自身的缺陷（PTY 启动、沙箱 ACL、CUA、更新器、BOM 解析）不在本项目范围内；本技能只覆盖 agent 侧命令形态、编码指引和静态预检。

---

如果它帮你少踩了一个 Windows PowerShell 的坑，欢迎点个 Star，让更多用 agent 的人找到它。
