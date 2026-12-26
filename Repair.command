#!/bin/zsh
set -e
TASK_WIDGET_ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
TASK_LSREGISTER='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
TASK_INSTALLED='/Applications/T3 帳號額度 Widget.app'
if [[ ! -d "$TASK_INSTALLED" ]]; then
  printf '尚未安裝，請先執行 Install.command。\nNot installed yet. Run Install.command first.\n\n按 Enter 關閉 · Press Enter to close.'
  read -r TASK_REPAIR_DONE
  exit 1
fi
# Only this application's extension is stopped. No global database/cache reset.
/usr/bin/pkill -TERM -x T3Widget || true
for TASK_BUNDLE in "$TASK_WIDGET_ROOT/build/T3 帳號額度 Widget.app" "$TASK_INSTALLED"; do
  /usr/bin/pluginkit -r "$TASK_BUNDLE/Contents/PlugIns/T3Widget.appex" || true
  "$TASK_LSREGISTER" -u "$TASK_BUNDLE" || true
done
# Clear this extension's cached Edit Widgets gallery snapshots so updated layouts render fresh previews.
TASK_SNAPSHOTS="$HOME/Library/Containers/tw.skyhong.t3usage.widget/Data/SystemData/com.apple.chrono/snapshots"
if [ -d "$TASK_SNAPSHOTS" ]; then
  /usr/bin/find "$TASK_SNAPSHOTS" -mindepth 1 -maxdepth 1 -exec /bin/rm -rf -- {} +
fi
"$TASK_LSREGISTER" -f "$TASK_INSTALLED"
/usr/bin/pluginkit -a "$TASK_INSTALLED/Contents/PlugIns/T3Widget.appex"
/usr/bin/pluginkit -e use -i tw.skyhong.t3usage.widget
/bin/launchctl kickstart -k "gui/$(/usr/bin/id -u)/tw.skyhong.t3usage"
printf '\n已重新登錄小工具，請查看桌面。\nWidgets re-registered. Check the desktop.\n\n'
printf '按 Enter 關閉 · Press Enter to close.'
read -r TASK_REPAIR_DONE
