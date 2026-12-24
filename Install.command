#!/bin/zsh
set -e
TASK_WIDGET_ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1 || ! /usr/bin/python3 "$TASK_WIDGET_ROOT/scripts/build.py" --install; then
  printf '\n安裝沒有完成。請確認已安裝 Xcode 並開啟過一次，再重試。\nThe install did not finish. Make sure Xcode is installed and has been opened once, then try again.\n\n'
  printf '按 Enter 關閉 · Press Enter to close.'
  read -r TASK_WIDGET_DONE
  exit 1
fi
printf '\n已安裝。在桌面按右鍵 → 編輯小工具 → 搜尋 T3。\nInstalled. Right-click the desktop → Edit Widgets → search for T3.\n\n'
printf '按 Enter 關閉 · Press Enter to close.'
read -r TASK_WIDGET_DONE
