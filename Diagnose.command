#!/bin/zsh
TASK_WIDGET_ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
TASK_DIAGNOSTIC="$TASK_WIDGET_ROOT/widget-diagnostic.txt"
{
  /bin/date
  /usr/bin/pluginkit -m -v -i tw.skyhong.t3usage.widget
  /usr/bin/codesign --verify --deep --strict '/Applications/T3 帳號額度 Widget.app'
  /usr/bin/log show --last 15m --style compact --predicate '(process == "chronod" OR process == "T3Widget" OR process == "sandboxd") AND (eventMessage CONTAINS "t3usage" OR eventMessage CONTAINS "T3Widget" OR process == "T3Widget")'
} > "$TASK_DIAGNOSTIC" 2>&1
printf '\n診斷已存到 · Saved to:\n%s\n\n' "$TASK_DIAGNOSTIC"
printf '檔案只留在這台 Mac。分享前請先檢查內容。\nIt stays on this Mac. Check what it contains before you share it.\n\n'
printf '按 Enter 關閉 · Press Enter to close.'
read -r TASK_DIAGNOSTIC_DONE
