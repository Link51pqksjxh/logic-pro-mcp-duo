#!/bin/zsh -f
set -eu
cd "${0:A:h}"
root=$PWD
for major in 12 13; do
  src="$root/Source/Logic$major"
  out="$root/Payload/$major"
  mkdir -p "$out"
  (
    cd "$src"
    swift build --disable-automatic-resolution -c release --product LogicProMCP
    built=$(swift build -c release --show-bin-path)
    cp "$built/LogicProMCP" "$out/LogicProMCP.new"
    codesign --force --sign - --identifier "local.logic-pro-mcp.duo.v$major" --entitlements Scripts/LogicProMCP.entitlements "$out/LogicProMCP.new"
    codesign --verify --strict "$out/LogicProMCP.new"
    mv "$out/LogicProMCP.new" "$out/LogicProMCP"
  )
  python3 Bridge/catalog.py "$out/LogicProMCP" "Bridge/catalog-$major.json"
done
zsh Checksums.command
print '本机架构构建完成。可运行 Install.command。'
