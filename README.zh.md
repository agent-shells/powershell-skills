# powershell-skills

中文 | [English](README.md)

**面向 AI agent 的 PowerShell 技能与护栏，让 Windows 上的命令执行更可靠。**

[![npm version](https://img.shields.io/npm/v/@agent-shells/powershell-skills.svg)](https://www.npmjs.com/package/@agent-shells/powershell-skills)
[![GitHub release](https://img.shields.io/github/v/release/agent-shells/powershell-skills)](https://github.com/agent-shells/powershell-skills/releases)
[![CI](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![powershell-skills 演示：带空格的 Windows 路径报错，powershell-command-runner 技能给出指引，然后 Get-Content -LiteralPath 成功](https://raw.githubusercontent.com/agent-shells/powershell-skills/main/docs/assets/powershell-skills-demo.gif)

*演示（4 帧）：带空格的路径在 Windows PowerShell 5.1 上失败 → `powershell-command-runner` 给出指引 → `-LiteralPath` 修复 → 安装命令。*

通用编码 agent 在 Windows 和 PowerShell 上往往不如 Linux / macOS shell 顺手。本项目为 agent 提供一套小而经过测试的运行时辅助：面向 agent 的技能、安全的命令形态、兼容性检查以及辅助脚本，用来减少常见的 Windows 命令失败。

**快速跳转：** [安装](#安装) · [功能特性](#功能特性) · [Windows 常见失败](#windows-常见失败与安全写法) · [命令](#命令) · [文档](#文档)

## 安装

### DeepSeek Harness（DSH 插件）

```powershell
dsh plugin --profile web add @agent-shells/powershell-skills@0.10.0
```

这里固定版本号是因为 DSH 的 pnpm profile 会跳过最近 24 小时内发布的版本：在某个版本发布后的一天内，不带版本号的命令和 `@latest` 都会解析到更旧的版本（v0.7.0 刚发布时它们解析到 0.5.1，而 0.5.1 没有 DSH bundle，只会输出 `installed as a plain dependency, not a profile layer`）。发布满 24 小时后，不带版本号的命令也会解析到最新版本。可以用 `dsh --profile web --dump-config | Select-String powershell-command-runner` 确认插件已经进入 profile，或者运行 `powershell-skills doctor`（`dsh-plugin` 检查会列出激活的 profile，并能发现“装了依赖但没有成为 bundle 层”的情况）。

### Pi 包（Pi、Oh My Pi、Pi Desktop）

```powershell
pi install npm:@agent-shells/powershell-skills
```

本包声明了 `pi` 清单（`pi.skills` → `./adapters/agents`）和 `pi-package` 关键字，因此有资格进入 Pi 包画廊，并直接从安装好的 npm 包加载 `powershell-command-runner`。对于只扫描 `~/.agents/skills` 的运行时，仍可使用 `powershell-skills install agents`。

### npm CLI：Codex、Claude Code、DSH 与共享 agents

```powershell
npm install -g @agent-shells/powershell-skills
powershell-skills install all
powershell-skills doctor
```

只安装某一个适配器：

```powershell
powershell-skills install codex
powershell-skills install claude-code
powershell-skills install dsh
powershell-skills install agents
```

`install agents` 安装到共享的 `~/.agents/skills` 根目录，适用于 Pi、Oh My Pi、Pi Desktop 以及其他 Agent Skills 运行时；`pi`、`omp`、`oh-my-pi`、`pi-desktop` 是 `agents` 的别名。

显式更新：

```powershell
powershell-skills update
```

从指定 tag 或分支安装：

```powershell
npm install -g github:agent-shells/powershell-skills#v0.10.0
```

## 功能特性

- **适配器**：Codex（`~/.codex/skills`）、Claude Code（`~/.claude/skills`）、DeepSeek Harness（`~/.dsh/skills`）以及共享的 Agent Skills（`~/.agents/skills`，面向 Pi、Oh My Pi、Pi Desktop 和 DSH）。
- **DSH 插件包**：`dsh plugin add @agent-shells/powershell-skills` 会从已安装的包注册技能。
- **`powershell-skills` CLI**：覆盖安装、更新和 doctor 诊断流程；`doctor --env` 报告 PowerShell 版本、Console/ANSI 代码页、区域设置、PSReadLine 和执行策略。
- **辅助脚本**（`core/scripts/`）：`Test-AgentCommand.ps1`（工具发现）、`Resolve-AgentPath.ps1`（空格/非 ASCII/`-LiteralPath`）、`Classify-AgentFailure.ps1`（失败分类）、`Invoke-AgentCommand.ps1`（受控外部应用）、`Invoke-AgentPowerShell.ps1`（白名单只读 cmdlet）、`Test-AgentScript.ps1`（生成脚本的静态预检）。
- **本地经验包（由 agent 自维护）**：辅助脚本调用失败时会向 `~/.powershell-skills/experience/` 追加脱敏事件；agent 用它记录经验（`Add-AgentLesson.ps1`）、定期复盘（`Get-AgentExperienceReport.ps1`），并可按需生成脱敏的分享草稿（`Export-AgentExperience.ps1`）——全部在本地完成，不上传任何数据。
- **共享资产**：执行契约、模式目录和脱敏的失败语料。
- **已在 Windows PowerShell 5.1 和 PowerShell 7 上通过 GitHub Actions CI 验证。**

## 触发方式

适配器是为 agent 编写的，不需要人手动给每条命令加前缀。

- Codex 从 `~/.codex/skills` 发现 `powershell-command-runner`。
- Claude Code 从 `~/.claude/skills` 发现 `powershell-command-runner`。
- DeepSeek Harness 从 `~/.dsh/skills` 发现 `powershell-command-runner`。
- Pi、Oh My Pi、Pi Desktop 以及其他 Agent Skills 运行时从 `~/.agents/skills` 发现 `powershell-command-runner`。
- 所有适配器都把 Windows、PowerShell、路径处理、编码、文件系统、超时和命令失败任务描述为触发场景。

如果当前 agent 会话还没有刷新技能索引，请重启 agent 或新建会话。详情见 [适配器行为](docs/adapters.md)。

## 兼容性

本项目在以下环境测试：

- Windows PowerShell 5.1（`powershell.exe`）。
- PowerShell 7（`pwsh`）。
- Node.js 18+（npm CLI 包装层）。

npm 层负责分发和安装体验，PowerShell 脚本仍是兼容性的唯一事实来源。参见 [兼容性与验证](docs/compatibility.md)。

## Windows 常见失败与安全写法

以下是本技能针对的常见失败形态。报错片段来自冒烟测试夹具和 [失败语料](core/failure-corpus/cases/)；对应指导在 [模式目录](core/pattern-catalog/) 中。

| 失败形态 | 你会看到什么 | 更安全的写法 |
| --- | --- | --- |
| `$home = Join-Path $env:TEMP 'isolated-home'; Remove-Item $home -Recurse -Force` | `Cannot overwrite variable HOME because it is read-only or constant`（非终止错误，删除仍会执行） | 不要给自动变量赋值（`$home` 就是 `$HOME`，只读的用户目录路径）。配合 `$ErrorActionPreference = 'Stop'`、用 `$env:TEMP` 取临时目录，并在执行生成脚本前跑 `Test-AgentScript.ps1`。 |
| Windows PowerShell 5.1 里执行 `git status && npm test` | `The token '&&' is not a valid statement separator in this version.` | 改用 `;` 或 `if ($LASTEXITCODE -eq 0) { ... }`；避免 Bash 风格的 `rm -rf`。 |
| 未检查 `rg` 是否安装就执行 `rg MARKER C:\Projects\example` | `The term 'rg' is not recognized` | 先运行 `Get-Command rg`，或回退到 `Select-String`。 |
| `Get-Content C:\Projects\example path\file.txt` | `Cannot find path` | 给路径加引号，并使用 `-LiteralPath 'C:\Projects\example path\file.txt'`。 |
| `$rows = foreach ($x in $items) { [pscustomobject]@{ name=$x } } \| Format-Table` | `An empty pipe element is not allowed.` | 先把 `foreach` 的输出赋值，再管道 `$rows`。 |
| `python -c "print('中文输出')"` | `UnicodeEncodeError` 或乱码 | 设置 `PYTHONIOENCODING=utf-8` 和 `PYTHONUTF8=1`。 |
| 对计算或通配出来的目标执行 `Remove-Item $target -Recurse -Force` | destructive command without resolved target verification | 先解析并确认目标在工作区内，再用 `-LiteralPath`。 |
| 命令挂起或留下子进程 | command never returns | 通过 `Invoke-AgentCommand.ps1` 运行并设置正整数 `timeout_seconds`；退出码 `124` 表示超时。 |
| 失败后原样重试同一条命令 | same command text is retried unchanged | 先用 `Classify-AgentFailure.ps1` 分类；换一种写法，第二种写法仍失败就停止。 |

常规只读 cmdlet（`Test-Path`、`Resolve-Path`、`Get-Item`、`Get-ChildItem`、`Get-Content`、`Get-Command`、`Get-Location`、`Get-Process`、`Get-Service`、`Select-String`）通过白名单式的 `Invoke-AgentPowerShell.ps1` 运行；外部应用程序通过 `Invoke-AgentCommand.ps1` 运行。参见 [辅助脚本](docs/helpers.md) 和 [安全模型](docs/security-model.md)。

## 本地经验（由 agent 自维护）

技能在本地维护一个小型经验包，让安装后的 agent 从自己的 Windows 失败中学习，同时不向任何地方发送数据。所有脚本都随安装包放在 `core/scripts/` 下，由 agent 自行调用，用户不需要为此运行任何 CLI 命令。

| 脚本 | 用途 |
| --- | --- |
| `Get-AgentExperience.ps1` | 在重试已知失败前查看已存经验（`confirmed` 优先）。 |
| `Add-AgentLesson.ps1` | 记录脱敏后的现象与安全写法，初始状态为 `proposed`。 |
| `Get-AgentExperienceReport.ps1` | 按周查看失败分类、变化趋势、已确认候选和尚未验证的经验。 |
| `Optimize-AgentExperience.ps1` | 默认预览，加 `-Apply` 后对事件与经验去重并裁剪上限。 |
| `Export-AgentExperience.ps1 -Id <id>` | 生成脱敏的失败语料草稿，供人工审核后手动投稿。 |

- **存放位置**：`~/.powershell-skills/experience/`（`events.jsonl`、`lessons.jsonl`），UTF-8 无 BOM。可用 `POWERSHELL_SKILLS_HOME` 覆盖根目录。
- **记录内容**：辅助脚本名称、失败分类、退出码、是否超时、风险级别、shell、PowerShell 版本和技能版本。事件不包含命令文本、参数、输出或对话记录；经验与导出内容在写入或导出前都会脱敏（用户目录、临时目录、计算机名、token 形态和密钥值）。
- **证据机制**：agent 主动记录的经验初始为 `proposed`，只有当辅助脚本在该经验首次出现之后又实际观测到至少两次同类失败（`observed_hits`）才会升级为 `confirmed`。`Invoke-AgentCommand.ps1` 与 `Invoke-AgentPowerShell.ps1` 返回 `status: "error"` 时会自动记录这些事件。
- **关闭方式**：设置 `POWERSHELL_SKILLS_EXPERIENCE=off` 可禁用全部记录与存储。
- **隐私**：经验包只存在于本地，不含任何网络代码（由 `scripts/verify-v0.1.ps1` 的静态检查强制保证）；导出只把 Markdown 草稿返回给 agent，不会自动上传或同步。

详情见 [辅助脚本](docs/helpers.md) 和 [安全模型](docs/security-model.md)。

## 命令

```powershell
powershell-skills install codex
powershell-skills install claude-code
powershell-skills install dsh
powershell-skills install all
powershell-skills doctor
powershell-skills update
```

安装或更新后运行 `powershell-skills doctor`，检查包文件、PowerShell 宿主、npm 以及已安装技能的位置。加 `--env` 可输出 Windows 编码/运行时环境快照。

## 验证

本地运行以下检查：

```powershell
npm test
npm run validate:manifests
npm run test:package
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1 -PowerShellExe pwsh
```

期望输出：

```text
[OK] npm CLI smoke tests passed
[OK] package smoke tests passed
[OK] release verification passed
```

## 文档

| 主题 | 文档 |
| --- | --- |
| Agent 适配器与自动触发行为 | [docs/adapters.md](docs/adapters.md) |
| 辅助脚本与 runner | [docs/helpers.md](docs/helpers.md) |
| PowerShell 5.1 / 7 兼容性 | [docs/compatibility.md](docs/compatibility.md) |
| 架构与仓库布局 | [docs/architecture.md](docs/architecture.md) |
| 安全模型与贡献边界 | [docs/security-model.md](docs/security-model.md) |
| 实测记录 | [docs/field-tests/README.md](docs/field-tests/README.md) |

## 发布说明

- [v0.1](docs/releases/v0.1.md)：Codex 技能基础。
- [v0.2](docs/releases/v0.2.md)：PowerShell 5.1 / 7 兼容矩阵与 CI。
- [v0.3](docs/releases/v0.3.md)：Claude Code 适配器。
- [v0.4](docs/releases/v0.4.md)：npm 分发、update、doctor 和安装体验。
- [v0.5](docs/releases/v0.5.md)：只读 PowerShell cmdlet 辅助脚本。
- [v0.5.1](docs/releases/v0.5.1.md)：README 与文档打磨。
- [v0.6](docs/releases/v0.6.md)：DeepSeek Harness（DSH）适配器。
- [v0.6.1](docs/releases/v0.6.1.md)：通过 GitHub Actions 实现可信发布。
- [v0.7.0](docs/releases/v0.7.0.md)：DSH 插件包。
- [v0.7.1](docs/releases/v0.7.1.md)：DSH 安装摩擦修复。
- [v0.7.2](docs/releases/v0.7.2.md)：DSH 插件 doctor 检查。
- [v0.8.0](docs/releases/v0.8.0.md)：Windows 护栏与预检（`Test-AgentScript.ps1`、`doctor --env`）。
- [v0.9.0](docs/releases/v0.9.0.md)：共享 agents 适配器（Pi、Oh My Pi）。
- [v0.9.1](docs/releases/v0.9.1.md)：Pi 包画廊清单（`pi install`）。
- [v0.10.0](docs/releases/v0.10.0.md)：本地 agent 自维护经验包与基础加固。

## 贡献与安全

- [贡献指南](CONTRIBUTING.md)
- [安全策略](SECURITY.md)
- [更新日志](CHANGELOG.md)

本项目接受经过评审的普通 issue 和 pull request；不包含自动遥测、自动上传失败信息、周期性采集或上传用户命令上下文。

## 当前限制

- 支持的适配器：Codex、Claude Code、DeepSeek Harness（DSH）以及共享 Agent Skills（Pi、Oh My Pi、Pi Desktop 等 Agent Skills 运行时）。
- 更新需要显式执行，没有后台自动更新服务。
- `Invoke-AgentCommand.ps1` 只运行外部应用程序。
- `Invoke-AgentPowerShell.ps1` 是只读且基于白名单的，不是通用 PowerShell 脚本执行器。
- 破坏性命令不会自动执行，需要在 runner 之外完成校验。
- 失败语料只接受经过维护者评审、脱敏并最小化的案例。
- 本地经验包仅存在于本机；跨项目的分享只通过人工审核的脱敏失败语料投稿进行。
- DSH 宿主/桌面自身的缺陷（PTY 启动、Windows 沙箱 ACL、CUA、更新器、BOM 解析）不在本项目范围内；本技能只覆盖 agent 侧命令形态、编码指引和静态预检。

---

如果它帮你少踩了一个 Windows PowerShell 的坑，欢迎点个 Star，让更多用 agent 的人找到它。
