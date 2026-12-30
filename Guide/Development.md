# 构建与来源

- 基线为 [logic-pro-mcp v3.23.2](https://github.com/MongLong0214/logic-pro-mcp/tree/v3.23.2)。保留上游 MIT 许可、logicxkit 的 Apache 2.0 归属与第三方声明。SwiftPM 依赖许可见 [Licenses](../Licenses)。
- [Source/Logic12](../Source/Logic12) 包含 MIDI 文件选择、事件列表解析、已存音符分页、自动化与 CC 副本写入、[当前工程实时编辑](../Source/Logic12/Sources/LogicProMCP/Dispatchers/DuoLive.swift)，以及分发、参数检查和工具说明的修改。移植自 logicxkit 的 LogicProjectData+Automation.swift 已标注修改。差异可用 `diff -ru Source/Logic13/Sources Source/Logic12/Sources` 查看。
- [Source/Logic13](../Source/Logic13) 保留原版 Swift 程序。完整包中的 13 程序与上游发布资产 LogicProMCP 的 SHA-256 一致，值为 `ab428442020763b67a9e79826a0db41fb4b62496889b38235369c007fa654de0`。
- 两套 Swift 源码各自可构建。没有打包依赖缓存、CI 配置、上游演示音乐、影音素材与原始观察记录。部分上游文档链接及依赖这些资料的辅助测试需参照原仓库。上游的安装和更新脚本会指向原版，请使用根目录的 Duo 安装器。
- [Bridge](../Bridge) 是可选的 Python 3 按需启动桥。两个版本分别生成发现清单。真正调用时再启动原生服务，使用文件锁协调客户端。长时间占用可能使另一客户端超时。

## 本机构建

使用 macOS、Swift 6.2 工具链、Xcode Command Line Tools、Python 3 和网络。请在独立源码目录构建，脚本会替换该目录内的程序与校验清单。首次构建由 SwiftPM 按 Package.resolved 获取依赖。

```sh
zsh Build.command
zsh Install.command --check
zsh Install.command
```

本机构建针对当前架构，使用本地临时签名。Release 版 12 使用 Swift 6.2.3，分别面向 arm64 和 x86_64 构建，采用 release 配置和 -Onone，合并后移除调试符号并临时签名。自行构建的二进制和签名会有差异。13 自行构建也会换成本地签名。

## 检查

在完整解压目录运行 `shasum -a 256 -c SHA256SUMS` 校验安装所用文件。对整个 ZIP 的校验请使用发布页单独提供的 SHA256SUMS.txt。签名完整性检查无法替代来源验证。

```sh
python3 Bridge/catalog.py Payload/12/LogicProMCP
python3 Bridge/catalog.py Payload/13/LogicProMCP
python3 Bridge/test_install.py
```

第一、二条仅查询 MCP 初始化信息和工具、资源、模板、提示词清单。最后一条使用临时用户目录和模拟应用版本检查安装行为，不发送 DAW 写入命令。
