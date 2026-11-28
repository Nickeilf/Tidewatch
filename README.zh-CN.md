<div align="center">

# AgentTracker

**在 macOS 菜单栏里看你的编程 Agent 正在做什么、额度还剩多少。**

Claude Code · Codex · Antigravity

[![CI](https://github.com/Nickeilf/AgentTracker/actions/workflows/ci.yml/badge.svg)](https://github.com/Nickeilf/AgentTracker/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) · 简体中文

<img src="docs/images/zh/screenshot.png" alt="AgentTracker 弹窗：活动页按 Agent 列出运行中的线程，额度页显示 5 小时和每周额度" width="900">

<sub>截图由内置示例数据渲染（<code>make snapshot</code>）。</sub>

</div>

---

三个 Agent 同时在跑的时候，很容易乱：哪个在等你批准？哪个十分钟前就做完了？重构做到一半会不会撞上 5 小时额度？

AgentTracker 是一个原生的 macOS 菜单栏小工具，点开就能看到答案。它只读取各个 Agent 本来就写在你 Mac 上的文件、调用它们自带的命令：不用注册账号，没有服务器，也不收集任何数据。

## 功能

- **实时线程，一行一个**：Claude Code、Codex、Antigravity 所有进行中的对话，按 Agent 分组，每行显示：
  - 状态：运行中、等你确认、已完成；
  - 此刻在做什么，比如「拆分 token 校验逻辑 · 编辑 auth.ts」；
  - 已经跑了多久。
- **等你处理时高亮**：卡在权限确认上的线程会变成琥珀色一行，菜单栏图标也会多一个圆点。点「处理」直接跳到对应的 App。
- **5 小时和每周额度**，三家放在一张表里：
  - 每个窗口的剩余百分比和重置时间；
  - 一条匀速线，表示均匀使用时此刻应剩多少；
  - 照当前速度会在重置前用完时，会提示你；
  - Antigravity 按模型组（Gemini / Claude 和 GPT）分别显示。
- **有信息量的菜单栏图标**：三根竖条对应三个 Agent，高度跟着各自运行的线程数变，旁边是总数。
- **通知**：有 Agent 等你确认、或任一额度低于 20% 时提醒你，两种都可以关掉。
- **很轻**：原生 SwiftUI，没有第三方依赖。日志只从末尾增量读取，文件没变化就用缓存。
- **中英文界面**：跟随 macOS 系统语言，也可以单独指定，见[界面语言](#界面语言)。

## 支持的 Agent

| Agent | 线程和实时活动 | 5 小时 / 每周额度 | 「等你确认」 |
|---|:---:|:---:|:---:|
| [Claude Code](https://docs.anthropic.com/en/docs/claude-code)（命令行和桌面版） | ✅ | ✅ | ✅ |
| [Codex](https://github.com/openai/codex)（命令行和桌面版） | ✅ | ✅ | ⚠️ 部分支持 |
| [Antigravity](https://antigravity.google)（IDE 和 `agy` 命令行） | ✅ | ✅ 按模型组 | ❌ |

## 系统要求

- macOS 14 Sonoma 或更新版本，Apple 芯片或 Intel 都可以。
- 想看哪家的额度，就需要装好那家的命令行工具并登录：`claude`、`codex`、`agy`。线程活动是读本地文件的，不装命令行也能看。
- 从源码构建需要 Xcode 15.3+ 或 Swift 5.10+ 工具链。

不需要三家都装。没装的 Agent 会在额度格里显示「没找到命令」，线程列表里也不会出现它。

## 安装

### 方式一：下载发布版

1. 从 [Releases](https://github.com/Nickeilf/AgentTracker/releases) 下载 `AgentTracker-<版本>.zip` 并解压。
2. 把 `AgentTracker.app` 拖到「应用程序」或 `~/Applications`。
3. 应用只做了本地签名、没有经过苹果公证，所以第一次打开要多一步：右键点 App → 打开 → 打开；或者在终端清除隔离标记：

   ```bash
   xattr -dr com.apple.quarantine /Applications/AgentTracker.app
   ```

### 方式二：从源码构建

```bash
git clone https://github.com/Nickeilf/AgentTracker.git
cd AgentTracker
make install          # 构建并复制到 ~/Applications
open ~/Applications/AgentTracker.app
```

其他命令：`make app`（只构建）、`make run`（构建并启动）、`make test`、`make dump`、`make snapshot`。要同时支持 Apple 芯片和 Intel 的 zip 包，用 `scripts/build-app.sh --universal --zip`。

### 开机自动启动

打开「系统设置 → 通用 → 登录项与扩展」，在「登录时打开」下点「+」，选 `AgentTracker.app`。

## 设置：让它连上每个 Agent

AgentTracker 不会问你要密码或 API Key，也不读各家保存的登录凭证。额度是问各家自己的命令行工具，活动是读各家本来就会写的会话文件。所以设置主要就是确认这几个命令行工具装好了、登录了。

### 1. 确保能找到命令行工具

从 Finder 启动的 App 拿不到你终端里的 `PATH`，所以 AgentTracker 按顺序在下面这些目录里找 `claude`、`codex` 和 `agy`：

```
~/.local/bin   /opt/homebrew/bin   /usr/local/bin   ~/.npm-global/bin   ~/.bun/bin   /usr/bin
```

如果你的命令装在别处（比如用 nvm、asdf 装的），建一个软链接到上面某个目录：

```bash
ln -s "$(command -v claude)" ~/.local/bin/claude
```

### 2. Claude Code

| | |
|---|---|
| **线程** | 每个运行中的 Claude Code 进程会写 `~/.claude/sessions/<pid>.json`，里面有状态（`busy` / `idle` / 等待中）。「在做什么」来自 `~/.claude/projects/<项目>/<会话>.jsonl` 对话记录：任务清单里进行中的那一步，加上最新一次工具调用（Bash 命令用它自带的说明）。 |
| **额度** | `claude -p "/usage" --output-format json --no-session-persistence`。在本地运行，不消耗 token，也不会留下会话记录。读取其中 *Current session*（5 小时）和 *Current week (all models)*（每周）两行。 |
| **需要** | 装好 `claude` 命令行，并用 Claude 订阅账号登录。可以用 `claude -p "/usage"` 检查。API Key 账号没有 5 小时 / 每周额度，额度格会是空的。 |

**可选：状态栏数据。** 如果你主要在终端里用 Claude Code，可以让它把额度直接交给 AgentTracker。Claude Code 会把 `rate_limits` 传给状态栏脚本，[`scripts/claude-statusline.sh`](scripts/claude-statusline.sh) 把它存到 `~/.agenttracker/claude-usage.json`。这个文件只要不超过 10 分钟，就会优先使用。在 `~/.claude/settings.json` 里加上：

```json
{
  "statusLine": {
    "type": "command",
    "command": "/path/to/AgentTracker/scripts/claude-statusline.sh"
  }
}
```

脚本同时会输出一行简短的英文状态（`Opus · 5h 81% left · wk 89% left`）。如果你已经有自己的状态栏脚本，在里面调用这个脚本，把同样的 stdin 传给它就行。

### 3. Codex

| | |
|---|---|
| **线程** | Codex 每个线程一个日志：`~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`。从 `task_started` 到 `task_complete` 之间算运行中。「在做什么」取它计划里进行中的一步，加上 Codex 给每次工具调用写的 `title`。线程名来自 `~/.codex/session_index.jsonl`。 |
| **额度** | `codex app-server` 的 JSON-RPC 方法 `account/rateLimits/read`，返回主窗口（5 小时）和次窗口（每周），带精确的重置时间。 |
| **需要** | 装好 `codex` 命令行，并用 ChatGPT 登录（`codex login`）。用 `make dump` 检查。 |

### 4. Antigravity

| | |
|---|---|
| **线程** | Antigravity App 和 `agy` 命令行各有一个 `conversation_summaries.db`（在 `~/.gemini/antigravity/` 和 `~/.gemini/antigravity-cli/`），记录每个对话的标题和运行状态。「在做什么」来自 `brain/<对话>/.system_generated/logs/transcript.jsonl` 里可读的思考摘要和最新工具调用。 |
| **额度** | `agy -p /usage --output-format json`。这是本地斜杠命令，不消耗 token。每个模型组（Gemini；Claude 和 GPT）各有自己的 5 小时和每周额度，两组都会显示。本周期还没用过的窗口显示「未使用」。 |
| **需要** | 装好 `agy` 命令行（[安装说明](https://antigravity.google)）并登录。用 `agy -p /usage` 检查。 |

### 5. 检查一遍

```bash
make dump
```

这条命令不开界面，直接打印 App 读到的所有内容。如果某个 Agent 下面有错误提示，它会告诉你要修什么，比如「没找到 agy 命令」。

## 使用

### 菜单栏图标

| 图标 | 含义 |
|---|---|
| 三根灰色短条 | 没有任务在运行 |
| 竖条 + **4** | 4 个线程在运行；每根竖条的高度对应一个 Agent 的线程数（从左到右：Claude Code、Codex、Antigravity） |
| 竖条 + **5** + 琥珀色圆点 | 至少有一个 Agent 在等你 |

### 活动页

- **顶部额度条**：每个 Agent 的 5 小时和每周剩余比例。Antigravity 显示两个模型组里剩得少的那个。低于 20% 时数字变红。
- **线程列表**：按 Agent 分组，每行依次是状态点、标题、正在做什么、状态和时长。鼠标悬停能看到完整文字和工作目录。
- **点一行**会把对应 Agent 的桌面 App 切到前台。等你确认的线程会高亮，并带一个「处理」按钮。
- 已完成的线程保留 30 分钟后消失。

### 额度页

每个 Agent 一行（Antigravity 按模型组分行）：
- 每个窗口的剩余百分比和进度条；
- 重置时间：24 小时内显示倒计时，否则显示星期和时间；
- **白色匀速线**：均匀使用时此刻应该剩多少。进度条停在白线左边，说明用得比窗口允许的快，提示会变成琥珀色「偏快」或红色「会先用完」。

### 设置（齿轮菜单）

- 立即刷新
- 有 Agent 等你确认时通知
- 额度低于 20% 时通知
- 退出

线程每 5 秒刷新一次，额度每 2 分钟刷新一次。

### 界面语言

AgentTracker 支持英文和简体中文，按「系统设置 → 通用 → 语言与地区」里的语言顺序自动选择。如果系统首选语言是英文，但你想让 AgentTracker 显示中文，可以在同一页面的「应用程序」里单独给它设语言，或者运行：

```bash
defaults write io.github.nickeilf.agenttracker AppleLanguages -array zh-Hans   # 或 en
```

然后退出并重新打开 App。翻译文件在 `Resources/<语言>.lproj/Localizable.strings`，欢迎贡献新语言，见 [CONTRIBUTING.md](CONTRIBUTING.md#translations)。

## 隐私

- **只在本地运行**：只读取你用户目录下的文件，并运行各家自己的命令行工具。AgentTracker 本身不发任何网络请求。唯一的网络流量来自 `claude`、`codex`、`agy` 向各自服务查询用量，跟你自己输入 `/usage` 一样。
- **不碰凭证**：不读 token、不读钥匙串、不读 API Key。
- **不收集数据**：没有任何统计或上报。
- **只读**：不会改动各家 Agent 的文件。唯一可能写的文件是 `~/.agenttracker/claude-usage.json`，而且只有你启用了可选的状态栏脚本才会写。

## 常见问题

<details>
<summary><b>额度格显示「没找到 … 命令」</b></summary>

对应的命令行工具不在[第 1 步](#1-确保能找到命令行工具)列出的目录里，建一个软链接到 `~/.local/bin`。
</details>

<details>
<summary><b>Claude Code 额度是空的或报错</b></summary>

在终端运行 `claude -p "/usage"`。如果提示登录，先运行一次 `claude` 并登录。如果输出里已经没有 `Current session:` / `Current week` 这两行，说明 Claude Code 改了输出格式，请[提一个 issue](https://github.com/Nickeilf/AgentTracker/issues/new?template=bug_report.yml)，附上输出内容（记得去掉个人信息）。
</details>

<details>
<summary><b>明明在跑的线程没有显示</b></summary>

- **Claude Code**：只显示还活着的进程，检查 `~/.claude/sessions/` 里有没有它的 `<pid>.json`。
- **Codex**：只扫描今天和昨天文件夹里、最近 6 小时修改过的日志。
- **Antigravity**：对话要先写进 `conversation_summaries.db`，新对话可能要过几秒才出现。

用 `make dump` 看看实际读到了什么。
</details>

<details>
<summary><b>macOS 提示 App 已损坏或无法打开</b></summary>

这是 Gatekeeper 对未经公证的下载文件的拦截。运行 `xattr -dr com.apple.quarantine /path/to/AgentTracker.app`，或者从源码构建。
</details>

<details>
<summary><b>收不到通知</b></summary>

在「系统设置 → 通知 → AgentTracker」里允许通知，并确认齿轮菜单里两个通知开关都是打开的。
</details>

## 工作原理

代码结构见[英文 README](README.md#how-it-works)。

这里用到的所有 Agent 数据格式都是**未公开的本地格式**，任何一次 Agent 更新都可能改变。每个解析器都写得比较保守：格式变了只会导致某个字段为空，不会崩溃。解析逻辑由 `Tests/` 里的单元测试覆盖。

## 路线图

- [x] 英文界面（同时保留简体中文）
- [ ] 更多语言
- [ ] Antigravity 的「等你确认」；验证 Codex 桌面版的批准事件
- [ ] 点击线程直接打开那个对话或终端，而不只是打开 App
- [ ] 经过公证的安装包和 Homebrew cask
- [ ] 可选的额度历史小图
- [ ] 支持更多 Agent（Gemini CLI、Cursor、Aider……），欢迎贡献

## 参与贡献

欢迎提 bug、报告格式变化、提 PR，详见 [CONTRIBUTING.md](CONTRIBUTING.md)。如果某次 Agent 更新导致解析出错，最有用的是提一个 issue，附上去掉个人信息后的新格式样例。

## 许可证

[MIT](LICENSE)

AgentTracker 是独立项目，与 Anthropic、OpenAI、Google 没有任何关联，也未获得它们的认可或赞助。Claude、Codex 和 Antigravity 是各自所有者的商标。
