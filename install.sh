#!/bin/bash
# install.sh — cc-feishu-remote 一键安装(机主亲启)
# 交互式收集配置 → 生成 rc.env → 创建信箱骨架 → 安装脚本(chmod 700)
# 可重复运行:已有 rc.env 会先备份为 rc.env.bak 再覆盖
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

# ---------- 交互输入 ----------
ask() { # $1=提示 $2=默认值 → 回显结果(空输入取默认)
  local v=""
  printf '%s [%s]: ' "$1" "$2" >&2
  read -r v
  printf '%s' "${v:-$2}"
}

echo "================ cc-feishu-remote 安装 ================"
echo "本脚本会把 3 个脚本装到本机、生成配置文件、创建信箱目录。"
echo "配置含个人数据(飞书 Open ID 等),只写在本机,不进仓库。"
echo

# ---------- 依赖检查 ----------
missing=""
for c in jq tmux python3 openclaw claude; do
  command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
done
if [ -n "$missing" ]; then
  echo "ERROR: 缺少依赖:$missing" >&2
  echo "  jq/tmux/python3: brew install jq tmux python3" >&2
  echo "  openclaw: 本机 AI 网关 CLI(飞书通道由它提供)" >&2
  echo "  claude:   Claude Code CLI" >&2
  exit 2
fi
echo "✓ 依赖齐全 (jq/tmux/python3/openclaw/claude)"

# ---------- 收集配置 ----------
RC_ROOT=$(ask "信箱根目录(RC_ROOT,任务/回执都存在这里)" "$HOME/.cc-remote")
RC_BIN=$(ask  "脚本安装目录(RC_BIN)" "$HOME/.local/libexec")
RC_RC_NAME=$(ask     "选择器脚本名(RC_RC_NAME)" "ccr-rc")
RC_DAEMON_NAME=$(ask "守护进程脚本名(RC_DAEMON_NAME)" "ccr-daemon")
RC_RELAY_NAME=$(ask  "信箱中继脚本名(RC_RELAY_NAME)" "ccr-relay")
RC_FAMILY_TOKEN=$(ask "进程名共同前缀(RC_FAMILY_TOKEN,锁识别用)" "ccr")
OC_ACCOUNT=$(ask "openclaw 飞书通道账号 id(OC_ACCOUNT,openclaw agents/账号列表里查)" "copywriter")
OC_AGENT=$(ask   "openclaw 传话 agent 名(OC_AGENT)" "copywriter")
echo "机主的飞书 Open ID(ou_ 开头,个人资料/管理后台可查;只有它能向信箱投递消息)"
RC_OWNER_OPEN_ID=$(ask "RC_OWNER_OPEN_ID" "")
case "$RC_OWNER_OPEN_ID" in
  ou_*) ;;
  *) echo "ERROR: Open ID 应以 ou_ 开头,收到: '$RC_OWNER_OPEN_ID'" >&2; exit 2 ;;
esac
echo "机主的飞书会话 id(oc_ 开头;回执发到这个会话)"
RC_OWNER_CHAT_ID=$(ask "RC_OWNER_CHAT_ID" "")
case "$RC_OWNER_CHAT_ID" in
  oc_*) ;;
  *) echo "ERROR: 会话 id 应以 oc_ 开头,收到: '$RC_OWNER_CHAT_ID'" >&2; exit 2 ;;
esac

# ---------- 写 rc.env ----------
mkdir -p "$HOME/.config/cc-remote"
RC_ENV="$HOME/.config/cc-remote/rc.env"
[ -f "$RC_ENV" ] && cp "$RC_ENV" "$RC_ENV.bak" && echo "· 已有配置备份为 rc.env.bak"
umask 077   # rc.env 只有机主可读——它决定了回执发到哪个会话
cat > "$RC_ENV" <<EOF
# cc-remote 配置 — 本文件含个人数据,不进仓库;建议对 ~/.config/cc-remote 加 deny 规则
RC_ROOT="$RC_ROOT"
RC_BIN="$RC_BIN"
RC_RC_NAME="$RC_RC_NAME"
RC_DAEMON_NAME="$RC_DAEMON_NAME"
RC_RELAY_NAME="$RC_RELAY_NAME"
RC_FAMILY_TOKEN="$RC_FAMILY_TOKEN"
RC_OWNER_OPEN_ID="$RC_OWNER_OPEN_ID"
RC_OWNER_CHAT_ID="$RC_OWNER_CHAT_ID"
OC_ACCOUNT="$OC_ACCOUNT"
OC_AGENT="$OC_AGENT"
EOF
echo "✓ 配置已写入 $RC_ENV (权限 $(stat -f '%Lp' "$RC_ENV"))"

