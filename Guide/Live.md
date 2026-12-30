# 在当前工程里调试音量自动化和 MIDI CC

v1.1.0 的实时编辑功能面向 Logic Pro 12，已在简体中文 Logic Pro 12.3、Apple 芯片上实测。三个命令都属于 `logic_project`。它们直接使用打开的工程窗口，不会保存、关闭、重开或复制工程。Logic 13 仍使用上游原版。

## 直接对助手说

- 「先用 live_status 检查当前工程，只读出我选中的轨道、播放头和可见的 CC。」
- 「把当前可见的音量自动化在播放头处写到 −6 dB。先预览，确认后再写，不要保存。」
- 「保持播放，把这个片段第 1 小节第 1 拍的通道 1、CC1 改为 48。修改后重读事件列表，报告其他事件有没有变化。」
- 「暂停后，在播放头处新增值为 65 的 CC11。先核对小节、拍号和目标片段。」

## 使用前

1. 打开已有文件路径的 .logicx 工程，显示轨道窗口和控制条中的播放、录音、小节、节拍、等分和 Tick。单选目标轨道。无需保存当前改动。尚无文件路径的工程不能定位。
2. 先调用 `live_status`，将返回的 path、index、expected_name 用作本次请求的目标。轨道编号从 0 开始。position 的四个数字依次是小节、节拍、等分、Tick，按 Logic 界面显示填写。
3. 写命令省略 confirmed 或传 false 只做检查。核对目标后传 true 执行。允许播放中修改时额外传 allow_playing 为 true。所有写入都拒绝录音状态。一次只让一个客户端操作，执行中避免改变窗口或选区。

## 音量和声像

按 A 显示轨道自动化，使用 Track、Read，展开轨道头并显示目标参数。建议保持 Logic 在前台。一次在当前播放头处写入一个可见参数点。暂停时可传 position 作为位置校验，接口不会替你跳转。播放中省略 position，具体落点取决于 Logic 执行菜单命令的时刻。接口不启动录音，也不切换到 Write 或 Latch。

```json
{"command":"live_status","params":{}}
```

```json
{"command":"automation_set_live","params":{"path":"/Users/example/Music/Demo.logicx","index":0,"expected_name":"音频 1","parameter":"volume","value":-6,"position":"1 3 1 1","confirmed":false}}
```

volume 的范围是 −60 到 0 dB，取值需为推子能实际到达的刻度。pan 接受 −1 到 1，需显示相应的声像主道，尚未单独实测。实时版不写入插件参数和整条批量曲线。离线模式 automation_copy 仍可在符合条件的工程副本里进行批量编辑。

**如何判断结果**　point_command_sent 表示 Logic 接受了创建点的命令。fader_verified 表示推子实际读回与目标一致。point_position_before 和 point_position_after 是发送前后的播放头位置。Logic 没有通过该控件返回完整的点列表，写入会保守地返回 state B、point_verified=false。请查看曲线或回放确认。遇到未核实或部分改动时先检查现场，避免重复插点。推子调整和创建点是两步，菜单失败时推子可能已动。

## MIDI CC

隐藏挡住片段的自动化主道，单选轨道上名称唯一的 MIDI 片段。打开列表编辑器（D）中的“事件”，进入该片段，打开控制器筛选。确保所有行都在视窗内，最多 256 行。取消多选或无关事件的选择。如果播放时列表自动滚动或选中其他事件，可以先关闭列表的“跟随播放头”。live_status 只返回当前可见事件，使用 event_list_region 和 visible_controllers 中的位置、通道及编号。

```json
{"command":"cc_set_live","params":{"path":"/Users/example/Music/Demo.logicx","index":1,"expected_name":"工作室大钢琴","region":"DemoPart","position":"1 1 1 1","cc":1,"midi_channel":1,"value":48,"allow_playing":true,"confirmed":false}}
```

- 修改已存在的 CC 时，同位置、同通道、同编号必须只有一条。MIDI 通道 1–16，CC 编号 0–119，数值 0–127。
- 新增时再加 `"create":true`，先停止播放，将播放头放在目标片段内没有 CC 的位置，确认事件列表加号旁的事件类型为“控制器”。预留一行显示空间。若插入后数值未调完，请先检查新行，避免重复创建。
- verified=true 表示事件列表已读回目标数据。可以再次请求 live_status 核对。原位置在播放头之前时，通常需要回放到该处才能听见改变。音源如何响应 CC 取决于映射。
- 调整可能经过多次步进，撤销时请逐项核对。若 write_attempted 或 inspect_before_retry 为 true，操作可能有部分效果。

## 测试范围

同一个一次性测试工程中完成了暂停时的音量点写入、已有 CC 修改和 CC11 插入，以及播放中写入 −3 dB 音量点、把 CC1 从 37 改到 48。测试人员另行保存测试工程并离线核对结果。安装版复测把 CC1 改到 42，另写入 −4 dB 音量点，保存测试工程后两项均可读回。测试 MIDI 轨播放时静音，没有验证音源听感。已检查 16 个异常请求不会触发写入。未验证其他界面语言、Intel Mac 或真实 Logic 13 工程。
