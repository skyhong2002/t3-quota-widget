#!/bin/zsh
set -e
TASK_WIDGET_ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
if ! /usr/bin/python3 "$TASK_WIDGET_ROOT/scripts/build.py" --install; then
  printf '\n安裝沒有完成，原因在上方。若提到 swiftc 或 xcrun，請先安裝 Xcode 並開啟一次。\nThe install did not finish; the reason is above. If it mentions swiftc or xcrun, install Xcode and open it once first.\n\n'
  printf '按 Enter 關閉 · Press Enter to close.'
  read -r TASK_WIDGET_DONE
  exit 1
fi
printf '\n已安裝。在桌面按右鍵 → 編輯小工具 → 搜尋 T3。\nInstalled. Right-click the desktop → Edit Widgets → search for T3.\n\n'
printf '按 Enter 關閉 · Press Enter to close.'
read -r TASK_WIDGET_DONE
