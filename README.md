# Logic Pro MCP Duo

**让 Codex、DeepSeek Harness 等支持 MCP 的助手，在 Mac 上读取和操作 Logic Pro。** 一个下载包内有 Logic Pro 12 增强版和 13 上游原版。安装器会读取 Mac 上的应用版本，选择对应程序。

[下载完整安装包 · v1.1.0](https://github.com/Link51pqksjxh/logic-pro-mcp-duo/releases/download/v1.1.0/Logic-Pro-MCP-Duo-1.1.0.zip)　|　[发布说明与校验值](https://github.com/Link51pqksjxh/logic-pro-mcp-duo/releases/tag/v1.1.0)　|　[当前工程实时编辑](Guide/Live.md)　|　[MIDI 与副本编辑](Guide/Logic12.md)　|　[常见问题与实测](Guide/FAQ.md)

这是基于 [MongLong0214/logic-pro-mcp v3.23.2](https://github.com/MongLong0214/logic-pro-mcp/releases/tag/v3.23.2) 的社区发行版，和 Apple 没有隶属关系。使用者需自行安装 Logic Pro。包内没有 DAW、音色库、用户工程或 AI 模型。

## v1.1.0 · 直接修改当前工程

使用 Logic Pro 12 增强版时，可以让助手在当前打开的工程里写入音量自动化点、编辑 MIDI CC。三个新命令都在 `logic_project` 下。工程需要已有文件路径，当前修改无需先保存。

| 命令 | 操作 | 播放时 |
| --- | --- | --- |
| `live_status` | 查看所选轨道、播放头、自动化参数和事件列表中可见的 CC | 可读取 |
| `automation_set_live` | 在播放头位置为当前可见参数写入一个自动化点 | 可写入，精确定位请先暂停 |
| `cc_set_live` | 修改已有控制器事件，或在播放头处新增一条 | 可修改已有事件，新增需暂停 |

写命令默认只预览。确认写入需传 `confirmed: true`，播放中还需传 `allow_playing: true`。录音期间会拒绝写入。命令不会保存或关闭工程。**请检查曲线或回放确认自动化点**，推子读回只能确认电平。详见[操作步骤与参数示例](Guide/Live.md)。

从 v1.0.0 升级时，先退出使用 Duo 的 MCP 客户端，解压新版并运行 `Install.command`。安装器会备份旧版。原来使用 Duo 默认路径的客户端可沿用原配置，重启后用 `live_status` 检查连接。

## 能用它做什么

MCP 是模型上下文协议。助手通过它向本地服务请求一项操作，再根据返回的数据判断是否完成。比如你说「把选中轨道的音量调到 −6 dB，调完读回数值」，服务会尝试操作推子并报告结果。部分命令仍依赖 Logic 的窗口、辅助功能或 MIDI 控制面板。

| 选择 | 适用范围 | 主要能力 |
| --- | --- | --- |
| **12 增强版** | Logic Pro 12.0.1 起，主要实测为简体中文 12.3 | 支持当前工程实时编辑，改进 MIDI 导入和所选片段事件读取，可分页读取已保存的音符。12.3.x 可在符合条件的 2513 格式工程副本写入音量、声像、部分插件参数与 MIDI CC。 |
| **13 上游版** | 对应上游清单中的 13.0 至 13.0.1 | 保留上游 3.23.2 的原版程序、工程读写门槛及混音、MIDI 等工具。没有移植 12 的新增命令。尚未使用真实 Logic Pro 13 工程验证。 |

两个程序都是 Apple 芯片和 Intel 通用二进制。MCP 最低要求 macOS 14，Logic 本身的系统要求也要满足。上游清单为 Logic 13.0.1 标注 macOS 15.6。检测到同一大版本的更新版本时，安装器仍按大版本选包，具体兼容性需另行验证。

## 第一次安装

1. 下载上方 **Logic-Pro-MCP-Duo-1.1.0.zip**，完整解压。GitHub 自动生成的 Source code 压缩包只含源码。
2. 在解压目录双击 **Install.command**。安装器会在系统与个人的“应用程序”目录查找 Logic。找到多个版本时，按编号选择。请只打开这次要控制的版本。
3. 复制安装结束时显示的完整命令路径，按下节配置客户端。安装器只写入当前用户目录，不改动 Logic 工程、按键绑定或现有客户端设置。
4. 启动 Logic，打开空白测试工程。在系统提示时，按需为实际发起控制的客户端或 LogicProMCP 授予“辅助功能”和“自动化”权限。依赖 Mackie Control 的推子操作还要配置控制表面，详见[连接检查](Guide/FAQ.md)。

安装目录为 `~/.local/share/logic-pro-mcp-duo`。可在 Finder 按 ⇧⌘G 粘贴这个目录进入。12 版使用本地临时签名，13 版保留上游项目签名。**此包未经 Apple 公证**，macOS 可能阻止打开。先核对发布页的 SHA-256 并审阅代码。请勿关闭系统的安全保护，也可从源码自行构建。

### 在客户端接入

使用本地 **stdio** 类型，名称建议为 `logic_pro`，参数留空。不需要端口或 API 密钥。模型服务可能仍需单独登录。

| 使用方式 | 选择的程序 | 说明 |
| --- | --- | --- |
| 一个客户端 | `logic-pro-mcp` | 直接启动原生程序，无需 Python。 |
| Codex 和 Harness 共用 | `logic-pro-on-demand` | 需要可用的 `/usr/bin/python3`。两个客户端都选这个入口。工具清单从本地读取，执行命令时才启动服务，闲置时释放。 |

- **Codex**　将安装目录里对应的 `.toml` 文件内容合并进 `~/.codex/config.toml`。已有同名服务时只更新该条目，避免重复注册。也可在 MCP 设置中按上表添加本地命令。
- **DeepSeek Harness**　在“连接器”里添加本地 MCP 服务，填入所选程序的完整路径，再点“测试连接”。如果客户端支持 `mcpServers` 格式，可参考安装目录内同名的 `.json` 文件。
- **验证**　重启或重新加载客户端。正常会显示 10 个顶层工具。先问「只读检查 Logic 连接，告诉我当前工程的速度和拍号，不要改工程」。能看到工具清单只代表发现服务成功，实际读回才能确认 DAW 通路。

### 选版本、切换和卸载

以下命令都在解压目录执行。只检查时不会安装。手动指定大版本会跳过应用检测。

```sh
zsh Install.command --check
zsh Install.command --app "/Applications/Logic Pro.app"
zsh Install.command --logic 12
zsh Install.command --logic 13
```

安装时选择一次。跨大版本升级 Logic 后，先退出使用此服务的客户端，再运行安装器。重新安装会把旧版移到同级 `logic-pro-mcp-duo-backup.*/previous`。运行 **Uninstall.command** 会将当前安装移到同级 `logic-pro-mcp-duo-removed.*/previous`。可将 previous 移回原安装目录恢复。卸载后按需删除客户端配置和备份。

## 可以这样对助手说

- 「用 live_status 只读检查当前选中的轨道和播放头位置。」（12 增强版）
- 「在播放头处写一个 −6 dB 的音量点，先预览，等我确认后再写，不要保存工程。」（12 增强版，先按 A 显示音量自动化并选 Read）
- 「读取我选中 MIDI 片段的音符、力度和 CC。如果只能看到部分事件，请注明。」（12 增强版，先打开列表编辑器的“事件”页）
- 「根据上次保存的版本生成一个新副本，给指定轨道写入第 3 到第 4 小节的音量渐变，从 −10 dB 到 −20 dB。先告诉我目标文件和修改范围，确认后再写。」（仅限符合条件的 12.3.x 工程）

**请先用副本测试。** 实时推子及实时写入命令会改变当前工程。离线模式 `automation_copy` 只基于上次保存的状态生成同目录新副本，未保存的操作不会带过去。已有自动化可能在播放时重新控制推子。不要让两个客户端同时写同一工程。

## 开发与许可

[构建方法与变更范围](Guide/Development.md) · [12 源码](Source/Logic12) · [13 源码](Source/Logic13) · [按需启动桥](Bridge) · [MIT 许可](LICENSE) · [第三方声明](Source/Logic12/THIRD_PARTY_NOTICES)

每套源码包含 Swift 包、锁定的依赖版本、测试及配套脚本。根目录的安装说明适用于 Duo，子目录的 README 保留了上游说明。