# ---------- 信箱骨架 ----------
mkdir -p "$RC_ROOT"/{inbox,processing,tmp,receipts,daemon} \
         "$RC_ROOT"/archive/{sent,rejected,malformed,interrupted,delivery_unknown}
echo "✓ 信箱骨架已创建: $RC_ROOT"

# ---------- 安装脚本 ----------
mkdir -p "$RC_BIN"
cp "$REPO_DIR/bin/ccr-rc"     "$RC_BIN/$RC_RC_NAME"
cp "$REPO_DIR/bin/ccr-daemon" "$RC_BIN/$RC_DAEMON_NAME"
cp "$REPO_DIR/bin/ccr-relay"  "$RC_BIN/$RC_RELAY_NAME"
chmod 700 "$RC_BIN/$RC_RC_NAME" "$RC_BIN/$RC_DAEMON_NAME" "$RC_BIN/$RC_RELAY_NAME"
echo "✓ 脚本已安装到 $RC_BIN (权限 700: 只有机主能执行)"

# ---------- 可选:放置双击启动器 ----------
echo
printf '要放一个 启动遥控.command 到某个项目文件夹吗?输入项目目录路径(回车跳过): ' >&2
read -r PROJ
if [ -n "$PROJ" ]; then
  if [ -d "$PROJ" ]; then
    cp "$REPO_DIR/launcher/启动遥控.command" "$PROJ/启动遥控.command" && echo "✓ 已放置: $PROJ/启动遥控.command"
  else
    echo "WARN: 目录不存在,跳过启动器" >&2
  fi
fi
cp "$REPO_DIR/launcher/停止遥控.command" "$HOME/Desktop/停止遥控.command" 2>/dev/null \
  && echo "✓ 已放置桌面停止器: ~/Desktop/停止遥控.command" \
  || echo "WARN: 桌面停止器放置失败(可手动复制 launcher/停止遥控.command)"

# ---------- 安全提示 ----------
echo
echo "================ 完成后的三件事 ================"
echo "1. 给 Claude Code 加 deny 规则,保护配置与已装脚本(防远程任务篡改):"
echo '   在 ~/.claude/settings.json 的 permissions.deny 中加入:'
echo "     \"Read($HOME/.config/cc-remote/**)\", \"Edit($HOME/.config/cc-remote/**)\","
echo "     \"Read($RC_BIN/**)\", \"Edit($RC_BIN/**)\","
echo "     \"Read($RC_ROOT/daemon/**)\", \"Edit($RC_ROOT/**)\""
echo "2. 在传话 agent(OC_AGENT=$OC_AGENT)的提示词中写明协议:"
echo "   收到『传话:』开头的消息 → 把内容写入临时文件 →"
echo "   执行 $RC_BIN/$RC_RELAY_NAME inbox-put <临时文件> → 把脚本输出的任务 id 转告机主。"
echo "   只做这一件事,不解释、不改写、不自行回答。"
echo "3. 测试:双击项目文件夹里的 启动遥控.command → 手机发『传话:测试』→"
echo "   手机应先收到『📬 已收到并开始执行』,任务完成后收到带【项目·任务号】的回执。"
echo
echo "安全边界(务必阅读 README 的 Security 一节):"
echo "· 目标会话建议 bypassPermissions 运行——请配合上述 deny 规则,并只遥控自己的项目"
echo "· 离线守卫:守护进程未运行时,消息会被拒绝(秀秀会转告『遥控未开启』),不会静默排队"
echo "· 关闭遥控≠停止任务:已在执行的 Claude 任务会继续跑完"
