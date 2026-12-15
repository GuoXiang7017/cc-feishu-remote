#!/bin/bash
# 停止遥控.command — 双击停止手机遥控(不影响正在执行的 claude 任务和会话)

RC_ENV="${RC_ENV:-$HOME/.config/cc-remote/rc.env}"
if [ ! -f "$RC_ENV" ]; then
  echo "❌ 未找到配置 $RC_ENV — 请先运行仓库中的 install.sh 完成安装"
  read -n 1 -s -r -p "按任意键关闭此窗口…"
  exit 1
fi
. "$RC_ENV"
RC="${RC_BIN:?rc.env 缺 RC_BIN}/${RC_RC_NAME:-ccr-rc}"
"$RC" stop
echo
read -n 1 -s -r -p "按任意键关闭此窗口…"
