#!/bin/zsh
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# 依次尝试：PATH 里的 python3、python.org 安装包（新版本优先）、Homebrew
typeset -U candidates
candidates=("$(whence -p python3)" /Library/Frameworks/Python.framework/Versions/3.*/bin/python3(NnOn) /opt/homebrew/bin/python3 /usr/local/bin/python3)
found=""
for py in $candidates; do
  [[ -x "$py" ]] || continue
  # 没装命令行开发者工具时，运行 /usr/bin/python3 只会弹出安装窗口
  [[ "$py" == /usr/bin/python3 ]] && ! xcode-select -p >/dev/null 2>&1 && continue
  if "$py" -c 'import sys; assert sys.version_info >= (3, 10); import tkinter' >/dev/null 2>&1; then
    exec "$py" "$SCRIPT_DIR/TokenModelSwitch.py"
  fi
  found="$found
  $py（$("$py" -c 'import sys; print("版本 %d.%d，" % sys.version_info[:2] + ("版本太旧" if sys.version_info < (3, 10) else "缺少图形界面组件 tkinter"))' 2>/dev/null || echo "无法运行")）"
done

if [[ -n "$found" ]]; then
  reason="这台 Mac 上的 Python 不能运行本工具。"
else
  reason="这台 Mac 上没有找到 Python。"
fi
help="请从 python.org 下载 macOS 安装包，装好后再双击一次本文件。"
print -r -- "
$reason$found

$help
下载地址：https://www.python.org/downloads/macos/
如果你用 Homebrew，也可以在终端运行：brew install python-tk
"
answer="$(osascript -e 'on run argv
  display dialog (item 1 of argv) with title "Token · Model Switch" buttons {"关闭", "打开下载页"} default button "打开下载页" with icon caution giving up after 300
  return button returned of result
end run' "$reason
$help" 2>/dev/null)"
[[ "$answer" == "打开下载页" ]] && open "https://www.python.org/downloads/macos/"
exit 1
