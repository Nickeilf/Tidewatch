<div align="center">

<img src="docs/images/logo.png" alt="Tidewatch 图标" width="128">

# Tidewatch

### 你的编程 Agent，一眼看全。

**Claude Code · Codex · Antigravity · Grok**，一个菜单栏小工具全搞定。<br>
看每个 Agent 正在做什么、哪个在等你，以及 5 小时和每周额度还剩多少。

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)
![No dependencies](https://img.shields.io/badge/dependencies-0-2ea44f)
![Local only](https://img.shields.io/badge/telemetry-none-2ea44f)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[English](README.md) · **简体中文**

<picture><source media="(prefers-color-scheme: light)" srcset="docs/images/zh/screenshot-light.png"><img src="docs/images/zh/screenshot.png" alt="Tidewatch：活动页按 Agent 列出运行中的线程，额度页显示 5 小时和每周额度" width="920"></picture>

</div>

## 📑 目录

- [为什么做这个](#-为什么做这个)
- [功能](#-功能)
- [支持的 Agent](#-支持的-agent)
- [安装](#-安装)
- [连接你的 Agent](#-连接你的-agent)
- [使用](#-使用)
- [隐私](#-隐私)
- [常见问题](#-常见问题)
- [路线图](#%EF%B8%8F-路线图)
- [参与贡献](#-参与贡献)

## 💡 为什么做这个

三个 Agent 同时干活很爽，直到你忘了谁在干什么：有没有哪个卡在权限确认上？哪个十分钟前就做完了？重构做到一半会不会撞上 5 小时额度？

Tidewatch 在菜单栏里回答这些问题。它不用注册账号，没有服务器，也不收集数据，只读取各家 Agent 本来就写在你 Mac 上的东西。

## ✨ 功能

- 🧵 **实时线程**：每个进行中的对话一行，显示状态、当前步骤和已用时间。
- 🟡 **等你处理时提醒**：通知里直接写明要你做什么，比如「Claude Code 需要你批准：运行 `npm test`」，或者 Agent 问你的问题。点通知直接跳到那段对话。
- 📊 **5 小时和每周额度**：三家放在一张表里。
- ⏱️ **匀速线**：一眼看出会不会在重置前用完。
- 📈 **用量统计**：每个 5 小时窗口、每一周实际用掉了多少，看看自己有没有把额度用足；还有每天用了多少 token。
- 📍 **有信息量的菜单栏图标**：每个 Agent 一根竖条，颜色跟它的 logo 一致，高度就是它正在跑的线程数。
- 🌗 **浅色和深色**，跟随 macOS 外观，也可以手动指定。菜单栏图标跟随菜单栏本身的深浅。
- 🌏 **中英文界面**，跟随 macOS 系统语言。
- 🪶 **很轻**：原生 SwiftUI，零依赖，日志增量读取。

## 🤖 支持的 Agent

| Agent | 实时线程 | 5 小时 / 每周额度 | 等你确认 | 每天 token |
|---|:---:|:---:|:---:|:---:|
| **Claude Code**（命令行和桌面版） | ✅ | ✅ | ✅ | ✅ |
| **Codex**（命令行和桌面版） | ✅ | ✅ | ✅ | ✅ |
| **Antigravity**（IDE 和 `agy`） | ✅ | ✅ 按模型组 | ✅ | ✅ |
| **Grok**（Grok Build、Grok Bot 和 `grok`） | — | ✅ 只有每周 | — | — |

不需要四家都装，没装的会自动跳过。

## 📦 安装

**系统要求**：macOS 14 Sonoma 或更新版本，Apple 芯片或 Intel 都可以。

### 下载

1. 从 [**Releases**](../../releases/latest) 下载 `Tidewatch-<版本>.zip`，把 `Tidewatch.app` 放进「应用程序」。
2. App 还没经过苹果公证，第一次需要清除下载标记：

   ```bash
   xattr -dr com.apple.quarantine /Applications/Tidewatch.app
   ```

3. 打开它，图标会出现在菜单栏里。

### 从源码构建

需要 Xcode 15.3+ 或 Swift 5.10+ 工具链。

```bash
git clone https://github.com/Nickeilf/Tidewatch.git && cd Tidewatch
make install    # 构建并复制到 ~/Applications
```

> [!TIP]
> 想开机自动启动：打开「系统设置 → 通用 → 登录项」，在「登录时打开」里添加 Tidewatch。

## 🔌 连接你的 Agent

Tidewatch 不要 Key 也不要密码，也不读各家保存的登录凭证。实时线程直接读各家的本地文件；**额度则需要对应的命令行工具已安装并登录**：

| Agent | 安装并登录 | 检查命令 |
|---|---|---|
| Claude Code | `claude`，用 Claude 订阅账号登录 | `claude -p "/usage"` |
| Codex | `codex`，然后 `codex login` 用 ChatGPT 登录 | `codex login status` |
| Antigravity | `agy`（[安装](https://antigravity.google)） | `agy -p /usage` |
| Grok | `grok`，然后 `grok login`，用你在 Grok Build 和 Grok Bot 里的同一个账号 | `grok usage` |

然后看看 Tidewatch 实际读到了什么：

```bash
make dump      # 不开界面，直接打印读到的线程、额度和 token 总量
```

> [!IMPORTANT]
> 从 Finder 打开的 App 拿不到终端里的 `PATH`。Tidewatch 会在 `~/.local/bin`、`/opt/homebrew/bin`、`/usr/local/bin`、`~/.npm-global/bin`、`~/.bun/bin`、`/usr/bin` 里找这些命令。如果你的装在别处（比如 nvm），建个软链接：
>
> ```bash
> ln -s "$(command -v claude)" ~/.local/bin/claude
> ```

<details>
<summary><b>每家是怎么读的</b></summary>

<br>

| | 线程和活动 | 额度 |
|---|---|---|
| **Claude Code** | 状态来自 `~/.claude/sessions/<pid>.json`。活动取 `~/.claude/projects/` 里的对话记录：进行中的那一步，加上最新一次工具调用。**等你**：会话状态是 `waiting`，具体请求就是那个还没有结果的工具调用。 | `claude -p /usage`，本地运行，不消耗 token，不留会话记录。 |
| **Codex** | `~/.codex/sessions/` 里的日志，从 `task_started` 到 `task_complete` 算运行中。活动取计划里的步骤，加上每次工具调用的标题。**等你**：有一个申请 `require_escalated` 权限、还没有输出的调用，且由你来审批。 | `codex app-server` → `account/rateLimits/read` |
| **Antigravity** | `~/.gemini/antigravity*/` 里的 `conversation_summaries.db`。活动取 `brain/<id>/…/transcript.jsonl` 里的思考摘要。**等你**：`conversations/<id>.db` 里有一个步骤处于等待状态。 | `agy -p /usage`，本地运行，不消耗 token。 |
| **Grok** | 暂不读取。 | `grok usage --json`。Grok Build、Grok Bot 和 `grok` 共用一份每周额度，所以这一个数就包括三者。 |

**Token** 数也来自同样的日志：Claude Code 对话记录里的 `message.usage`（每条回复只算一次）、Codex 日志里的 `token_count` 事件，以及 Antigravity `transcript.jsonl` 里每一步的用量。

这些都是未公开的本地格式，任何一次 Agent 更新都可能改变。解析器写得很保守：格式变了只会让某个字段为空，不会导致崩溃。

</details>

<details>
<summary><b>可选：接入 Claude Code 状态栏</b></summary>

<br>

如果你在终端里用 Claude Code，可以让它每次刷新状态栏时把额度交给 Tidewatch。在 `~/.claude/settings.json` 里加上：

```json
{
  "statusLine": {
    "type": "command",
    "command": "/path/to/Tidewatch/scripts/claude-statusline.sh"
  }
}
```

脚本会把额度存到 `~/.tidewatch/claude-usage.json`，这个文件不超过 10 分钟时，App 会优先使用它。脚本同时会输出一行状态，比如 `Opus · 5h 81% left · wk 89% left`。

</details>

## 🚀 使用

<p align="center"><img src="docs/images/menubar.png" alt="菜单栏图标：空闲、只有 Codex 在跑、4 个线程在跑、5 个在跑且有一个在等你，分别在浅色和深色菜单栏上" width="560"></p>

| 菜单栏图标 | 含义 |
|---|---|
| 小圆点 | 没有任务在跑。浅色菜单栏上是灰色，深色菜单栏上偏白 |
| 竖条 + `4` | 4 个线程在跑。每个 Agent 一根竖条，颜色跟它的 logo 一致（Claude Code 橙色、Codex 黑或白、Antigravity 蓝色），越高线程越多 |
| 竖条 + `5` + 🟡 | 有 Agent 在等你 |

**活动页**：顶部是额度条，下面按 Agent 分组列出实时线程。每个 Agent 用它自己的 App 图标标识，图标直接取自你 Mac 上安装的那个 App；没装的话就显示带首字母的彩色方块（截图里就是这种）。
- 点一行会在 Agent 的 App 里打开那段对话。Claude Code 会话在 Claude App 里打开；终端里跑的会话会先导入到 App（`claude://resume`）。所有 Codex 线程都在 Codex App 里打开，包括用 `codex` 命令行开的；如果那个命令行还在跑这个线程，会改为切到它的终端。Antigravity 没有打开单个对话的链接，只会打开 App。想跳到终端的话，把**设置 → 终端会话在哪里打开**改成**终端标签页**：终端里的 Claude Code 和 `agy` 会话会切到 Terminal 或 iTerm2 里对应的标签页（macOS 会问一次是否允许 Tidewatch 控制它们），在别的 App 里跑的就把那个 App 调到前面。鼠标悬停能看完整内容。
- 已完成的线程收进底部的**已完成**分组，点一下展开，展开状态会记住，30 分钟后自动消失。

**额度页**：每个窗口的剩余比例和重置时间。
- Antigravity 的 Gemini 和 Claude、GPT 模型各有一组额度。平时只显示 Gemini 这一行，你用了另一组之后它才出现，这时每行旁边会有一个小标签（*Gemini*、*Claude · GPT*）。
- Grok 只有每周额度，没有 5 小时窗口。装了 `grok` 或 Grok Bot 才会显示这一行。
- 竖线表示匀速使用时此刻应该剩多少。
- 进度条停在竖线左边，说明用得偏快，提示会变成琥珀色「偏快」或红色「会先用完」。

**统计页**：左上角可以在**额度用量**和 **Token** 之间切换。两个视图大小一样，切换时弹窗不会跳动。

*额度用量*：把最近 14 天用过的每个 5 小时窗口放在一条时间轴上，最右边是今天。统计页的两张图共用这条时间轴，淡色竖线标出每天零点，所以同一天在两张图里的位置相同。柱子放在窗口开始的位置，高度是这个窗口的最高用量。没用的时段是空白，柱子每天往左移一格。
- 柱子下面：用过几个窗口、平均用了多少、有几个用满了。鼠标悬停在柱子上，这里会改为显示那个窗口的时间和最高用量。
- 右边：本周到目前为止用了多少，以及上周一共用了多少。
- Codex 的历史会从它自己的日志里重建，所以马上就有数据。Claude Code、Antigravity 和 Grok 从 Tidewatch 开始运行的那一刻起开始积累。

<p align="center"><picture><source media="(prefers-color-scheme: light)" srcset="docs/images/zh/stats-light.png"><img src="docs/images/zh/stats.png" alt="统计页：每个 5 小时窗口一根柱子，以及每周用量" width="560"></picture></p>

*Token*：每个 Agent 最近 14 天里每个 5 小时窗口用了多少 token，统计自它在这台 Mac 上的日志。上一个窗口结束后的第一次调用开启一个新窗口，和额度窗口的规则一样。
- 柱子的画法和额度用量图一样：同一条时间轴、同样的宽度，放在窗口开始的位置。浅色柱子是这个窗口的总量，里面的实色部分是缓存读取。实色越接近顶部，说明缓存用得越好。
- 柱子下面：缓存命中率（缓存读取 ÷ 全部提示 token）和最近 7 天的日均用量。鼠标悬停在柱子上，这里会改为显示这个窗口的开始时间、总量和缓存命中率。
- 右边：最近 7 天的总量，以及和再往前 7 天相比的变化。
- 在别的电脑或网页上用的不会算进来。

<p align="center"><picture><source media="(prefers-color-scheme: light)" srcset="docs/images/zh/tokens-light.png"><img src="docs/images/zh/tokens.png" alt="统计页的 Token 视图：每个 Agent 最近 14 天每个 5 小时窗口的 token 柱子和 7 天总量" width="560"></picture></p>

**⚙️ 菜单**：立即刷新、分别开关两种通知、选择外观（跟随系统、浅色、深色）、退出。线程每 5 秒刷新，额度每 2 分钟，token 数每 5 分钟。

**🌏 界面语言**：默认跟随 macOS。想单独给 Tidewatch 指定语言：

```bash
defaults write app.tidewatch.Tidewatch AppleLanguages -array zh-Hans   # 或 en
```

## 🔒 隐私

- 🏠 **只在本地**：只读你用户目录下的文件，只运行各家自己的命令行工具。Tidewatch 本身不发任何网络请求。
- 🔑 **不碰凭证**：不读 token，不读钥匙串，不读 API Key。
- 📵 **不收集数据**：没有任何统计或上报。
- 👀 **只读**：从不改动各家 Agent 的文件。token 数从各家日志里读，只放在内存里。它自己的用量历史存在一个小文件里：`~/.tidewatch/history.json`（设置 `TIDEWATCH_HOME` 可以换个位置）。

## 🧰 常见问题

<details>
<summary><b>额度格显示「没找到 … 命令」</b></summary>

对应的命令行工具不在 Tidewatch 查找的目录里，建个软链接到 `~/.local/bin`，见[连接你的 Agent](#-连接你的-agent)。
</details>

<details>
<summary><b>Claude Code 额度是空的</b></summary>

如果提示登录已失效，运行 `claude auth login`。Claude 桌面版用的是另一套登录，所以它能用的时候，`claude` 命令也可能没登录。其他情况运行 `claude -p "/usage"` 看看返回了什么。API Key 账号没有 5 小时和每周额度。如果是输出格式变了，请[提一个 issue](../../issues/new?template=bug_report.yml)。
</details>

<details>
<summary><b>明明在跑的线程没出现</b></summary>

运行 `make dump` 看看实际读到了什么。
- **Claude Code**：只显示还活着的进程。
- **Codex**：只扫描最近 6 小时的日志。
- **Antigravity**：新对话要过几秒才会出现。
</details>

<details>
<summary><b>提示「App 已损坏，无法打开」</b></summary>

这是 Gatekeeper 对未公证下载文件的拦截。运行[安装](#-安装)里那条 `xattr` 命令，或者从源码构建。
</details>

## 🗺️ 路线图

- [x] 中英文界面
- [x] 用量历史和统计
- [x] 每天 token 用量和缓存命中率
- [x] 浅色和深色模式
- [x] 三家都支持「等你确认」
- [x] 点击线程直接打开那个对话（Claude 和 Codex App、终端标签页）
- [ ] 直接打开 Antigravity 的对话
- [ ] 经过公证的安装包和 Homebrew cask
- [x] Grok 的每周额度
- [ ] Grok Build 和 Grok Bot 的实时线程
- [ ] 支持更多 Agent：Gemini CLI、Aider……

## 🤝 参与贡献

欢迎提 issue 和 PR。Agent 更新导致解析出错时，最有用的是附上一段**去掉个人信息**的新格式样例。

```bash
make test       # 单元测试
make run        # 构建并启动
make snapshot   # 用示例数据重新生成截图
```

项目结构、怎么加新 Agent 或新语言、以及设计规范，见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 📄 许可证

[MIT](LICENSE)。Tidewatch 是独立项目，与 Anthropic、OpenAI、Google 没有任何关联。

<div align="center">
<br>
<sub>如果 Tidewatch 帮你少切了几次窗口，点个 ⭐ 让更多人看到它。</sub>
</div>
