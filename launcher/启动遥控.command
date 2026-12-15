#!/bin/bash
# 启动遥控.command — 放进项目文件夹,双击即启动该项目的手机遥控
# 成功后自动进入项目直播窗口(tmux);离开直播按 Ctrl+B 再按 D,遥控不受影响

RC_ENV="${RC_ENV:-$HOME/.config/cc-remote/rc.env}"
if [ ! -f "$RC_ENV" ]; then
  echo "❌ 未找到配置 $RC_ENV — 请先运行仓库中的 install.sh 完成安装"
  read -n 1 -s -r -p "按任意键关闭此窗口…"
  exit 1
fi
. "$RC_ENV"
RC="${RC_BIN:?rc.env 缺 RC_BIN}/${RC_RC_NAME:-ccr-rc}"
CFGJSON="${RC_ROOT:?rc.env 缺 RC_ROOT}/daemon/config.json"   # 遥控信箱配置(全局固定)

cd "$(dirname "$0")" || exit 1
DIR=$(pwd)

echo "项目目录: $DIR"
echo "---"
"$RC" start "$DIR" || {
  echo
  echo "❌ 启动失败(原因见上),遥控保持原状"
  read -n 1 -s -r -p "按任意键关闭此窗口…"
  exit 1
}

SESS=$(jq -r '.tmux_sess // empty' "$CFGJSON" 2>/dev/null)
echo
if [ -n "$SESS" ] && tmux has-session -t "$SESS" 2>/dev/null; then
  echo "3 秒后进入项目直播窗口(离开按 Ctrl+B,D;关掉窗口也不影响遥控)…"
  sleep 3
  tmux attach -t "$SESS" || echo "(attach 失败,可手动执行: tmux attach -t $SESS)"
else
  echo "直播窗口命令: tmux attach -t ${SESS:-未知}"
fi
echo
echo "遥控已就绪:手机发『传话:任务』→ 此项目执行 → 回执自动发回手机"
read -n 1 -s -r -p "按任意键关闭此窗口…"
