#!/bin/zsh -f
set -eu
umask 077
parent="$HOME/.local/share"
dest="$parent/logic-pro-mcp-duo"
[[ ! -L "$dest" && -f "$dest/.duo-v1" ]] || { print '没有找到 Duo 安装。'; exit 1; }
backup=$(mktemp -d "$parent/logic-pro-mcp-duo-removed.XXXXXXXX")
mv "$dest" "$backup/previous"
print -r -- "已卸载。文件保留在 $backup/previous
请移除客户端中的 Duo 配置。恢复时，将 previous 移回 $dest 即可。"
