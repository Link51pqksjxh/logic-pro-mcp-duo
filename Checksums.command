#!/bin/zsh -f
set -eu
cd "${0:A:h}"
shasum -a 256 Install.command Uninstall.command Bridge/logic-pro-on-demand Bridge/catalog-{12,13}.json Payload/{12,13}/LogicProMCP Source/Logic{12,13}/{manifest.json,docs/SETUP.md,Scripts/LogicProMCP-Scripter.js,Scripts/keycmd-preset.plist,Scripts/install-keycmds.sh,Scripts/uninstall-keycmds.sh} > SHA256SUMS.tmp
mv SHA256SUMS.tmp SHA256SUMS
