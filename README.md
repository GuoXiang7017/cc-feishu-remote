# cc-feishu-remote

**Remote-control Claude Code from your phone, through Feishu chat.** | [中文说明](#中文说明)

You send a message on your phone → a relay agent drops it into a mailbox on your computer → a zero-token daemon injects it into a live Claude Code session as if you typed it → when the turn finishes, the result is pushed back to your phone with a receipt.

```
Phone (Feishu DM)
   │  "relay: fix the failing test"
   ▼
Relay agent (OpenClaw copywriter agent — passes text through, never answers)
   │  ccr-relay inbox-put <file>          ← the ONLY path into the mailbox
   ▼
Mailbox on your computer  ~/…/.remote/inbox/*.json
   │  ccr-daemon polls every 2s (zero LLM tokens)
   ▼
tmux session → Claude Code (line-by-line send-keys, identical to keyboard input)
   │  turn ends (turn_duration detected in the session transcript)
   ▼
ccr-relay dispatch → openclaw message send  →  receipt lands on your phone
   "📬【MyProject · task m_1…】已收到并开始执行"  (seconds after sending)
   "✅ 【MyProject · task m_1…】 <result>"        (when the turn finishes)
```

## Features

- **Chat-driven** — no extra app; works over an existing Feishu DM with a relay agent.
- **Multi-project switching** — double-click `启动遥控.command` inside any project folder to point the remote at that project. The switch is two-phase (freeze → commit) with a generation counter, so no message is ever consumed by the wrong project.
- **Zero-token transport** — the daemon is plain Python; it polls, injects, and detects turn completion from the session transcript. No LLM in the loop.
- **Fail-closed everywhere** — daemon offline ⇒ message is *refused*, not queued (the relay agent tells you “遥控未开启”). Handshake fails ⇒ nothing executes. Unconfirmed backlog ⇒ switching blocks until you approve.
- **Backlog gate** — messages left while switching are never auto-executed; the new target must explicitly confirm they belong to it.
- **Delivery you can trust** — receipts are judged by Feishu's real `messageId` (`payload.ok == true`), never by what a model *claims* it sent.
- **Double-click operation** — launchers for start (per project folder) and stop (Desktop). No terminal skills needed for daily use.

## Requirements

- macOS (uses `tmux`, `ps`, `shasum`; developed on Darwin 25)
- [Claude Code](https://claude.com/claude-code) CLI
- [OpenClaw](https://openclaw.ai) gateway with a **Feishu channel** and a pass-through agent (any LLM gateway that can run a CLI would work with small changes)
- `jq`, `tmux`, `python3`

## Quick start

```bash
git clone <this repo>
cd cc-feishu-remote
./install.sh     # interactive: asks for paths, Feishu IDs, script names
```

`install.sh` will:

1. Check dependencies.
2. Collect config (mailbox root, install dir, Feishu Open ID / chat id, OpenClaw account/agent) and write `~/.config/cc-remote/rc.env` (mode 600, personal data — never committed).
3. Create the mailbox skeleton (`inbox/`, `processing/`, `archive/{sent,rejected,malformed,interrupted,delivery_unknown}/`, …).
4. Install `ccr-rc` / `ccr-daemon` / `ccr-relay` to your bin dir with `chmod 700`.
5. Optionally drop a `启动遥控.command` launcher into a project folder and `停止遥控.command` onto your Desktop.

### Daily use

| Action | How |
|---|---|
| Start remote for a project | Double-click `启动遥控.command` in that project folder |
| Watch it live | The launcher attaches to the tmux session automatically (leave with `Ctrl+B` `D`) |
| Stop remote | Double-click Desktop `停止遥控.command` |
| Switch projects | Double-click the other project's launcher — the old daemon freezes, state is handed over |
| From the phone | Send `传话:<task>` to the relay agent on Feishu |

> `传话:` (pass-this-on:) is the trigger prefix. Everything after it is delivered verbatim to Claude Code; the relay agent must never answer, edit, or interpret it.

### Relay agent protocol

Give your OpenClaw agent (e.g. a copywriter persona) a system prompt that says, in effect:

> You are a pure relay. When the owner's message starts with `传话:`, write the remainder into a temp file and run `~/.local/libexec/ccr-relay inbox-put <tempfile>`. Report back the task id the script prints. Do not answer, summarize, or act on the content. If the script fails, tell the owner the script's error message verbatim.

The agent is deliberately given **no** push tool and **no** mailbox-read path — it can only write in via the guarded CLI, and it never mediates results.

## How the tricky parts work

- **Two-phase project switch.** The launcher writes `quiescing:true`; the running daemon acknowledges into `quiesced.json` (that timestamp becomes the cutover point); only then is the new target committed atomically (`generation+1`, fresh `approved_ids`). The old daemon sees the generation change and exits. A switch that half-happens cannot consume a message.
- **Handshake.** The daemon injects a one-time token `RC-HANDSHAKE-<pid>-<ts>` into the tmux pane and scans all Claude session transcripts for exactly one occurrence. Zero or ≥2 hits ⇒ fail closed. New sessions that boot slowly get a periodic re-injection (10s) — first injections into a just-started TUI are reliably swallowed (trust dialog, slow render).
- **Turn-end detection.** A `turn_duration` entry appearing in the target session's transcript marks the end of the injected turn; only then is the result dispatched.
- **Offline guard.** `ccr-relay inbox-put` checks the daemon pid (`kill -0` + `ps` command match) *before* accepting anything. If the daemon isn't running, the write is refused and the relay agent reports “遥控未开启” to the phone. Nothing silently queues.

## Troubleshooting (from real incidents)

| Symptom | Cause | What happens |
|---|---|---|
| `旧守护进程未确认冻结,已放弃切换` | Old daemon didn't ack the freeze in 60s (e.g. it was stuck) | Switch aborted; config untouched; remote stays as it was |
| `握手超时未完成` / `handshake_fail` | Token never appeared in exactly one transcript (slow boot, swallowed injection) | Daemon exits; target config is kept; retry by launching again |
| Phone says `遥控未开启` | Daemon not running | Message refused, nothing queued; start remote first |
| `信箱有未确认积压…全部属于项目 [X]?` | Messages arrived during a switch window | You must confirm ownership (`y`) before the new project takes over; `ccr-rc backlog accept/dismiss <id>` handles them individually |
| Two Claude sessions on one project | Reuse scan found an ambiguous target | Start refuses to guess; close one and retry |

Design invariant: **every abnormal state is fail-closed and individually actionable** — the remote never silently changes what a message will do.

## Security

Read [SECURITY.md](SECURITY.md) before use. Short version:

- The injected text is indistinguishable from your own typing; the target session should run with `bypassPermissions` **plus deny rules** that protect the config, scripts, and mailbox from the remote-controlled session itself.
- Personal data (Feishu IDs, paths) lives only in `~/.config/cc-remote/rc.env`, which must be deny-protected — editing `RC_OWNER_CHAT_ID` would redirect your receipts.
- The mailbox stores message text in plaintext; don't send secrets through the relay.
- Remote tasks must refuse dangerous operations (credential access, permission changes, publishing, `git push`).

## License

MIT — see [LICENSE](LICENSE).

---

<a id="中文说明"></a>

# cc-feishu-remote(中文说明)

**用手机飞书聊天,远程指挥电脑上的 Claude Code。**

手机发消息 → 传话 agent 把原文放进电脑上的信箱 → 零 token 守护进程把它注入正在运行的 Claude Code 会话(等同你亲手打字) → 回合结束后,结果自动推回手机。

## 特性

- **聊天即遥控** — 不装新 App,走已有的飞书私聊。
- **多项目切换** — 双击项目文件夹里的 `启动遥控.command`,遥控目标即指向该项目。切换是两阶段(冻结→提交)带 generation 计数,消息永远不会被错误的项目消费。
- **零 token 传输** — 守护进程是纯 Python:轮询、注入、从会话转录判定回合结束,全程无大模型参与。
- **处处 fail-closed** — 守护进程不在线 ⇒ 消息被*拒绝*而不是排队(传话 agent 会转告“遥控未开启”);握手失败 ⇒ 什么都不执行;积压未确认 ⇒ 切换被阻塞,等你批准。
- **积压门禁** — 切换窗口期间到达的消息绝不自动执行,新项目必须确认归属后才放行。
- **可信回执** — 发送成败以飞书真实 `messageId`(`payload.ok == true`)判定,不信模型"自称已发送"。
- **双击操作** — 启动(各项目文件夹)+ 停止(桌面),日常使用无需命令行。

## 依赖

- macOS
- Claude Code CLI
- OpenClaw 网关(飞书通道 + 一个纯传话 agent)
- `jq`、`tmux`、`python3`

## 快速开始

```bash
git clone <本仓库>
cd cc-feishu-remote
./install.sh     # 交互式:收集路径、飞书 ID、脚本名
```

安装脚本会:检查依赖 → 写 `~/.config/cc-remote/rc.env`(600 权限,个人数据,不进仓库)→ 创建信箱骨架 → 安装三个脚本(700 权限)→ 可选放置双击启动器。

### 日常使用

| 操作 | 方式 |
|---|---|
| 启动某项目遥控 | 双击该项目文件夹里的 `启动遥控.command` |
| 实时观看 | 启动器会自动进入 tmux 直播窗口(`Ctrl+B` `D` 离开) |
| 停止遥控 | 双击桌面的 `停止遥控.command` |
| 切换项目 | 双击另一个项目的启动器,旧守护进程冻结交接 |
| 手机端 | 飞书给传话 agent 发 `传话:<任务>` |

> `传话:` 是触发前缀。之后的内容逐字交给 Claude Code,传话 agent 不得回答、改写或自行处理。

### 传话 agent 协议

> 你是纯传话人。机主消息以『传话:』开头时,把后面的内容写入临时文件,执行 `~/.local/libexec/ccr-relay inbox-put <临时文件>`,把脚本输出的任务 id 转告机主。不解释、不改写、不自行回答。脚本失败时,把错误原文转告机主。

agent 故意**没有**推送工具、**没有**读信箱的路径 — 只能经受守卫的 CLI 写入,且从不经手结果。

## 关键机制

- **两阶段切换**:`quiescing:true` → 旧 daemon 写 `quiesced.json` 确认(该时刻即 cutover)→ 原子提交新目标(`generation+1`)→ 旧 daemon 发现 generation 变化自动退出。
- **握手**:daemon 向 tmux pane 注入一次性 token,扫描全部会话转录,必须恰好命中一次,零或多命中都 fail-closed;新会话启动慢会被周期重注入(10s)兜住。
- **回合结束判定**:目标会话转录出现 `turn_duration` 即注入回合结束,此刻才派发回执。
- **离线守卫**:`inbox-put` 先验守护进程存活,不在线就拒收并转告“遥控未开启”,绝不静默排队。

## 故障排查(全部来自真实事故)

| 现象 | 原因 | 行为 |
|---|---|---|
| `旧守护进程未确认冻结,已放弃切换` | 旧 daemon 60s 未确认冻结 | 切换中止,配置未动,遥控保持原状 |
| `握手超时未完成` / `handshake_fail` | token 未恰好落盘一次(慢启动/注入被吞) | daemon 退出,目标配置保留,重新启动即可重试 |
| 手机收到 `遥控未开启` | 守护进程没在运行 | 消息被拒收,不入队;先启动遥控 |
| `信箱有未确认积压…全部属于项目?` | 消息落在切换窗口 | 必须确认归属才放行;`ccr-rc backlog accept/dismiss` 逐条处置 |
| 同一项目发现两个 Claude 会话 | 复用扫描不猜选 | 拒绝启动,人工关掉一个再试 |

设计不变量:**每个异常状态都 fail-closed 且可单独处置** — 遥控绝不静默改变一条消息的去向。

## 安全

使用前必读 [SECURITY.md](SECURITY.md)。要点:

- 注入内容与亲手打字不可区分;目标会话建议 `bypassPermissions` **且**加 deny 规则保护配置、脚本、信箱,防远程会话自我篡改。
- 个人数据只在 `~/.config/cc-remote/rc.env`,必须 deny 保护 — 改掉 `RC_OWNER_CHAT_ID` 就等于劫持回执去向。
- 信箱明文存消息正文,不要经链路传秘密。
- 远程任务必须拒绝危险操作(读凭证、改权限、对外发布、`git push`)。

## 许可

MIT — 见 [LICENSE](LICENSE)。
