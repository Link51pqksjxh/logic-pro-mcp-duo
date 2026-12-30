#!/bin/zsh -f
set -eu
setopt pipefail
umask 077
cd "${0:A:h}"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail(){ print -u2 -r -- "$*"; exit 1; }
usage(){ print 'Usage: zsh Install.command [--check] [--logic 12|13 | --app "/Applications/Logic Pro.app"]'; }
major='' app='' bundle='' check=0
while (( $# )); do
  case "$1" in
    --app) (( $# >= 2 )) || fail '缺少应用路径'; app="$2"; shift 2;;
    --logic) (( $# >= 2 )) || fail '缺少版本号'; major="$2"; shift 2;;
    --check) check=1; shift;;
    -h|--help) usage; exit 0;;
    *) usage; exit 2;;
  esac
done
[[ -z "$app" || -z "$major" ]] || fail '请仅选择一种版本指定方式。'
typeset -a apps ids versions
inspect_app(){
  local info="$1/Contents/Info.plist" bid ver
  [[ -f "$info" ]] || return 0
  bid=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info" 2>/dev/null) || return 0
  [[ "$bid" == com.apple.logic10 || "$bid" == com.apple.mobilelogic ]] || return 0
  ver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info" 2>/dev/null) || return 0
  [[ "$ver" == 12.* || "$ver" == 13.* || "$ver" == 13 ]] || return 0
  [[ "$ver" != 12.0 && "$ver" != 12.0.0 ]] || return 0
  apps+=("$1"); ids+=("$bid"); versions+=("$ver")
}
if [[ -z "$major" ]]; then
  if [[ -n "$app" ]]; then
    inspect_app "$app"
  else
    for candidate in /Applications/*[Ll]ogic*.app(N) "$HOME"/Applications/*[Ll]ogic*.app(N); do
      inspect_app "$candidate"
    done
  fi
  (( $#apps )) || fail '未找到支持的 Logic Pro。请用 --app 指定应用，或用 --logic 12 / --logic 13 手动指定。'
  for ((i=1;i<=$#apps;i++)); do print -r -- "$i) Logic Pro $versions[i]  $apps[i]"; done
  choice=1
  if (( $#apps > 1 )); then
    [[ -t 0 ]] || fail '发现多个版本，请用 --app 指定应用。'
    read -r 'choice?请选择要连接的应用编号 > '
    [[ "$choice" == <1-> && "$choice" -le "$#apps" ]] || fail '无效编号。'
  fi
  major="${versions[choice]%%.*}"
  bundle="$ids[choice]"
fi
[[ "$major" == 12 || "$major" == 13 ]] || fail '仅支持 Logic Pro 12 和 13。'
print "已选择 Logic Pro $major"
src="Source/Logic$major"
bin="Payload/$major/LogicProMCP"
[[ -f "$bin" && -f SHA256SUMS ]] || fail '缺少程序。请下载 Releases 完整包，或先执行 Build.command。'
shasum -a 256 -c SHA256SUMS --quiet || fail '校验失败，请重新下载完整包。'
codesign --verify --strict --all-architectures "$bin" || fail '程序签名校验失败。'
print '文件及签名完整性校验通过。'
(( ! check )) || exit 0
parent="$HOME/.local/share"
dest="$parent/logic-pro-mcp-duo"
mkdir -p "$parent"
[[ ! -L "$dest" && ( ! -e "$dest" || -f "$dest/.duo-v1" ) ]] || fail '目标位置已有其他文件，已停止。'
stage=$(mktemp -d "$parent/.duo-install.XXXXXXXX")
trap '[[ -z "$stage" ]] || rm -rf -- "$stage"' EXIT
mkdir "$stage/share"
cp "$bin" "$stage/LogicProMCP"
cp "$src"/Scripts/{LogicProMCP-Scripter.js,keycmd-preset.plist,install-keycmds.sh,uninstall-keycmds.sh} "$src/docs/SETUP.md" "$src/manifest.json" "$stage/share/"
cp Bridge/logic-pro-on-demand "$stage/"
cp "Bridge/catalog-$major.json" "$stage/catalog.json"
cp Uninstall.command "$stage/"
print -r -- "$major" > "$stage/.duo-v1"
print -r -- "$bundle" > "$stage/bundle-id"
cat > "$stage/logic-pro-mcp" <<'LAUNCH'
#!/bin/zsh -f
set -eu
root="${0:A:h}"
export LOGIC_PRO_MCP_SHARE_DIR="$root/share"
export LOGIC_PRO_MCP_MANIFEST_PATH="$root/share/manifest.json"
target=$(<"$root/bundle-id")
if [[ -n "$target" ]]; then export LOGIC_PRO_BUNDLE_ID="$target"; fi
exec "$root/LogicProMCP" "$@"
LAUNCH
chmod 700 "$stage"/{logic-pro-mcp,LogicProMCP,logic-pro-on-demand,Uninstall.command}
for exe in logic-pro-mcp logic-pro-on-demand; do
  cmd="$dest/$exe"
  escaped="${cmd//\\/\\\\}"
  escaped="${escaped//\"/\\\"}"
  print -r -- "[mcp_servers.logic_pro]
command = \"$escaped\"
args = []" > "$stage/$exe.toml"
  print -r -- "{\"mcpServers\":{\"logic_pro\":{\"command\":\"$escaped\",\"args\":[]}}}" > "$stage/$exe.json"
done
backup=''
if [[ -e "$dest" ]]; then
  backup=$(mktemp -d "$parent/logic-pro-mcp-duo-backup.XXXXXXXX")
  mv "$dest" "$backup/previous"
  print -r -- "旧版已备份到 $backup/previous"
fi
if ! mv "$stage" "$dest"; then
  if [[ -n "$backup" ]]; then mv "$backup/previous" "$dest"; fi
  fail '安装失败。'
fi
stage=''
print -r -- "安装完成。请在客户端添加 stdio 服务，命令为
$dest/logic-pro-mcp
配置示例位于 $dest
两个客户端共享时，可选用 logic-pro-on-demand（需 Python 3）。请查看 README.md。"

